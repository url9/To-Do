import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Normalizes a user-entered host for the allow-list.
///
/// Accepts a bare host (`api.example.com`), a wildcard prefix (`*.example.com`)
/// or a pasted URL (`https://api.example.com/path`), and returns the lowercase
/// hostname with the wildcard stripped, or null when the input is not a valid
/// host. Subdomains are already covered by [HttpGateway.validateUrl], so the
/// wildcard is cosmetic. Keeping this pure makes it unit-testable without a
/// gateway instance.
String? normalizeHttpHost(String raw) {
  var value = raw.trim().toLowerCase();
  if (value.isEmpty) return null;
  if (value.startsWith('*.')) value = value.substring(2);
  if (value.contains('://')) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return null;
    value = uri.host;
  } else {
    final slash = value.indexOf('/');
    if (slash >= 0) value = value.substring(0, slash);
  }
  if (value.isEmpty || value.length > 253) return null;
  final labels = value.split('.');
  if (labels.isEmpty) return null;
  for (final label in labels) {
    if (label.isEmpty || label.length > 63) return null;
    if (!RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?$').hasMatch(label)) return null;
  }
  return value;
}

/// A completed (or failed) plugin HTTP request, exposed to plugins through the
/// bridge snapshot under `httpResults` and read back with `httpResult(id)`.
///
/// Plugin handlers run synchronously in QuickJS and cannot await. A request is
/// therefore started by an intent and its outcome delivered on a later handler
/// invocation via the snapshot — the same two-phase pattern used by OAuth.
class HttpResult {
  const HttpResult({
    required this.requestId,
    required this.ok,
    this.status,
    this.statusText,
    this.body,
    this.bodyBase64,
    this.headers,
    this.error,
    this.truncated = false,
  });

  final String requestId;
  final bool ok;
  final int? status;
  final String? statusText;
  final String? body;

  /// Base64 of the raw response bytes. Populated when the caller asked for a
  /// binary response; null for plain text responses (kept out of the snapshot
  /// when unused so text responses stay small).
  final String? bodyBase64;
  final Map<String, String>? headers;
  final String? error;
  final bool truncated;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'requestId': requestId,
        'ok': ok,
        if (status != null) 'status': status,
        if (statusText != null) 'statusText': statusText,
        if (body != null) 'body': body,
        if (bodyBase64 != null) 'bodyBase64': bodyBase64,
        if (headers != null && headers!.isNotEmpty) 'headers': headers,
        if (error != null) 'error': error,
        if (truncated) 'truncated': true,
      };
}

/// Transport-agnostic request handed to an [HttpTransport].
class HttpRequest {
  const HttpRequest({
    required this.requestId,
    required this.uri,
    required this.method,
    required this.headers,
    this.body,
    this.bodyBytes,
    required this.timeout,
    this.followRedirects = true,
  });

  final String requestId;
  final Uri uri;
  final String method;
  final Map<String, String> headers;

  /// Text body (UTF-8). Mutually exclusive with [bodyBytes].
  final String? body;

  /// Raw body bytes for binary uploads (base64 decoded or a file handle read
  /// by the host). Takes precedence over [body] when non-null.
  final List<int>? bodyBytes;
  final Duration timeout;
  final bool followRedirects;
}

/// Raw transport response.
class HttpResponse {
  const HttpResponse({
    required this.status,
    required this.body,
    this.bodyBytes,
    this.headers = const <String, String>{},
    this.statusText = '',
  });

  final int status;

  /// Best-effort UTF-8 decode of the body. Binary consumers use [bodyBytes].
  final String body;
  final List<int>? bodyBytes;
  final Map<String, String> headers;
  final String statusText;
}

/// Platform boundary for actually sending bytes. Split out so the gateway can
/// be unit tested with a fake and no real network, mirroring OAuthPlatform.
abstract class HttpTransport {
  Future<HttpResponse> send(HttpRequest request);

  /// Aborts an in-flight request by id. Implementations must be safe to call
  /// for unknown or already-finished ids.
  void cancel(String requestId);

  void cancelAll();

  /// Streaming transport. The default performs a normal [send] and emits the
  /// whole body as one chunk, so existing fakes keep working. Real transports
  /// override this to emit decoded text chunks incrementally as bytes arrive.
  Stream<String> stream(HttpRequest request) async* {
    final response = await send(request);
    yield response.body;
  }
}

/// Default transport backed by dart:io HttpClient — no third-party dependency
/// (the project deliberately avoids adding plugins after a JNI crash in v0.1).
class IoHttpTransport implements HttpTransport {
  final Map<String, HttpClient> _clients = <String, HttpClient>{};

  @override
  Future<HttpResponse> send(HttpRequest request) async {
    final client = HttpClient();
    _clients[request.requestId] = client;
    try {
      client.connectionTimeout = request.timeout;
      final out = await client
          .openUrl(request.method.toUpperCase(), request.uri)
          .timeout(request.timeout);
      out.followRedirects = request.followRedirects;
      request.headers.forEach((key, value) => out.headers.add(key, value));
      if (request.bodyBytes != null) {
        out.add(request.bodyBytes!);
      } else if (request.body != null) {
        out.write(request.body);
      }
      final response = await out.close().timeout(request.timeout);
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }
      final headerMap = <String, String>{};
      response.headers.forEach((name, values) {
        headerMap[name] = values.join(',');
      });
      return HttpResponse(
        status: response.statusCode,
        statusText: response.reasonPhrase,
        body: utf8.decode(bytes, allowMalformed: true),
        bodyBytes: bytes,
        headers: headerMap,
      );
    } finally {
      _clients.remove(request.requestId);
      client.close();
    }
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    final client = HttpClient();
    _clients[request.requestId] = client;
    try {
      client.connectionTimeout = request.timeout;
      final out = await client
          .openUrl(request.method.toUpperCase(), request.uri)
          .timeout(request.timeout);
      out.followRedirects = request.followRedirects;
      request.headers.forEach((key, value) => out.headers.add(key, value));
      if (request.bodyBytes != null) {
        out.add(request.bodyBytes!);
      } else if (request.body != null) {
        out.write(request.body);
      }
      final response = await out.close().timeout(request.timeout);
      // Emit decoded text as it arrives (SSE / chunked transfer). Cancellation
      // closes the client with force, which ends this stream promptly.
      await for (final chunk in utf8.decoder.bind(response)) {
        yield chunk;
      }
    } finally {
      _clients.remove(request.requestId);
      client.close();
    }
  }

  @override
  void cancel(String requestId) {
    final client = _clients.remove(requestId);
    client?.close(force: true);
  }

  @override
  void cancelAll() {
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
  }
}

/// The controlled network gateway for plugin traffic.
///
/// Security posture:
///  * Off by default. The host flips [enabled] from the `builtin.network`
///    plugin's switch; turning it off cancels every in-flight request so a
///    disable is immediate and total ("彻底断网").
///  * HTTPS only, with an optional, user-editable host allow-list supplied by
///    the Network Module's settings. Plain HTTP and non-allowed hosts are
///    rejected before any byte leaves the device. An empty list means every
///    HTTPS host is allowed.
///  * Per-request timeout and a response body cap bound resource use by an
///    untrusted plugin.
///
/// All plugin network traffic must flow through this single gateway — there is
/// no other egress from the JS sandbox. (Plugin *installation* from npm is a
/// host action initiated by the user, not plugin traffic, and is out of scope.)
class HttpGateway {
  HttpGateway({
    HttpTransport? transport,
    bool enabled = false,
    List<String>? allowedHosts,
    Duration? timeout,
    int maxResponseBytes = 1024 * 1024,
  })  : _transport = transport ?? IoHttpTransport(),
        _enabled = enabled,
        _allowedHosts = allowedHosts == null
            ? const <String>[]
            : List.unmodifiable(allowedHosts.map((h) => h.toLowerCase())),
        _timeout = timeout ?? const Duration(seconds: 15),
        _maxResponseBytes = maxResponseBytes;

  final HttpTransport _transport;
  List<String> _allowedHosts;
  final Duration _timeout;
  final int _maxResponseBytes;

  /// Hosts permitted by the allow-list. Empty means "no host restriction"
  /// (HTTPS is still required). Updated at runtime from the settings page;
  /// normalized to lowercase and deduplicated on write.
  List<String> get allowedHosts => List<String>.unmodifiable(_allowedHosts);

  set allowedHosts(List<String> hosts) {
    final normalized = <String>{};
    for (final host in hosts) {
      final value = normalizeHttpHost(host);
      if (value != null) normalized.add(value);
    }
    _allowedHosts = List<String>.unmodifiable(normalized);
  }


  bool _enabled;
  bool get enabled => _enabled;

  /// Turn the gateway on/off. Disabling immediately aborts all in-flight
  /// requests and records a cancellation result for each.
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (!value) {
      for (final id in List<String>.from(_inFlight)) {
        _transport.cancel(id);
        _finish(HttpResult(requestId: id, ok: false, error: 'gateway disabled'));
      }
    }
  }

  final Set<String> _inFlight = <String>{};
  final Map<String, HttpResult> _latest = <String, HttpResult>{};
  final StreamController<HttpResult> _results =
      StreamController<HttpResult>.broadcast();

  /// Completed request results keyed by request id; mirrored into the plugin
  /// snapshot so handlers can read them synchronously on a later call.
  Map<String, HttpResult> get latest => Map.unmodifiable(_latest);

  Stream<HttpResult> get results => _results.stream;

  /// Pure URL policy check. Returns null when allowed, otherwise a reason.
  /// Exposed statically so it can be tested without any network.
  String? validateUrl(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return 'invalid url';
    if (uri.scheme != 'https') return 'https required';
    final hosts = _allowedHosts;
    if (hosts.isNotEmpty) {
      final host = uri.host.toLowerCase();
      if (!hosts.any((h) => host == h || host.endsWith('.$h'))) {
        return 'host not allowed';
      }
    }
    return null;
  }

  /// Starts a request. Returns immediately with a receipt; the outcome is
  /// delivered via [results] and stored in [latest]. The returned future only
  /// completes when the response does — callers (the intent applier) must not
  /// await it inside a plugin handler, they fire it and forget it.
  Future<HttpResult> request({
    required String requestId,
    required String url,
    String method = 'GET',
    Map<String, String> headers = const <String, String>{},
    String? body,
    List<int>? bodyBytes,
    Duration? timeout,
    int? maxResponseBytes,
    bool followRedirects = true,
    bool binary = false,
  }) async {
    if (!_enabled) {
      return _finish(HttpResult(requestId: requestId, ok: false, error: 'network gateway disabled'));
    }
    final reason = validateUrl(url);
    if (reason != null) {
      return _finish(HttpResult(requestId: requestId, ok: false, error: reason));
    }
    final uri = Uri.parse(url);
    if (_inFlight.contains(requestId)) {
      return _finish(HttpResult(requestId: requestId, ok: false, error: 'duplicate requestId'));
    }
    _inFlight.add(requestId);
    final limit = maxResponseBytes ?? _maxResponseBytes;
    try {
      final response = await _transport.send(HttpRequest(
        requestId: requestId,
        uri: uri,
        method: method,
        headers: headers,
        body: body,
        bodyBytes: bodyBytes,
        timeout: timeout ?? _timeout,
        followRedirects: followRedirects,
      ));
      final status = response.status;
      final ok = status >= 200 && status < 300;
      final raw = response.bodyBytes ?? utf8.encode(response.body);
      final truncated = raw.length > limit;
      final bytes = truncated ? raw.sublist(0, limit) : raw;
      return _finish(HttpResult(
        requestId: requestId,
        ok: ok,
        status: status,
        statusText: response.statusText,
        body: binary ? null : utf8.decode(bytes, allowMalformed: true),
        bodyBase64: binary ? base64Encode(bytes) : null,
        headers: response.headers,
        truncated: truncated,
        error: ok ? null : 'http status $status',
      ));
    } catch (e) {
      return _finish(HttpResult(requestId: requestId, ok: false, error: 'request failed: $e'));
    } finally {
      _inFlight.remove(requestId);
    }
  }

  /// Starts a chunked stream (SSE / chunked transfer) and yields decoded text
  /// chunks as they arrive. Like [request], it is fully gated: disabled module,
  /// non-HTTPS/disallowed hosts and duplicate ids are rejected before any byte
  /// leaves the device. It registers in [_inFlight] so [cancel]/[cancelAll]
  /// (and disabling the module) abort it immediately. A terminal `HttpResult`
  /// is emitted on [results] and stored in [latest] when the stream finishes
  /// or is aborted.
  Stream<String> stream({
    required String requestId,
    required String url,
    String method = 'GET',
    Map<String, String> headers = const <String, String>{},
    String? body,
  }) async* {
    if (!_enabled) {
      _finish(HttpResult(requestId: requestId, ok: false, error: 'network gateway disabled'));
      return;
    }
    final reason = validateUrl(url);
    if (reason != null) {
      _finish(HttpResult(requestId: requestId, ok: false, error: reason));
      return;
    }
    if (_inFlight.contains(requestId)) {
      _finish(HttpResult(requestId: requestId, ok: false, error: 'duplicate requestId'));
      return;
    }
    _inFlight.add(requestId);
    var total = 0;
    var status = 200;
    try {
      final req = HttpRequest(
        requestId: requestId,
        uri: Uri.parse(url),
        method: method,
        headers: headers,
        body: body,
        timeout: _timeout,
      );
      // The transport yields only text chunks; status is captured via the
      // optional onStatus callback when available.
      await for (final chunk in _transport.stream(req)) {
        total += chunk.length;
        if (total > _maxResponseBytes) {
          _finish(HttpResult(requestId: requestId, ok: false, error: 'response too large'));
          return;
        }
        yield chunk;
      }
      _finish(HttpResult(requestId: requestId, ok: true, status: status, body: 'stream complete'));
    } catch (e) {
      _finish(HttpResult(requestId: requestId, ok: false, error: 'stream failed: $e'));
    } finally {
      _inFlight.remove(requestId);
    }
  }

  /// Aborts one in-flight request by id.
  void cancel(String requestId) {
    if (!_inFlight.contains(requestId)) return;
    _transport.cancel(requestId);
    _inFlight.remove(requestId);
    _finish(HttpResult(requestId: requestId, ok: false, error: 'cancelled'));
  }

  HttpResult _finish(HttpResult result) {
    _latest[result.requestId] = result;
    if (!_results.isClosed) _results.add(result);
    return result;
  }

  /// Consumes a stored result so a later handler cannot replay it.
  bool consume(String requestId) => _latest.remove(requestId) != null;

  void dispose() {
    cancelAll();
    _results.close();
  }

  void cancelAll() {
    for (final id in List<String>.from(_inFlight)) {
      cancel(id);
    }
  }
}
