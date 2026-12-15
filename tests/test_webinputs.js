// Check the browser input handoff without fetching or compiling a game.
import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { gzipSync } from "node:zlib";
const source = fs.readFileSync("src/polyworld/webinputs.js", "utf8");
const cacSource = fs.readFileSync("games/cac/web/inputs.js", "utf8");

function configure(query, cac = false) {
  const Module = {};
  const context = {
    Module, URL, URLSearchParams,
    window: {location: {search: query,
      href: "https://example.com/games/game.html" + query}}
  };
  vm.runInNewContext(source, context);
  if (cac) vm.runInNewContext(cacSource, context);
  return Array.from(Module.arguments);
}

assert.deepEqual(configure(""), []);
assert.deepEqual(configure("?mute"), ["--mute"]);
for (const value of ["", "1", "true", "on", "yes", " TRUE "]) {
  assert.deepEqual(configure("?mute=" + encodeURIComponent(value)), ["--mute"]);
}
for (const value of ["0", "false", "off", "no", " OFF "]) {
  assert.deepEqual(configure("?mute=" + encodeURIComponent(value)), ["--unmute"]);
}
for (const value of ["2", "maybe", "false,true"]) {
  assert.throws(() => configure("?mute=" + value), /mute query parameter must/);
}
for (const query of ["?mute=1&mute=0", "?mute=false&mute=false", "?mute&mute"]) {
  assert.throws(() => configure(query), /Only one mute query parameter/);
}
assert.deepEqual(configure("?replay=query.replay&mute=false"), [
  "--replay", "/web/replay.replay", "--unmute"
]);
assert.deepEqual(configure("?mute=0&player=1&players=2", true), [
  "--player=1", "--unmute", "--players", "2"
]);
assert.deepEqual(configure("?player=1&players=2", true), [
  "--player=1", "--players", "2"
]);

assert.deepEqual(configure("?bot=../bots/Dragon.bas:3&bot=other/Dragon.bas"), [
  "--bot", "/web/bot0/Dragon.bas:3", "--bot", "/web/bot1/Dragon.bas"
]);
assert.deepEqual(configure("?bot=my%2520bot.BAS"), [
  "--bot", "/web/bot0/my bot.BAS"
]);
assert.deepEqual(configure("?replay=query.replay"), [
  "--replay", "/web/replay.replay"
]);
assert.deepEqual(configure("?bot=base.bas:9&player=6&play=false"), [
  "--bot", "/web/bot0/base.bas:9", "--player=6", "--play", "false"
]);
assert.deepEqual(configure("?bot=https://example.com/%252Fescape.bas"), [
  "--bot", "/web/bot0/_escape.bas"
]);
assert.deepEqual(configure("?draft-mode=open&player=1"), [
  "--draft-mode", "open", "--player=1"
]);

function loadReplay(query, hash, body, maxReplayBytes) {
  return new Promise((resolve, reject) => {
    const Module = {
      polyworldMaxReplayBytes: maxReplayBytes,
      FS_createPath() {},
      FS_createDataFile(directory, name, bytes) {
        assert.equal(directory + "/" + name, "/web/replay.replay");
        this.replay = Buffer.from(bytes);
      },
      addRunDependency() {},
      removeRunDependency() { resolve(this.replay); },
      polyworldError(message) { reject(new Error(message)); }
    };
    vm.runInNewContext(source, {
      Module, URL, URLSearchParams, Uint8Array, Blob, DecompressionStream,
      window: {location: {search: query, hash,
        href: "https://example.com/games/game.html" + query + hash}},
      console: {error() {}},
      async fetch(url) {
        assert.equal(url, "https://example.com/games/record.replay");
        return {ok: true, body};
      }
    });
    assert.deepEqual(Array.from(Module.arguments), ["--replay", "/web/replay.replay"]);
    Module.preRun[0]();
  });
}

const replay = Buffer.from("POLYWORLDREPLAY test bytes");
assert.deepEqual(await loadReplay("?replay=record.replay", "#replay=ignored",
  new Blob([replay]).stream()), replay);
assert.deepEqual(await loadReplay("", "#replay=record.replay",
  new Blob([gzipSync(replay)]).stream()), replay);

const mebibyte = new Uint8Array(1024 * 1024);
function largeReplayStream() {
  let rawChunks = 0;
  return new ReadableStream({pull(controller) {
    if (rawChunks === 65) {
      controller.close();
    } else {
      rawChunks++;
      controller.enqueue(mebibyte);
    }
  }});
}
await assert.rejects(loadReplay("?replay=record.replay", "",
  largeReplayStream()), /64 MiB/);
assert.equal((await loadReplay("?replay=record.replay", "",
  largeReplayStream(), 65 * 1024 * 1024)).length, 65 * 1024 * 1024);

const replayUrl = "?replay=record.replay";
const customLimit = 128;
const exact = Buffer.alloc(customLimit);
const over = Buffer.alloc(customLimit + 1);
for (const encode of [bytes => bytes, gzipSync]) {
  assert.deepEqual(await loadReplay(replayUrl, "",
    new Blob([encode(exact)]).stream(), customLimit), exact);
  await assert.rejects(loadReplay(replayUrl, "",
    new Blob([encode(over)]).stream(), customLimit), /128 bytes/);
}

const compressedOver = gzipSync(exact.map((_value, index) => index));
assert(compressedOver.length > customLimit);
await assert.rejects(loadReplay(replayUrl, "",
  new Blob([compressedOver]).stream(), customLimit), /128 bytes/);

for (const invalid of [0, -1, 3.5, Infinity, "128", Number.MAX_SAFE_INTEGER + 1]) {
  await assert.rejects(loadReplay(replayUrl, "", new Blob([replay]).stream(), invalid),
    /polyworldMaxReplayBytes must be a positive safe integer/);
}

// A menu visit owns its picker and drop listener. No URL input is required.
const canvas = new EventTarget();
let picker;
const Module = {polyworldMaxReplayBytes: customLimit};
vm.runInNewContext(source, {
  Module, URL, URLSearchParams, Uint8Array, Blob, DecompressionStream,
  window: {location: {search: ""}},
  document: {
    createElement(type) {
      assert.equal(type, "input");
      return {
        click() { this.clicked = true; },
        remove() { picker = null; }
      };
    },
    body: {appendChild(input) { picker = input; }}
  }
});
const imports = Module.createReplayImports(canvas);
async function nextFile() {
  for (let attempt = 0; attempt < 100; attempt++) {
    const result = imports.poll();
    if (result) return result;
    await new Promise(resolve => setImmediate(resolve));
  }
  assert.fail("Timed out reading replay");
}
function drop(files) {
  const event = new Event("drop", {cancelable: true});
  event.dataTransfer = {files};
  canvas.dispatchEvent(event);
  return event.defaultPrevented;
}
imports.pick();
assert(picker.clicked && picker.accept.includes(".replay"));
picker.files = [];
picker.onchange();
assert.equal(imports.poll(), null);
picker.files = [new File([replay], "local.replay")];
picker.onchange();
assert.equal(picker.value, "");
assert.deepEqual(Buffer.from((await nextFile()).bytes), replay);
assert(drop([
  {size: customLimit + 1, stream() { assert.fail("Read oversized file"); }},
  new File([gzipSync(over)], "large.replay.gz"),
  new File([], "empty.replay"),
  new File([gzipSync(replay)], "match.replay.gz")
]));
assert.match((await nextFile()).error, /128 bytes/);
assert.match((await nextFile()).error, /128 bytes/);
assert.match((await nextFile()).error, /empty/);
const match = await nextFile();
assert.equal(match.name, "match.replay");
assert.deepEqual(Buffer.from(match.bytes), replay);
imports.close();
assert.equal(picker, null);
assert(!drop([new File([replay], "outside.replay")]));
assert.equal(imports.poll(), null);

console.log("Browser input arguments, bounded replay loading, picker and drops passed");
