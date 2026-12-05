/*
 * Minimal Node-compatible shim for the in-app plugin runtime.
 *
 * Plugins are authored as CommonJS modules. The shim provides the globals a
 * typical npm-style module expects, without shipping a full Node binary into
 * the APK. `require('todo')` returns the host bridge (API 3.0, namespaces only).
 *
 * ASYNC MODEL (v3.0):
 *   The QuickJS runtime is created with xhr:false, so flutter_js's native
 *   fetch/XHR polyfills are never loaded. Promise and async generators ARE
 *   available natively in QuickJS. The only network primitives are the
 *   gateway-backed fetch / net.batch / net.stream below: none opens a socket.
 *   They register work in __TODO_ASYNC_PENDING__ / stream buffers and enqueue
 *   an intent; the Dart host drives every request through the single
 *   HttpGateway and settles the Promise / pumps chunks back. Turning the
 *   Network Module off rejects all in-flight work, so the sandbox becomes
 *   purely local. No bypass: raw fetch/XHR/WebSocket/EventSource/sendBeacon
 *   are replaced and JS has no MethodChannel to reach the platform.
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

// Timers: no native event loop. Harmless no-ops so naive top-level module code
// does not crash; scheduling work through them is not supported.
function setTimeout(fn, _ms) { return 0; }
function clearTimeout(_id) {}
function setImmediate(fn) { return 0; }
function clearImmediate(_id) {}

// ---- Async bridge plumbing (host-driven) ---------------------------------
// These globals are allocated fresh on every PluginRuntime.evaluate call.
if (typeof __TODO_ASYNC_PENDING__ === 'undefined') var __TODO_ASYNC_PENDING__ = {};
if (typeof __TODO_ASYNC_STATE__ === 'undefined') var __TODO_ASYNC_STATE__ = { done: false, value: null, error: null };
if (typeof __TODO_NET_SEQ__ === 'undefined') var __TODO_NET_SEQ__ = 0;
if (typeof __TODO_STREAM_BUFFERS__ === 'undefined') var __TODO_STREAM_BUFFERS__ = {};

function __todoNextNetId() {
  __TODO_NET_SEQ__ += 1;
  return 'net_' + __TODO_NET_SEQ__;
}

function __todoRequestId(explicit) {
  return (typeof explicit === 'string' && explicit.length > 0) ? explicit : __todoNextNetId();
}

function __todoFetchSpec(url, opts) {
  opts = opts || {};
  return {
    requestId: __todoRequestId(opts.requestId),
    url: String(url),
    method: opts.method ? String(opts.method).toUpperCase() : 'GET',
    headers: opts.headers || {},
    body: opts.body == null ? null : String(opts.body)
  };
}

/** Response-like object so `await fetch(url).then(r => r.json())` works. */
function __todoResponse(status, body, ok) {
  var text = body == null ? '' : String(body);
  return {
    ok: !!ok,
    status: status,
    body: text,
    text: function () { return Promise.resolve(text); },
    json: function () {
      try { return Promise.resolve(JSON.parse(text)); }
      catch (e) { return Promise.reject(new Error('invalid JSON: ' + e)); }
    }
  };
}

/** Host calls this when the gateway finishes a fetch/batch request. */
function __todoSettle(requestId, ok, payload) {
  var pending = __TODO_ASYNC_PENDING__[requestId];
  if (!pending) return;
  delete __TODO_ASYNC_PENDING__[requestId];
  if (ok) {
    pending.resolve(__todoResponse(payload.status, payload.body, true));
  } else {
    pending.reject(new Error(payload && payload.error ? payload.error : 'network request failed'));
  }
}

/**
 * Host calls this to abort everything (e.g. Network Module turned off).
 * Rejects fetch/batch Promises AND closes all streams.
 */
function __todoSettleAll(ok, payload) {
  var keys = Object.keys(__TODO_ASYNC_PENDING__);
  for (var i = 0; i < keys.length; i++) __todoSettle(keys[i], ok, payload);
  var reason = payload && payload.error ? payload.error : 'network closed';
  var streams = Object.keys(__TODO_STREAM_BUFFERS__);
  for (var j = 0; j < streams.length; j++) {
    __todoPushChunk(streams[j], null, true, reason);
  }
}

/** Invoke a plugin handler and trap its (possibly async) outcome in state. */
function __todoRunHandler(name, payload) {
  var handler = (typeof module !== 'undefined' && module.exports &&
    typeof module.exports[name] === 'function') ? module.exports[name] : null;
  if (!handler) {
    __TODO_ASYNC_STATE__ = { done: true, value: null, error: null };
    return;
  }
  var result;
  try {
    result = handler(payload);
  } catch (e) {
    __TODO_ASYNC_STATE__ = { done: true, value: null, error: String(e) };
    return;
  }
  if (result && typeof result.then === 'function') {
    result.then(
      function (v) { __TODO_ASYNC_STATE__ = { done: true, value: v == null ? null : v, error: null }; },
      function (e) { __TODO_ASYNC_STATE__ = { done: true, value: null, error: String(e) }; }
    );
  } else {
    __TODO_ASYNC_STATE__ = { done: true, value: result == null ? null : result, error: null };
  }
}

// ---- fetch / batch --------------------------------------------------------
/**
 * fetch(url, opts) -> Promise<Response>
 * No socket is opened here. The request is handed to the host through the
 * `netFetch` intent; the host's single HttpGateway performs it and settles
 * the Promise. All URLs are validated by the gateway (HTTPS + allow-list).
 */
function fetch(url, opts) {
  var spec = __todoFetchSpec(url, opts);
  return new Promise(function (resolve, reject) {
    __TODO_ASYNC_PENDING__[spec.requestId] = { resolve: resolve, reject: reject, spec: spec };
    if (typeof __TODO_INTENTS__ === 'undefined') __TODO_INTENTS__ = [];
    __TODO_INTENTS__.push({ op: 'netFetch', args: spec });
  });
}

// ---- Streaming (chunked / SSE) -------------------------------------------
/**
 * net.stream(url, opts) -> AsyncIterable<string>.
 * Each `for await (const chunk of ...)` step is satisfied by a chunk the host
 * pushes via __todoPushChunk. done/error close the iterator. The request is
 * enqueued as a `netStream` intent and gated like any other request.
 */
function __todoStream(url, opts) {
  var spec = __todoFetchSpec(url, opts);
  var id = spec.requestId;
  var buf = { chunks: [], done: false, error: null, waiters: [] };
  __TODO_STREAM_BUFFERS__[id] = buf;
  if (typeof __TODO_INTENTS__ === 'undefined') __TODO_INTENTS__ = [];
  __TODO_INTENTS__.push({ op: 'netStream', args: spec });
  return {
    [Symbol.asyncIterator || '@@asyncIterator']: function () { return this; },
    next: function () {
      return new Promise(function (resolve, reject) {
        if (buf.chunks.length) {
          resolve({ value: buf.chunks.shift(), done: false });
        } else if (buf.error) {
          reject(new Error(buf.error));
        } else if (buf.done) {
          resolve({ value: undefined, done: true });
        } else {
          buf.waiters.push({ resolve: resolve, reject: reject });
        }
      });
    }
  };
}

/** Host pushes a decoded text chunk (or done/error) into a stream buffer. */
function __todoPushChunk(id, chunk, done, error) {
  var buf = __TODO_STREAM_BUFFERS__[id];
  if (!buf) return;
  if (chunk != null) buf.chunks.push(chunk);
  if (error) buf.error = error;
  if (done) buf.done = true;
  // Wake waiters in order while data is available, then close with done/error.
  while (buf.waiters.length > 0) {
    var w = buf.waiters.shift();
    if (buf.chunks.length) {
      w.resolve({ value: buf.chunks.shift(), done: false });
    } else if (buf.error) {
      w.reject(new Error(buf.error));
    } else if (buf.done) {
      w.resolve({ value: undefined, done: true });
    } else {
      buf.waiters.push(w);
      break;
    }
  }
}

// ---- Explicit cancellation -----------------------------------------------
/** Cancel one in-flight request by id: reject its Promise and close its stream. */
function __todoCancel(requestId) {
  var pending = __TODO_ASYNC_PENDING__[requestId];
  if (pending) {
    delete __TODO_ASYNC_PENDING__[requestId];
    pending.reject(new Error('cancelled'));
  }
  if (__TODO_STREAM_BUFFERS__[requestId]) {
    __todoPushChunk(requestId, null, true, 'cancelled');
  }
}

/** Cancel all in-flight requests. */
function __todoCancelAll() {
  __todoSettleAll(false, { error: 'cancelled' });
}

// ---- Locked-down bypasses -------------------------------------------------
// QuickJS has no DOM, so Image/script src do not exist. These constructors
// only exist if a polyfill loads them (we never load one with xhr:false), but
// we trap them explicitly so a future polyfill cannot silently open a bypass.
function __todoNetTrap(name) {
  return function () {
    throw new Error(name + ' is disabled in the plugin sandbox. Use todo.net.*; all traffic goes through the gated network module.');
  };
}
var XMLHttpRequest = __todoNetTrap('XMLHttpRequest');
var EventSource = __todoNetTrap('EventSource');
var WebSocket = __todoNetTrap('WebSocket');
var navigator = { sendBeacon: __todoNetTrap('navigator.sendBeacon') };
