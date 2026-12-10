## Bounded, origin-local replay storage for browser builds.

const
  WebReplayMaxEntries* = 40
  WebReplayMaxBytes* = 64 * 1024 * 1024

type
  WebReplayRequest* = distinct int32
  WebReplayResponse* = object
    ready*: bool
    data*, error*: string

proc pending*(request: WebReplayRequest): bool =
  int32(request) != 0

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(int, polyworldReplayRequest, (int operation, const char* gameText,
      const char* detailText, const char* bytes, int length, int entryLimit,
      int byteLimit), {
    const game = UTF8ToString(gameText);
    const detail = UTF8ToString(detailText);
    const state = Module['polyworldReplayStore'] ||
      (Module['polyworldReplayStore'] = {next: 0, requests: new Map()});
    const token = state.next = (state.next % 2147483647) + 1;
    const response = {};
    state.requests.set(token, response);
    const encoder = new TextEncoder();

    function open() {
      if (!state.database) {
        state.database = new Promise((resolve, reject) => {
          if (!window.indexedDB) return reject(new Error('Browser storage is unavailable.'));
          const request = window.indexedDB.open('polyworld-replays', 1);
          let blocked = false;
          request.onblocked = () => {
            blocked = true;
            reject(new Error('Close older game tabs to open replay storage.'));
          };
          request.onupgradeneeded = () => {
            const db = request.result;
            db.createObjectStore('entries', {keyPath: ['game', 'id']})
              .createIndex('game', 'game');
            db.createObjectStore('tapes');
          };
          request.onerror = () => reject(request.error);
          request.onsuccess = () => {
            const db = request.result;
            if (blocked) return db.close();
            db.onversionchange = db.onclose = () => {
              db.close();
              state.database = null;
            };
            resolve(db);
          };
        }).catch(error => {
          state.database = null;
          throw error;
        });
      }
      return state.database;
    }

    function newestFirst(a, b) {
      return b.order - a.order;
    }

    function read(db, store, query) {
      return new Promise((resolve, reject) => {
        const tx = db.transaction(store);
        const request = query(tx.objectStore(store));
        tx.oncomplete = () => resolve(request.result);
        tx.onabort = () => reject(tx.error || request.error);
      });
    }

    function store(db, id, tape, trim) {
      return new Promise((resolve, reject) => {
        const tx = db.transaction(['entries', 'tapes'], 'readwrite');
        const entries = tx.objectStore('entries');
        const tapes = tx.objectStore('tapes');
        const request = entries.index('game').getAll(game);
        let error;
        let remaining = 0;
        tx.oncomplete = () => resolve(id);
        tx.onerror = event => { if (!error) error = event.target.error; };
        tx.onabort = () => reject({error: error || tx.error, canTrim: remaining > 0});
        request.onsuccess = () => {
          try {
            const rows = request.result.sort(newestFirst);
            const order = rows.length ? rows[0].order + 1 : 1;
            let total = rows.reduce((sum, row) => sum + row.size, tape.size);
            for (let i = 0; rows.length &&
                (i < trim || rows.length >= entryLimit || total > byteLimit); i++) {
              const oldest = rows.pop();
              total -= oldest.size;
              entries.delete([game, oldest.id]);
              tapes.delete([game, oldest.id]);
            }
            remaining = rows.length;
            tapes.add(tape, [game, id]);
            entries.add({game, id, order, savedAt: Date.now(), size: tape.size,
              metadata: detail});
          } catch (cause) {
            error = cause;
            tx.abort();
          }
        };
      });
    }

    async function perform() {
      if (operation === 0) {
        if (length <= 0 || length > byteLimit) {
          throw new Error('This replay is empty or exceeds the browser library size limit.');
        }
        if (lengthBytesUTF8(detail) > 16 * 1024) {
          throw new Error('This replay has too much library metadata.');
        }
        // Copy the bytes before returning to WASM, which can grow or reuse its heap.
        const tape = new Blob([HEAPU8.subarray(bytes, bytes + length)],
          {type: 'application/octet-stream'});
        const id = Array.from(crypto.getRandomValues(new Uint8Array(16)),
          byte => byte.toString(16).padStart(2, '0')).join('');
        const db = await open();
        for (let trim = 0; ; trim = trim ? trim * 2 : 1) {
          try {
            return encoder.encode(await store(db, id, tape, trim));
          } catch (failure) {
            if (!failure.canTrim || failure.error?.name !== 'QuotaExceededError') {
              throw failure.error || failure;
            }
          }
        }
      }
      const db = await open();
      if (operation === 1) {
        const rows = await read(db, 'entries', store => store.index('game').getAll(game));
        return encoder.encode(JSON.stringify(rows.sort(newestFirst)
          .map(({id, savedAt, size, metadata}) => ({id, savedAt, size, metadata}))));
      }
      if (operation === 2) {
        const tape = await read(db, 'tapes', store => store.get([game, detail]));
        if (!tape) throw new Error('This replay is no longer in browser storage.');
        if (!(tape instanceof Blob) || tape.size <= 0 || tape.size > byteLimit) {
          throw new Error('This replay has an invalid size.');
        }
        return new Uint8Array(await tape.arrayBuffer());
      }
      return await new Promise((resolve, reject) => {
        const tx = db.transaction(['entries', 'tapes'], 'readwrite');
        tx.oncomplete = () => resolve(new Uint8Array());
        tx.onabort = () => reject(tx.error);
        tx.objectStore('entries').delete([game, detail]);
        tx.objectStore('tapes').delete([game, detail]);
      });
    }

    perform().then(data => {
      response.bytes = data;
      response.status = 1;
    }, error => {
      const message = error?.name === 'QuotaExceededError' ?
        'Browser replay storage is full.' :
        (error?.message || 'Browser replay storage is unavailable.');
      response.bytes = encoder.encode(message);
      response.status = 2;
    });
    return token;
  });
  EM_JS(int, polyworldReplayStatus, (int token), {
    return Module['polyworldReplayStore'].requests.get(token)?.status || 0;
  });
  EM_JS(int, polyworldReplayLength, (int token), {
    return Module['polyworldReplayStore'].requests.get(token).bytes.length;
  });
  EM_JS(void, polyworldReplayCopy, (int token, char* output), {
    HEAPU8.set(Module['polyworldReplayStore'].requests.get(token).bytes, output);
  });
  EM_JS(void, polyworldReplayRelease, (int token), {
    Module['polyworldReplayStore'].requests.delete(token);
  });
  EM_JS(int, polyworldReplayDownload, (const char* name, const char* bytes, int length), {
    try {
      const tape = new Blob([HEAPU8.subarray(bytes, bytes + length)],
        {type: 'application/octet-stream'});
      const url = URL.createObjectURL(tape);
      setTimeout(() => URL.revokeObjectURL(url), 10000);
      const link = document.createElement('a');
      link.href = url;
      link.download = UTF8ToString(name);
      document.body.appendChild(link);
      try {
        link.click();
      } finally {
        link.remove();
      }
      return 1;
    } catch (_) {
      return 0;
    }
  });
  """.}

  proc polyworldReplayRequest(operation: cint, game, detail, bytes: cstring,
    length, entryLimit, byteLimit: cint): cint {.importc, nodecl.}
  proc polyworldReplayStatus(token: cint): cint {.importc, nodecl.}
  proc polyworldReplayLength(token: cint): cint {.importc, nodecl.}
  proc polyworldReplayCopy(token: cint, output: cstring) {.importc, nodecl.}
  proc polyworldReplayRelease(token: cint) {.importc, nodecl.}
  proc polyworldReplayDownload(name, bytes: cstring, length: cint): cint {.importc, nodecl.}

  proc beginRequest(operation: cint, game, detail: string, bytes = ""): WebReplayRequest =
    WebReplayRequest(polyworldReplayRequest(operation, game.cstring, detail.cstring,
      bytes.cstring, bytes.len.cint, WebReplayMaxEntries.cint, WebReplayMaxBytes.cint))

  proc beginWebReplaySave*(game, metadata, bytes: string): WebReplayRequest =
    ## Returns the saved tape ID after committing its bytes and entry together.
    beginRequest(0, game, metadata, bytes)

  proc beginWebReplayList*(game: string): WebReplayRequest =
    ## Returns JSON metadata newest first. Replay bodies are fetched separately.
    beginRequest(1, game, "")

  proc beginWebReplayLoad*(game, id: string): WebReplayRequest =
    ## Returns the original binary tape, including embedded zero bytes.
    beginRequest(2, game, id)

  proc beginWebReplayDelete*(game, id: string): WebReplayRequest =
    ## Deletes one library entry and its recording in the same transaction.
    beginRequest(3, game, id)

  proc cancelWebReplay*(request: var WebReplayRequest) =
    ## Releases the response. An already submitted storage transaction can complete.
    if request.pending:
      polyworldReplayRelease(int32(request).cint)
      request = WebReplayRequest(0)

  proc pollWebReplay*(request: var WebReplayRequest): WebReplayResponse =
    ## Consumes a completed response and leaves the request idle.
    if not request.pending: return
    let token = int32(request).cint
    let status = polyworldReplayStatus(token)
    if status == 0: return
    var bytes = newString(polyworldReplayLength(token).int)
    if bytes.len > 0:
      polyworldReplayCopy(token, bytes.cstring)
    request.cancelWebReplay()
    result.ready = true
    if status == 1:
      result.data = move(bytes)
    else:
      result.error = move(bytes)

  proc downloadWebReplay*(name, bytes: string): bool =
    ## Starts a normal browser download from the original binary tape.
    polyworldReplayDownload(name.cstring, bytes.cstring, bytes.len.cint) != 0
