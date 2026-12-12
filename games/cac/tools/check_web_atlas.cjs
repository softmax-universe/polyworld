/* Build CaC with the in-memory atlas smoke check, then run its Wasm/preload
 * under Node. The check stops before window creation and needs no WebGL.
 *   CAC_WEB_DIR=build/check-atlas tools/build_web.sh -d:cacWebAtlasCheck --debuginfo:off
 *   node tools/check_web_atlas.cjs build/check-atlas
 */
const fs = require('node:fs');
const path = require('node:path');

if (process.argv.length !== 3) {
  throw new Error('Usage: node tools/check_web_atlas.cjs BUNDLE_DIRECTORY');
}
const bundle = path.resolve(process.argv[2]);
const filename = path.join(bundle, 'cac.js');
const source = fs.readFileSync(filename, 'utf8');
const timer = setTimeout(() => {
  console.error('Wasm atlas startup timed out');
  process.exit(1);
}, 60000);
const settings = {
  arguments: ['--player', '1', '--seed', '42', '--mute'],
  locateFile: name => path.join(bundle, name),
  print(line) {
    console.log(line);
    if (line === 'CaC UI atlas check passed.') {
      clearTimeout(timer);
      process.exit(0);
    }
  },
  printErr: console.error,
  onExit(status) {
    clearTimeout(timer);
    console.error('Game exited before completing its UI atlas: ' + status);
    process.exit(1);
  }
};
new Function('require', '__dirname', '__filename', 'module', 'Module', source)(
  require, bundle, filename, {exports: {}}, settings);
