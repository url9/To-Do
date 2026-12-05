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

/*
 * ---- No-async sandbox guard ----------------------------------------------
 * The embedded QuickJS runtime has no event loop: timers fire synchronously
 * and there is no microtask queue. Async constructs cannot work here. Rather
 * than let a plugin hang or silently return `{}`, we replace the usual async
 * entry points with traps that throw a clear, actionable error the moment a
 * plugin reaches for them. Plugins must be synchronous: start work with an
 * intent and read the result back from the injected snapshot.
 */
function __todoAsyncTrap(name) {
  return function () {
    throw new Error(name + ' is not available in the plugin sandbox (no async event loop). ' +
      'Plugin handlers must be synchronous: enqueue an intent and read the result from the snapshot.');
  };
}
var Promise = __todoAsyncTrap('Promise');
Promise.resolve = __todoAsyncTrap('Promise.resolve');
Promise.reject = __todoAsyncTrap('Promise.reject');
Promise.all = __todoAsyncTrap('Promise.all');
Promise.race = __todoAsyncTrap('Promise.race');
var fetch = __todoAsyncTrap('fetch');
var XMLHttpRequest = __todoAsyncTrap('XMLHttpRequest');
var setInterval = __todoAsyncTrap('setInterval');
var queueMicrotask = __todoAsyncTrap('queueMicrotask');
