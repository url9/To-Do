/*
 * Minimal Node-compatible shim for the in-app plugin runtime.
 *
 * Plugins are authored as CommonJS modules. The shim provides the globals a
 * typical npm-style module expects, without shipping a full Node binary into
 * the APK. `require('todo')` returns the host bridge (API 3.4, namespaces only).
 *
 * ASYNC MODEL (v3.0+):
 *   The QuickJS runtime is created with xhr:false, so flutter_js's native
 *   fetch/XHR polyfills are never loaded. Promise and async generators ARE
 *   available natively in QuickJS. The only network primitives are the
 *   gateway-backed fetch / net.batch / net.stream / net.remote below: none
 *   opens a socket. They register work in __TODO_ASYNC_PENDING__ / stream
 *   buffers and enqueue an intent; the Dart host drives every request through
 *   the single HttpGateway and settles the Promise / pumps chunks back.
 *
 * HOST RPC (v3.4):
 *   __todoCall(method, args) is the generic host-request primitive behind
 *   fs.* and job.start: it enqueues a `hostCall` intent and resolves when the
 *   host settles it. Binary/file bytes never enter the JS heap — the host
 *   holds file handles and returns ids / base64 only when explicitly asked.
 *
 * CRYPTO (v3.4):
 *   SHA-1 and HMAC-SHA1 are implemented here in pure JS (QuickJS has no
 *   `crypto` module). They take and return strings, which is all a COS
 *   signature needs. No file bytes are ever hashed in JS.
 *
 * Turning the Network Module off rejects all in-flight work, so the sandbox
 * becomes purely local. No bypass: raw fetch/XHR/WebSocket/EventSource/
 * sendBeacon are replaced and JS has no MethodChannel to reach the platform.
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

// Timers: there is no native event loop. These stay harmless no-ops so naive
// top-level module code does not crash, but scheduling work through them is
// NOT supported — use `await` on a bridge Promise instead (see README).
function setTimeout(fn, _ms) { return 0; }
function clearTimeout(_id) {}
function setImmediate(fn) { return 0; }
function clearImmediate(_id) {}

// ---- Async bridge plumbing (host-driven) ---------------------------------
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
  var spec = {
    requestId: __todoRequestId(opts.requestId),
    url: String(url),
    method: opts.method ? String(opts.method).toUpperCase() : 'GET',
    headers: opts.headers || {},
    body: null,
    bodyEncoding: null,
    bodyFile: null,
    responseType: opts.responseType ? String(opts.responseType) : 'text',
    timeoutMs: null,
    maxResponseBytes: null,
    followRedirects: true
  };
  if (opts.bodyFile != null) {
    spec.bodyFile = String(opts.bodyFile);
  } else if (opts.body != null) {
    spec.body = String(opts.body);
    spec.bodyEncoding = opts.bodyEncoding === 'base64' ? 'base64' : 'utf8';
  }
  if (opts.timeoutMs != null) spec.timeoutMs = Number(opts.timeoutMs);
  if (opts.maxResponseBytes != null) spec.maxResponseBytes = Number(opts.maxResponseBytes);
  if (opts.followRedirects != null) spec.followRedirects = !!opts.followRedirects;
  return spec;
}

/**
 * Normalizes a host settlement payload. The host injects a JSON object literal,
 * but a payload may also arrive as an escaped JSON string (older hosts
 * double-encoded it) or as a bare reason (`__todoSettleAll(false, "timeout")`).
 * Reading `payload.status` off any of those silently yields an empty Response,
 * so every settle entry point funnels through here first.
 */
function __todoPayload(payload) {
  if (typeof payload !== 'string') return payload || {};
  var text = payload.trim();
  if (text.charAt(0) !== '{' && text.charAt(0) !== '[') return { error: text };
  try { return JSON.parse(text); } catch (e) { return {}; }
}

/** Response-like object so `await fetch(url).then(r => r.json())` works. */
function __todoResponse(payload) {
  payload = __todoPayload(payload);
  var text = payload.body == null ? '' : String(payload.body);
  var resp = {
    ok: !!payload.ok,
    status: payload.status == null ? 0 : payload.status,
    statusText: payload.statusText == null ? '' : String(payload.statusText),
    headers: payload.headers || {},
    body: text,
    text: function () { return Promise.resolve(text); },
    json: function () {
      try { return Promise.resolve(JSON.parse(text)); }
      catch (e) { return Promise.reject(new Error('invalid JSON: ' + e)); }
    }
  };
  if (payload.bodyBase64 != null) {
    resp.base64 = function () { return Promise.resolve(String(payload.bodyBase64)); };
  }
  if (payload.encoding != null) resp.encoding = payload.encoding;
  if (payload.fileId != null) resp.fileId = payload.fileId;
  if (payload.size != null) resp.size = payload.size;
  if (payload.truncated) resp.truncated = true;
  return resp;
}

/** Host calls this when the gateway finishes a fetch/batch request. */
function __todoSettle(requestId, ok, payload) {
  var pending = __TODO_ASYNC_PENDING__[requestId];
  if (!pending) return;
  payload = __todoPayload(payload);
  delete __TODO_ASYNC_PENDING__[requestId];
  if (ok) {
    pending.resolve(__todoResponse(payload));
  } else {
    pending.reject(new Error(payload && payload.error ? payload.error : 'network request failed'));
  }
}

/**
 * Host calls this to settle a generic hostCall (fs.*, remote.*, job.start).
 * Unlike __todoSettle it resolves with the raw payload map, not a Response.
 */
function __todoSettleValue(requestId, ok, payload) {
  var pending = __TODO_ASYNC_PENDING__[requestId];
  if (!pending) return;
  payload = __todoPayload(payload);
  delete __TODO_ASYNC_PENDING__[requestId];
  if (ok) {
    pending.resolve(payload);
  } else {
    pending.reject(new Error(payload && payload.error ? payload.error : 'host call failed'));
  }
}

/**
 * Host calls this to abort everything (e.g. Network Module turned off).
 * Rejects fetch/batch/hostCall Promises AND closes all streams.
 */
function __todoSettleAll(ok, payload) {
  payload = __todoPayload(payload);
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

/** Generic host RPC: fs.*, job.start, remote internals. */
function __todoCall(method, args) {
  var id = __todoNextNetId();
  return new Promise(function (resolve, reject) {
    __TODO_ASYNC_PENDING__[id] = { resolve: resolve, reject: reject, spec: { kind: 'hostCall', method: method } };
    if (typeof __TODO_INTENTS__ === 'undefined') __TODO_INTENTS__ = [];
    __TODO_INTENTS__.push({ op: 'hostCall', args: { requestId: id, method: String(method), args: args || {} } });
  });
}

// ---- Streaming (chunked / SSE) -------------------------------------------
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

function __todoCancelAll() {
  __todoSettleAll(false, { error: 'cancelled' });
}

// ---- Text encoders (QuickJS has no TextEncoder/atob) ---------------------
var __B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

if (typeof btoa === 'undefined') {
  var btoa = function (input) {
    var str = String(input);
    var out = '';
    for (var i = 0; i < str.length; i += 3) {
      var c1 = str.charCodeAt(i) & 0xFF;
      var has2 = i + 1 < str.length;
      var has3 = i + 2 < str.length;
      var c2 = has2 ? (str.charCodeAt(i + 1) & 0xFF) : 0;
      var c3 = has3 ? (str.charCodeAt(i + 2) & 0xFF) : 0;
      var e1 = c1 >> 2;
      var e2 = ((c1 & 3) << 4) | (c2 >> 4);
      var e3 = has2 ? (((c2 & 15) << 2) | (c3 >> 6)) : 64;
      var e4 = has3 ? (c3 & 63) : 64;
      out += __B64.charAt(e1) + __B64.charAt(e2) +
        (e3 === 64 ? '=' : __B64.charAt(e3)) +
        (e4 === 64 ? '=' : __B64.charAt(e4));
    }
    return out;
  };
}

if (typeof atob === 'undefined') {
  var atob = function (input) {
    var str = String(input).replace(/[^A-Za-z0-9+/=]/g, '');
    var out = '';
    for (var i = 0; i < str.length; i += 4) {
      var e1 = __B64.indexOf(str.charAt(i));
      var e2 = __B64.indexOf(str.charAt(i + 1));
      var e3 = str.charAt(i + 2) === '=' ? 64 : __B64.indexOf(str.charAt(i + 2));
      var e4 = str.charAt(i + 3) === '=' ? 64 : __B64.indexOf(str.charAt(i + 3));
      out += String.fromCharCode((e1 << 2) | (e2 >> 4));
      if (e3 !== 64) out += String.fromCharCode(((e2 & 15) << 4) | (e3 >> 2));
      if (e4 !== 64) out += String.fromCharCode(((e3 & 3) << 6) | e4);
    }
    return out;
  };
}

if (typeof TextEncoder === 'undefined') {
  var TextEncoder = function () {};
  TextEncoder.prototype.encode = function (str) {
    str = String(str);
    var bytes = [];
    for (var i = 0; i < str.length; i++) {
      var code = str.charCodeAt(i);
      if (code < 0x80) {
        bytes.push(code);
      } else if (code < 0x800) {
        bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F));
      } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < str.length) {
        var next = str.charCodeAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          var cp = 0x10000 + ((code - 0xD800) << 10) + (next - 0xDC00);
          bytes.push(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
          i++;
        } else {
          bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F));
        }
      } else {
        bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F));
      }
    }
    return new Uint8Array(bytes);
  };
}

if (typeof TextDecoder === 'undefined') {
  var TextDecoder = function () {};
  TextDecoder.prototype.decode = function (input) {
    var bytes = (input && input.length != null) ? input : [];
    var out = '';
    for (var i = 0; i < bytes.length;) {
      var b = bytes[i++];
      if (b < 0x80) {
        out += String.fromCharCode(b);
      } else if (b < 0xE0) {
        var b2 = bytes[i++];
        out += String.fromCharCode(((b & 0x1F) << 6) | (b2 & 0x3F));
      } else if (b < 0xF0) {
        var b2b = bytes[i++], b3 = bytes[i++];
        out += String.fromCharCode(((b & 0x0F) << 12) | ((b2b & 0x3F) << 6) | (b3 & 0x3F));
      } else {
        var b2c = bytes[i++], b3c = bytes[i++], b4 = bytes[i++];
        var cp = ((b & 7) << 18) | ((b2c & 0x3F) << 12) | ((b3c & 0x3F) << 6) | (b4 & 0x3F);
        cp -= 0x10000;
        out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF));
      }
    }
    return out;
  };
}

// ---- SHA-1 / HMAC-SHA1 (pure JS; COS signing needs only these) -----------
function __todoSha1Bytes(bytes) {
  var ml = bytes.length;
  var withOne = ml + 1;
  var total = ((withOne + 8 + 63) >> 6) << 6;
  var msg = new Uint8Array(total);
  for (var i = 0; i < ml; i++) msg[i] = bytes[i];
  msg[ml] = 0x80;
  var bitHi = Math.floor((ml * 8) / 4294967296);
  var bitLo = (ml * 8) >>> 0;
  msg[total - 8] = (bitHi >>> 24) & 0xFF;
  msg[total - 7] = (bitHi >>> 16) & 0xFF;
  msg[total - 6] = (bitHi >>> 8) & 0xFF;
  msg[total - 5] = bitHi & 0xFF;
  msg[total - 4] = (bitLo >>> 24) & 0xFF;
  msg[total - 3] = (bitLo >>> 16) & 0xFF;
  msg[total - 2] = (bitLo >>> 8) & 0xFF;
  msg[total - 1] = bitLo & 0xFF;

  var h0 = 0x67452301, h1 = 0xEFCDAB89, h2 = 0x98BADCFE, h3 = 0x10325476, h4 = 0xC3D2E1F0;
  var w = new Array(80);
  for (var off = 0; off < total; off += 64) {
    for (var t = 0; t < 16; t++) {
      w[t] = ((msg[off + t * 4] << 24) | (msg[off + t * 4 + 1] << 16) |
        (msg[off + t * 4 + 2] << 8) | msg[off + t * 4 + 3]) | 0;
    }
    for (var t2 = 16; t2 < 80; t2++) {
      var x = w[t2 - 3] ^ w[t2 - 8] ^ w[t2 - 14] ^ w[t2 - 16];
      w[t2] = ((x << 1) | (x >>> 31)) | 0;
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4;
    for (var t3 = 0; t3 < 80; t3++) {
      var f, k;
      if (t3 < 20) { f = (b & c) | ((~b) & d); k = 0x5A827999; }
      else if (t3 < 40) { f = b ^ c ^ d; k = 0x6ED9EBA1; }
      else if (t3 < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC; }
      else { f = b ^ c ^ d; k = 0xCA62C1D6; }
      var temp = ((((a << 5) | (a >>> 27)) + f + e + k + w[t3]) | 0);
      e = d; d = c; c = ((b << 30) | (b >>> 2)) | 0; b = a; a = temp;
    }
    h0 = (h0 + a) | 0; h1 = (h1 + b) | 0; h2 = (h2 + c) | 0; h3 = (h3 + d) | 0; h4 = (h4 + e) | 0;
  }
  var out = new Uint8Array(20);
  var hs = [h0, h1, h2, h3, h4];
  for (var j = 0; j < 5; j++) {
    out[j * 4] = (hs[j] >>> 24) & 0xFF;
    out[j * 4 + 1] = (hs[j] >>> 16) & 0xFF;
    out[j * 4 + 2] = (hs[j] >>> 8) & 0xFF;
    out[j * 4 + 3] = hs[j] & 0xFF;
  }
  return out;
}

function __todoHmacSha1Bytes(keyBytes, msgBytes) {
  var key = keyBytes;
  if (key.length > 64) key = __todoSha1Bytes(key);
  var k = new Uint8Array(64);
  for (var i = 0; i < key.length; i++) k[i] = key[i];
  var ipad = new Uint8Array(64 + msgBytes.length);
  var opad = new Uint8Array(64);
  for (var j = 0; j < 64; j++) {
    ipad[j] = k[j] ^ 0x36;
    opad[j] = k[j] ^ 0x5C;
  }
  for (var m = 0; m < msgBytes.length; m++) ipad[64 + m] = msgBytes[m];
  var inner = __todoSha1Bytes(ipad);
  var outer = new Uint8Array(64 + 20);
  for (var n = 0; n < 64; n++) outer[n] = opad[n];
  for (var p = 0; p < 20; p++) outer[64 + p] = inner[p];
  return __todoSha1Bytes(outer);
}

function __todoBytesToString(bytes) {
  var out = '';
  for (var i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
  return out;
}

function __todoEncodeBytes(bytes, as) {
  if (as === 'base64') return btoa(__todoBytesToString(bytes));
  var hex = '';
  for (var i = 0; i < bytes.length; i++) {
    var h = bytes[i].toString(16);
    hex += h.length === 1 ? '0' + h : h;
  }
  return hex;
}

function __todoUtf8(str) {
  return new TextEncoder().encode(String(str));
}

/** Global entry points consumed by the bridge's crypto namespace. */
function __todoDigest(algo, data, opts) {
  opts = opts || {};
  var name = String(algo || 'sha1').toLowerCase();
  if (name !== 'sha1') throw new Error('unsupported digest: ' + name);
  return __todoEncodeBytes(__todoSha1Bytes(__todoUtf8(data)), opts.as || 'hex');
}

function __todoHmac(algo, key, data, opts) {
  opts = opts || {};
  var name = String(algo || 'sha1').toLowerCase();
  if (name !== 'sha1') throw new Error('unsupported hmac: ' + name);
  return __todoEncodeBytes(__todoHmacSha1Bytes(__todoUtf8(key), __todoUtf8(data)), opts.as || 'hex');
}

// ---- Locked-down bypasses -------------------------------------------------
function __todoNetTrap(name) {
  return function () {
    throw new Error(name + ' is disabled in the plugin sandbox. Use todo.net.*; all traffic goes through the gated network module.');
  };
}
var XMLHttpRequest = __todoNetTrap('XMLHttpRequest');
var EventSource = __todoNetTrap('EventSource');
var WebSocket = __todoNetTrap('WebSocket');
var navigator = { sendBeacon: __todoNetTrap('navigator.sendBeacon') };
