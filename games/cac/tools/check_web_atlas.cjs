/* Run the shipped Wasm and preload through UI-atlas creation, stopping before
 * WebGL/window creation. This checks browser packing, not visual gameplay.
 * Usage: node tools/check_web_atlas.cjs build/amethyst-hud-N
 */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

if (process.argv.length !== 3) {
  throw new Error('Usage: node tools/check_web_atlas.cjs BUNDLE_DIRECTORY');
}
const bundle = path.resolve(process.argv[2]);
const filename = path.join(bundle, 'cac.js');
let source = fs.readFileSync(filename, 'utf8');
const boundary = 'function setup_windy_runtime() {';
assert.equal(source.split(boundary).length, 2, 'Window boundary changed');
// This local harness changes only the window boundary. All asset decoding,
// font rasterization, packing and atlas writing execute in the shipped Wasm.
source = source.replace(boundary,
  boundary + '\n  return Module.checkCompletedUiAtlas(FS);');
const timer = setTimeout(() => {
  console.error('Wasm atlas startup timed out');
  process.exit(1);
}, 60000);
const settings = {
  arguments: ['--player', '1', '--seed', '42', '--mute'],
  locateFile: name => path.join(bundle, name),
  print: console.log,
  printErr: console.error,
  checkCompletedUiAtlas(filesystem) {
    const png = Buffer.from(filesystem.readFile('/cac.atlas.png'));
    assert.equal(png.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');
    let metadata;
    for (let offset = 8; offset < png.length;) {
      const length = png.readUInt32BE(offset);
      const type = png.toString('ascii', offset + 4, offset + 8);
      if (type === 'siAT') {
        metadata = JSON.parse(png.toString('utf8', offset + 8, offset + 8 + length));
      }
      offset += length + 12;
    }
    assert.ok(metadata, 'Completed atlas metadata is absent');
    for (const key of ['amethyst/frame/match-hint', 'amethyst/face/match-hint',
      'amethyst/frame/match-turn-seal', 'amethyst/frame/match-player',
      'amethyst/face/match-player', 'amethyst/light/match-player', 'hud/status-line']) {
      assert.ok(metadata.entries[key], 'Missing packed HUD asset: ' + key);
    }
    for (const key of ['amethyst/result-frame/0', 'amethyst/result-frame/2',
      'amethyst/face/match-result', 'amethyst/result-divider/0']) {
      assert.ok(metadata.entries[key], 'Missing ceremonial result layer: ' + key);
    }
    for (const name of ['life-heart', 'energy-gem', 'energy-ready', 'energy-spent', 'energy-locked']) {
      assert.ok(metadata.entries['amethyst/match-stat/' + name], 'Missing match stat: ' + name);
      assert.ok(metadata.entries['hud/' + name], 'Missing frozen HUD stat: ' + name);
    }
    clearTimeout(timer);
    console.log('Production Wasm/preload built the complete ' +
      png.readUInt32BE(16) + ' × ' + png.readUInt32BE(20) +
      ' UI atlas, including hint layers and legacy HUD. Stopped before WebGL.');
    process.exit(0);
  },
  onExit(status) {
    clearTimeout(timer);
    console.error('Game exited before completing its UI atlas: ' + status);
    process.exit(1);
  }
};
new Function('require', '__dirname', '__filename', 'module', 'Module', source)(
  require, bundle, filename, {exports: {}}, settings);
