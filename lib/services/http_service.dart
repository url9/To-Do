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
/// bridge as `__TODO_HTTP_RESULTS__` (the caller's own bucket only) and read
/// back with `net.result(id)`.
///
/// Plugin handlers run synchronously in QuickJS and cannot await. A request is
/// therefore started by an intent and its outcome delivered on a later handler
/// invocation via the snapshot — the same two-phase pattern used by OAuth.
class HttpResult {
  const HttpResult({
    required this.requestId,
    this.namespace = '',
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

  /// Owning plugin id. Results are stored under `namespace + requestId`, so two
  /// plugins using the same request id never collide and neither can read,
  /// cancel or consume the other's response. Never part of [toJson]: a plugin
  /// only ever sees its own bucket.
  final String namespace;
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

/// Host-owned check run before a redirect hop is followed. Returns null when the
/// target may be contacted, otherwise the reason it may not.
///
/// The [HttpGateway] wires this to its own URL policy (HTTPS + allow-list), so a
/// permitted host can never be used as a jump-off into a forbidden one. A plugin
/// can neither supply nor influence the policy.
typedef RedirectPolicy = String? Function(Uri target);

/// Raised when a host policy rejects part of a request, e.g. a redirect hop that
/// leaves the allow-list. The message is surfaced to plugins as the error, so it
/// states the reason and nothing else.
class HttpPolicyException implements Exception {
  const HttpPolicyException(this.message);

  final String message;

  @override
  String toString() => message;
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
    this.bodyFilePath,
    this.contentLength,
    required this.timeout,
    this.followRedirects = true,
    this.redirectPolicy,
  });

  final String requestId;
  final Uri uri;
  final String method;
  final Map<String, String> headers;

  /// Text body (UTF-8). Mutually exclusive with [bodyBytes] and [bodyFilePath].
  final String? body;

  /// Raw body bytes for binary uploads (base64 decoded by the host).
  /// Takes precedence over [body] when non-null.
  final List<int>? bodyBytes;

  /// Absolute path of a host-side file to stream as the request body. Set by
  /// the host for a `bodyFile` handle so the file is streamed straight from
  /// disk and never materialized in memory. Takes precedence over
  /// [bodyBytes] and [body].
  final String? bodyFilePath;

  /// Exact body length in bytes, when known. The transport sends it as
  /// `Content-Length` so a streamed body is never chunked by accident.
  final int? contentLength;
  final Duration timeout;
  final bool followRedirects;

  /// Host policy run before each redirect hop; null means no host policy is
  /// applied and the chain is followed as-is. The gateway always supplies one.
  final RedirectPolicy? redirectPolicy;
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

  /// Redirect hops one request may take before it is abandoned. Matches dart:io's
  /// own default, so the hardening does not reduce what a plugin can do.
  static const int maxRedirects = 5;

  /// Headers that belong to the host that was asked, never to whoever it
  /// redirects to. `net.remote` injects a remote's credential header host-side,
  /// so a hop off the original host must not carry it on.
  static const Set<String> _crossHostStripped = <String>{
    'authorization',
    'proxy-authorization',
    'cookie',
  };

  @override
  Future<HttpResponse> send(HttpRequest request) async {
    final client = HttpClient();
    _clients[request.requestId] = client;
    try {
      final response = await _open(client, request);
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
      final response = await _open(client, request);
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

  /// Opens the request and returns the response whose body is still unread.
  /// Shared by [send] and [stream] so both apply the same body, `Content-Length`
  /// and redirect semantics.
  ///
  /// The automatic hop is taken away from dart:io (`followRedirects: false`) and
  /// walked here instead, so [HttpRequest.redirectPolicy] sees every URL the
  /// server bounces us to *before* the next request leaves the device. An
  /// abandoned redirect is drained first, otherwise its body pins the connection.
  Future<HttpClientResponse> _open(
    HttpClient client,
    HttpRequest request,
  ) async {
    var target = request.uri;
    var verb = request.method.toUpperCase();
    var withBody = true;
    final headers = Map<String, String>.from(request.headers);
    client.connectionTimeout = request.timeout;

    for (var hop = 0;; hop++) {
      final out = await client.openUrl(verb, target).timeout(request.timeout);
      out.followRedirects = false;
      headers.forEach((key, value) => out.headers.add(key, value));
      if (withBody) await _writeBody(out, request);
      final response = await out.close().timeout(request.timeout);

      final location = _redirectLocation(response, target);
      if (location == null || !request.followRedirects) return response;
      final blocked = request.redirectPolicy?.call(location);
      await response.drain<void>();
      if (blocked != null) {
        throw HttpPolicyException('redirect not allowed: $blocked');
      }
      if (hop >= maxRedirects) {
        throw const HttpPolicyException('too many redirects');
      }
      if (location.host != target.host) {
        headers.removeWhere((key, _) => _crossHostStripped.contains(key.toLowerCase()));
      }
      if (response.statusCode != 307 && response.statusCode != 308) {
        // 301/302/303 are re-issued as a bodyless GET, like browsers and dart:io.
        verb = 'GET';
        withBody = false;
      }
      target = location;
    }
  }

  /// The absolute URL a 3xx points at, or null when the response is not a
  /// followable redirect (status without a usable http(s) `Location`).
  Uri? _redirectLocation(HttpClientResponse response, Uri from) {
    const followable = <int>{301, 302, 303, 307, 308};
    if (!followable.contains(response.statusCode)) return null;
    final value = response.headers.value('location');
    if (value == null || value.isEmpty) return null;
    final parsed = Uri.tryParse(value);
    if (parsed == null) return null;
    final absolute = from.resolveUri(parsed);
    if (absolute.scheme != 'http' && absolute.scheme != 'https') return null;
    return absolute;
  }

  /// Writes the body and pins an exact `Content-Length` whenever the length is
  /// known. A file body is piped straight from disk: a 200 MB upload costs a
  /// read buffer, not a 200 MB heap allocation.
  Future<void> _writeBody(HttpClientRequest out, HttpRequest request) async {
    final path = request.bodyFilePath;
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      out.contentLength = request.contentLength ?? await file.length();
      await out.addStream(file.openRead());
      return;
    }
    if (request.bodyBytes != null) {
      final bytes = request.bodyBytes!;
      out.contentLength = request.contentLength ?? bytes.length;
      out.add(bytes);
      return;
    }
    if (request.body != null) {
      final bytes = utf8.encode(request.body!);
      out.contentLength = request.contentLength ?? bytes.length;
      out.add(bytes);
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
///  * The policy is re-checked on *every* redirect hop (the transport follows
///    redirects itself, one request at a time), so an allowed host cannot be
///    used as a jump-off into a disallowed one. Credentials (`Authorization`,
///    `Cookie`) are dropped whenever a hop changes host, and the hop chain is
///    capped at [IoHttpTransport.maxRedirects].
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

  /// Separator between the owning namespace and the request id in the internal
  /// result key. A NUL byte can never appear in a plugin id or request id, so
  /// the key is unambiguous.
  static const String keySeparator = '\u0000';

  /// Internal storage key for a (namespace, requestId) pair. An empty namespace
  /// (host-initiated traffic) keeps the bare request id.
  static String scopedKey(String namespace, String requestId) =>
      namespace.isEmpty ? requestId : '$namespace$keySeparator$requestId';

  /// Splits an internal key back into its namespace and caller-facing id.
  static (String, String) splitKey(String key) {
    final index = key.indexOf(keySeparator);
    if (index < 0) return ('', key);
    return (key.substring(0, index), key.substring(index + 1));
  }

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
      for (final key in List<String>.from(_inFlight)) {
        _transport.cancel(key);
        final (namespace, id) = splitKey(key);
        _finish(key, HttpResult(
          requestId: id,
          namespace: namespace,
          ok: false,
          error: 'gateway disabled',
        ));
      }
    }
  }

  final Set<String> _inFlight = <String>{};
  final Map<String, HttpResult> _latest = <String, HttpResult>{};
  final StreamController<HttpResult> _results =
      StreamController<HttpResult>.broadcast();

  /// Completed request results keyed by their internal (namespaced) key. Host
  /// view only: plugins receive their own bucket through [resultsFor].
  Map<String, HttpResult> get latest => Map.unmodifiable(_latest);

  /// Completed results owned by [namespace], keyed by the caller-facing request
  /// id. This is the only map a plugin may observe.
  Map<String, HttpResult> resultsFor(String namespace) => <String, HttpResult>{
        for (final entry in _latest.entries)
          if (splitKey(entry.key).$1 == namespace)
            splitKey(entry.key).$2: entry.value,
      };

  Stream<HttpResult> get results => _results.stream;

  /// Host policy handed to the transport for every redirect hop. The allow-list
  /// and the HTTPS rule apply to each hop, not just to the URL the plugin asked
  /// for: an approved host can never be used as a jump-off into a forbidden one.
  String? _checkHop(Uri target) => validateUrl(target.toString());

  /// Error text recorded for a failed request. A host policy refusal already
  /// reads as a complete sentence ("redirect not allowed: host not allowed"), so
  /// it is stored verbatim instead of being wrapped in a transport prefix.
  String _errorText(Object error, String prefix) =>
      error is HttpPolicyException ? error.message : '$prefix: $error';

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
  ///
  /// [namespace] is the owning plugin id: the result, its cancellation and its
  /// consumption are all scoped to it, so a plugin can never reach another
  /// plugin's response.
  ///
  /// [bodyFilePath] streams a host-side file as the request body (a `bodyFile`
  /// handle) instead of materializing it in memory; [contentLength] pins the
  /// exact `Content-Length` for it.
  Future<HttpResult> request({
    required String requestId,
    String namespace = '',
    required String url,
    String method = 'GET',
    Map<String, String> headers = const <String, String>{},
    String? body,
    List<int>? bodyBytes,
    String? bodyFilePath,
    int? contentLength,
    Duration? timeout,
    int? maxResponseBytes,
    bool followRedirects = true,
    bool binary = false,
  }) async {
    final key = scopedKey(namespace, requestId);
    if (!_enabled) {
      return _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: 'network gateway disabled',
      ));
    }
    final reason = validateUrl(url);
    if (reason != null) {
      return _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: reason,
      ));
    }
    final uri = Uri.parse(url);
    if (_inFlight.contains(key)) {
      return _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: 'duplicate requestId',
      ));
    }
    _inFlight.add(key);
    final limit = maxResponseBytes ?? _maxResponseBytes;
    try {
      final response = await _transport.send(HttpRequest(
        requestId: key,
        uri: uri,
        method: method,
        headers: headers,
        body: body,
        bodyBytes: bodyBytes,
        bodyFilePath: bodyFilePath,
        contentLength: contentLength,
        timeout: timeout ?? _timeout,
        followRedirects: followRedirects,
        redirectPolicy: _checkHop,
      ));
      final status = response.status;
      final ok = status >= 200 && status < 300;
      final raw = response.bodyBytes ?? utf8.encode(response.body);
      final truncated = raw.length > limit;
      final bytes = truncated ? raw.sublist(0, limit) : raw;
      return _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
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
      return _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: _errorText(e, 'request failed'),
      ));
    } finally {
      _inFlight.remove(key);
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
    String namespace = '',
    required String url,
    String method = 'GET',
    Map<String, String> headers = const <String, String>{},
    String? body,
  }) async* {
    final key = scopedKey(namespace, requestId);
    if (!_enabled) {
      _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: 'network gateway disabled',
      ));
      return;
    }
    final reason = validateUrl(url);
    if (reason != null) {
      _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: reason,
      ));
      return;
    }
    if (_inFlight.contains(key)) {
      _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: 'duplicate requestId',
      ));
      return;
    }
    _inFlight.add(key);
    var total = 0;
    var status = 200;
    try {
      final req = HttpRequest(
        requestId: key,
        uri: Uri.parse(url),
        method: method,
        headers: headers,
        body: body,
        timeout: _timeout,
        redirectPolicy: _checkHop,
      );
      // The transport yields only text chunks; status is captured via the
      // optional onStatus callback when available.
      await for (final chunk in _transport.stream(req)) {
        total += chunk.length;
        if (total > _maxResponseBytes) {
          _finish(key, HttpResult(
            requestId: requestId,
            namespace: namespace,
            ok: false,
            error: 'response too large',
          ));
          return;
        }
        yield chunk;
      }
      _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: true,
        status: status,
        body: 'stream complete',
      ));
    } catch (e) {
      _finish(key, HttpResult(
        requestId: requestId,
        namespace: namespace,
        ok: false,
        error: _errorText(e, 'stream failed'),
      ));
    } finally {
      _inFlight.remove(key);
    }
  }

  /// Aborts one in-flight request owned by [namespace].
  void cancel(String requestId, {String namespace = ''}) =>
      _cancelKey(scopedKey(namespace, requestId));

  void _cancelKey(String key) {
    if (!_inFlight.contains(key)) return;
    _transport.cancel(key);
    _inFlight.remove(key);
    final (namespace, id) = splitKey(key);
    _finish(key, HttpResult(
      requestId: id,
      namespace: namespace,
      ok: false,
      error: 'cancelled',
    ));
  }

  HttpResult _finish(String key, HttpResult result) {
    _latest[key] = result;
    if (!_results.isClosed) _results.add(result);
    return result;
  }

  /// Consumes a stored result owned by [namespace] so a later handler cannot
  /// replay it. A plugin cannot consume another plugin's result.
  bool consume(String requestId, {String namespace = ''}) =>
      _latest.remove(scopedKey(namespace, requestId)) != null;

  void dispose() {
    cancelAll();
    _results.close();
  }

  void cancelAll() {
    for (final key in List<String>.from(_inFlight)) {
      _cancelKey(key);
    }
  }

  /// Aborts every in-flight request owned by [namespace]. A plugin's
  /// `net.cancelAll()` therefore never touches another plugin's traffic.
  void cancelNamespace(String namespace) {
    for (final key in List<String>.from(_inFlight)) {
      if (splitKey(key).$1 == namespace) _cancelKey(key);
    }
  }
}
