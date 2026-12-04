/*
 * Minimal Node-compatible shim for the in-app plugin runtime.
 *
 * Plugins are authored as CommonJS modules. The shim provides the globals a
 * typical npm-style module expects, without shipping a full Node binary into
 * the APK. `require('todo')` returns an empty object unless the host injects a
 * bridge; declarative plugins do not need it.
 */
var process = {
  version: 'v22.13.1-mobile',
  platform: 'android',
  arch: 'arm64',
  env: { NODE_ENV: 'production' },
  argv: []
};

var module = { exports: {} };
var exports = module.exports;
var __todoRegistry = {};

function require(id) {
  if (id === 'todo') {
    var root = typeof globalThis !== 'undefined' ? globalThis : this;
    if (typeof TodoBridge !== 'undefined') return TodoBridge;
    if (root && root.TodoBridge) return root.TodoBridge;
    return {};
  }
  if (Object.prototype.hasOwnProperty.call(__todoRegistry, id)) return __todoRegistry[id];
  return {};
}

function setTimeout(fn, _ms) { return fn; }
function clearTimeout(_id) {}
