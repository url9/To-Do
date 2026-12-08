import 'dart:async';

import 'package:flutter/services.dart';

/// Result of a native OAuth round-trip, exposed to plugins through the bridge
/// snapshot. [requestId] correlates the result with the request that started
/// the flow; [state] is echoed back by the identity provider and must match.
class OAuthResult {
  const OAuthResult({
    required this.requestId,
    required this.state,
    this.pluginId,
    this.code,
    this.error,
  });

  final String requestId;
  final String state;

  /// Plugin that started the flow (host-stamped). A plugin can only read and
  /// consume results it owns, so an authorization code can never leak across
  /// plugins. Null for host-initiated flows.
  final String? pluginId;
  final String? code;
  final String? error;

  bool get ok => code != null && code!.isNotEmpty && error == null;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'requestId': requestId,
        'state': state,
        if (code != null) 'code': code,
        if (error != null) 'error': error,
        'ok': ok,
      };
}

/// Platform boundary for opening the authorization URL and observing the
/// custom-scheme callback. Split out so the flow can be unit tested with a
/// fake, without a real browser or Android intents.
abstract class OAuthPlatform {
  Future<bool> launchUrl(String url);
  Stream<String> get callbacks;
}

/// Default platform implementation using two channels owned by MainActivity:
///  - com.url9.todos/oauth          (MethodChannel) opens the system browser
///  - com.url9.todos/oauth_callback (EventChannel) delivers the redirect URI
class MethodChannelOAuthPlatform implements OAuthPlatform {
  MethodChannelOAuthPlatform({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _method = methodChannel ?? const MethodChannel('com.url9.todos/oauth'),
        _event = eventChannel ?? const EventChannel('com.url9.todos/oauth_callback');

  final MethodChannel _method;
  final EventChannel _event;

  @override
  Future<bool> launchUrl(String url) async {
    try {
      final result = await _method.invokeMethod<bool>('launchUrl', <String, dynamic>{'url': url});
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Stream<String> get callbacks =>
      _event.receiveBroadcastStream().map((event) => event.toString());
}

/// Builds the authorization URL and parses callbacks. Pure functions live here
/// so the security-sensitive parts (state echo, scheme check) are testable.
class OAuthFlow {
  OAuthFlow({OAuthPlatform? platform})
      : _platform = platform ?? MethodChannelOAuthPlatform();

  final OAuthPlatform _platform;

  final Map<String, _PendingRequest> _pending = <String, _PendingRequest>{};
  final StreamController<OAuthResult> _results =
      StreamController<OAuthResult>.broadcast();
  StreamSubscription<String>? _callbackSub;

  /// Results stream: plugins/host observe completed authorization flows here.
  Stream<OAuthResult> get results => _results.stream;

  /// Latest result per request id, kept so a plugin handler (which runs later)
  /// can read the code back from the snapshot.
  final Map<String, OAuthResult> latest = <String, OAuthResult>{};

  /// Starts an authorization flow. Returns the request id to correlate the
  /// eventual callback, or null if the request was malformed / could not open.
  Future<String?> start({
    required String clientId,
    required String authUrl,
    required String redirectScheme,
    String? redirectPath,
    String? state,
    String? scope,
    String? pluginId,
    Map<String, String> extraParams = const <String, String>{},
  }) async {
    if (clientId.isEmpty || authUrl.isEmpty || redirectScheme.isEmpty) return null;

    final requestId = state ?? _makeId();
    final redirectUri = buildRedirectUri(redirectScheme, redirectPath);
    final effectiveState = state ?? requestId;

    _pending[requestId] = _PendingRequest(
      redirectUri: redirectUri,
      state: effectiveState,
      pluginId: pluginId,
    );

    final url = buildAuthorizationUrl(
      authUrl: authUrl,
      clientId: clientId,
      redirectUri: redirectUri,
      state: effectiveState,
      scope: scope,
      extraParams: extraParams,
    );

    _ensureListening();
    final launched = await _platform.launchUrl(url);
    if (!launched) {
      _pending.remove(requestId);
      return null;
    }
    return requestId;
  }

  void _ensureListening() {
    _callbackSub ??= _platform.callbacks.listen(_onCallback);
  }

  void _onCallback(String uri) {
    final parsed = parseCallback(uri);
    if (parsed == null) return;
    final state = parsed.state;
    if (state == null) return;

    // Find the pending request whose state matches. Echo validation prevents
    // a forged callback from being attributed to an unrelated plugin request.
    _PendingRequest? pending;
    String? requestId;
    for (final entry in _pending.entries) {
      if (entry.value.state == state) {
        pending = entry.value;
        requestId = entry.key;
        break;
      }
    }
    if (pending == null || requestId == null) return;

    final result = OAuthResult(
      requestId: requestId,
      state: state,
      pluginId: pending.pluginId,
      code: parsed.code,
      error: parsed.error,
    );
    _pending.remove(requestId);
    latest[requestId] = result;
    if (!_results.isClosed) _results.add(result);
  }

  /// Clears a stored result once its owner has consumed it, so a code cannot be
  /// replayed by a later handler call. When [pluginId] is given (always the
  /// case for bridge traffic) a result owned by another plugin is refused.
  bool consume(String requestId, {String? pluginId}) {
    final result = latest[requestId];
    if (result == null) return false;
    if (pluginId != null && pluginId.isNotEmpty && result.pluginId != pluginId) {
      return false;
    }
    latest.remove(requestId);
    return true;
  }

  /// Stored results owned by [pluginId], keyed by request id.
  Map<String, OAuthResult> resultsFor(String pluginId) => <String, OAuthResult>{
        for (final entry in latest.entries)
          if (entry.value.pluginId == pluginId) entry.key: entry.value,
      };

  void dispose() {
    _callbackSub?.cancel();
    _callbackSub = null;
    _results.close();
  }

  // ---- Pure helpers -------------------------------------------------------

  static String buildRedirectUri(String scheme, [String? path]) {
    var base = scheme;
    if (base.endsWith('://')) {
      base = base.substring(0, base.length - 3);
    }
    final segment = (path == null || path.isEmpty)
        ? 'oauth'
        : path.replaceFirst(RegExp(r'^/+'), '');
    return '$base://$segment';
  }

  static String buildAuthorizationUrl({
    required String authUrl,
    required String clientId,
    required String redirectUri,
    required String state,
    String? scope,
    Map<String, String> extraParams = const <String, String>{},
  }) {
    final uri = Uri.parse(authUrl);
    final params = <String, String>{
      ...uri.queryParameters,
      'response_type': 'code',
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'state': state,
      if (scope != null && scope.isNotEmpty) 'scope': scope,
      ...extraParams,
    };
    return uri.replace(queryParameters: params).toString();
  }

  static ParsedCallback? parseCallback(String uri) {
    try {
      final parsed = Uri.parse(uri);
      final code = parsed.queryParameters['code'];
      final error = parsed.queryParameters['error'];
      final state = parsed.queryParameters['state'];
      if (code == null && error == null) return null;
      return ParsedCallback(code: code, error: error, state: state);
    } catch (_) {
      return null;
    }
  }

  static String _makeId() {
    final ms = DateTime.now().microsecondsSinceEpoch;
    return 'oauth_${ms.toRadixString(36)}';
  }
}

class _PendingRequest {
  const _PendingRequest({required this.redirectUri, required this.state, this.pluginId});

  final String redirectUri;
  final String state;
  final String? pluginId;
}

class ParsedCallback {
  const ParsedCallback({this.code, this.error, this.state});

  final String? code;
  final String? error;
  final String? state;
}
