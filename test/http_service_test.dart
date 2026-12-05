import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/http_service.dart';

/// Fake transport: no real network. Records requests and lets tests resolve or
/// hold them, so cancellation and async delivery can be exercised deterministically.
class FakeTransport implements HttpTransport {
  final List<HttpRequest> sent = <HttpRequest>[];
  final Map<String, Completer<HttpResponse>> _pending =
      <String, Completer<HttpResponse>>{};
  final List<String> cancelled = <String>[];

  @override
  Future<HttpResponse> send(HttpRequest request) {
    sent.add(request);
    final completer = Completer<HttpResponse>();
    _pending[request.requestId] = completer;
    return completer.future;
  }

  void resolve(String requestId, {int status = 200, String body = 'ok'}) {
    _pending.remove(requestId)?.complete(HttpResponse(status: status, body: body));
  }

  @override
  void cancel(String requestId) {
    cancelled.add(requestId);
    final completer = _pending.remove(requestId);
    completer?.completeError(TimeoutException('cancelled'));
  }

  @override
  void cancelAll() {
    for (final id in List<String>.from(_pending.keys)) {
      cancel(id);
    }
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    final response = await send(request);
    yield response.body;
  }
}

void main() {
  group('normalizeHttpHost', () {
    test('accepts bare host, wildcard and pasted URL, always lowercased', () {
      expect(normalizeHttpHost('API.Example.COM'), 'api.example.com');
      expect(normalizeHttpHost('  *.Example.com  '), 'example.com');
      expect(normalizeHttpHost('https://Api.Example.com/v1?x=1'), 'api.example.com');
      expect(normalizeHttpHost('example.com/path'), 'example.com');
    });

    test('rejects malformed hosts', () {
      expect(normalizeHttpHost(''), isNull);
      expect(normalizeHttpHost('not a host'), isNull);
      expect(normalizeHttpHost('-bad.example.com'), isNull);
      expect(normalizeHttpHost('http://'), isNull);
    });
  });

  test('allow-list can be updated at runtime and is normalized', () {
    final gateway = HttpGateway(transport: FakeTransport());
    expect(gateway.allowedHosts, isEmpty);
    gateway.allowedHosts = const <String>[' api.example.com ', '*.API.EXAMPLE.com', 'not a host'];
    expect(gateway.allowedHosts, <String>['api.example.com']);
    expect(gateway.validateUrl('https://api.example.com/x'), isNull);
    expect(gateway.validateUrl('https://sub.api.example.com/x'), isNull);
    expect(gateway.validateUrl('https://evil.com/x'), 'host not allowed');
    // Clearing the list removes the restriction (HTTPS still required).
    gateway.allowedHosts = const <String>[];
    expect(gateway.validateUrl('https://evil.com/x'), isNull);
    expect(gateway.validateUrl('http://evil.com/x'), 'https required');
  });

  test('gateway is off by default and rejects every request', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport);
    expect(gateway.enabled, isFalse);

    final result = await gateway.request(requestId: 'r1', url: 'https://a.com/x');
    expect(result.ok, isFalse);
    expect(result.error, 'network gateway disabled');
    expect(transport.sent, isEmpty, reason: 'no bytes should leave while disabled');
  });

  test('validateUrl enforces https and optional allow-list', () {
    final open = HttpGateway(transport: FakeTransport(), allowedHosts: const <String>[]);
    expect(open.validateUrl('https://a.com/x'), isNull);
    expect(open.validateUrl('http://a.com/x'), 'https required');
    expect(open.validateUrl('not a url'), 'invalid url');

    final gated = HttpGateway(
      transport: FakeTransport(),
      allowedHosts: const <String>['api.example.com'],
    );
    expect(gated.validateUrl('https://api.example.com/v1'), isNull);
    expect(gated.validateUrl('https://sub.api.example.com/v1'), isNull);
    expect(gated.validateUrl('https://evil.com/v1'), 'host not allowed');
  });

  test('enabled gateway sends and stores result for later read', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport, enabled: true);
    final results = <HttpResult>[];
    gateway.results.listen(results.add);

    final receipt = gateway.request(requestId: 'r2', url: 'https://api.example.com/me');
    expect(transport.sent, hasLength(1));
    expect(transport.sent.single.method, 'GET');
    // Not finished until the transport resolves.
    expect(gateway.latest.containsKey('r2'), isFalse);

    transport.resolve('r2', body: '{"name":"Ada"}');
    final result = await receipt;
    expect(result.ok, isTrue);
    expect(result.status, 200);
    expect(result.body, '{"name":"Ada"}');
    expect(gateway.latest['r2']!.body, '{"name":"Ada"}');
    await Future<void>.delayed(Duration.zero);
    expect(results, hasLength(1));
  });

  test('non-2xx status is a failed result but still recorded', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport, enabled: true);
    final receipt = gateway.request(requestId: 'r3', url: 'https://a.com/404');
    transport.resolve('r3', status: 404, body: 'nope');
    final result = await receipt;
    expect(result.ok, isFalse);
    expect(result.status, 404);
    expect(gateway.latest['r3']!.status, 404);
  });

  test('disabling cancels in-flight requests and records cancelled', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport, enabled: true);
    final receipt = gateway.request(requestId: 'r4', url: 'https://a.com/slow');

    expect(transport.sent, hasLength(1));
    gateway.enabled = false;

    expect(transport.cancelled, contains('r4'));
    final result = await receipt;
    expect(result.ok, isFalse);
    expect(result.error, 'request failed: TimeoutException: cancelled');
    expect(gateway.latest['r4']!.ok, isFalse);
  });

  test('consume removes a stored result so it cannot be replayed', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport, enabled: true);
    final receipt = gateway.request(requestId: 'r5', url: 'https://a.com/x');
    transport.resolve('r5');
    await receipt;
    expect(gateway.consume('r5'), isTrue);
    expect(gateway.consume('r5'), isFalse);
    expect(gateway.latest.containsKey('r5'), isFalse);
  });

  test('blocked url produces an error result without sending bytes', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport, enabled: true);
    final result = await gateway.request(requestId: 'r6', url: 'http://a.com/x');
    expect(result.ok, isFalse);
    expect(result.error, 'https required');
    expect(transport.sent, isEmpty);
  });

  group('chunked stream', () {
    final chunks = <String>['a', 'b', 'c'];

    test('gateway.stream yields chunks through the transport', () async {
      final gateway = HttpGateway(transport: StreamingFakeTransport(chunks), enabled: true);
      final got = <String>[];
      await for (final chunk in gateway.stream(requestId: 's1', url: 'https://a.com/events')) {
        got.add(chunk);
      }
      expect(got, chunks);
      expect(gateway.latest['s1']!.ok, isTrue);
    });

    test('stream is rejected while the module is off', () async {
      final gateway = HttpGateway(transport: StreamingFakeTransport(chunks));
      final got = <String>[];
      await for (final chunk in gateway.stream(requestId: 's2', url: 'https://a.com/events')) {
        got.add(chunk);
      }
      expect(got, isEmpty);
      expect(gateway.latest['s2']!.error, 'network gateway disabled');
    });

    test('stream enforces https and allow-list like request', () async {
      final gateway = HttpGateway(
        transport: StreamingFakeTransport(chunks),
        enabled: true,
        allowedHosts: const <String>['api.example.com'],
      );
      final got = <String>[];
      await for (final c in gateway.stream(requestId: 's3', url: 'http://a.com/x')) {
        got.add(c);
      }
      expect(got, isEmpty);
      expect(gateway.latest['s3']!.error, 'https required');
      await for (final c in gateway.stream(requestId: 's4', url: 'https://evil.com/x')) {
        got.add(c);
      }
      expect(gateway.latest['s4']!.error, 'host not allowed');
    });

    test('disabling the module cancels an in-flight stream', () async {
      final transport = StreamingFakeTransport(chunks, hold: true);
      final gateway = HttpGateway(transport: transport, enabled: true);
      final sub = gateway.stream(requestId: 's5', url: 'https://a.com/events').listen((_) {});
      await Future<void>.delayed(Duration.zero);
      expect(transport.started, contains('s5'));
      gateway.enabled = false;
      expect(transport.cancelled, contains('s5'));
      await sub.cancel();
    });
  });
}

/// Emits pre-set text chunks one per event-loop turn; with [hold] it waits for
/// an explicit [release] so cancellation mid-stream can be tested.
class StreamingFakeTransport implements HttpTransport {
  StreamingFakeTransport(this._chunks, {this.hold = false});

  final List<String> _chunks;
  final bool hold;
  final List<String> started = <String>[];
  final List<String> cancelled = <String>[];
  final Set<String> _stopped = <String>{};

  void release() => _gate?.complete();
  Completer<void>? _gate;

  @override
  Future<HttpResponse> send(HttpRequest request) async =>
      HttpResponse(status: 200, body: _chunks.join());

  @override
  Stream<String> stream(HttpRequest request) async* {
    started.add(request.requestId);
    if (hold) {
      _gate = Completer<void>();
      await _gate!.future;
    }
    for (final chunk in _chunks) {
      if (_stopped.contains(request.requestId)) return;
      await Future<void>.delayed(Duration.zero);
      yield chunk;
    }
  }

  @override
  void cancel(String requestId) {
    cancelled.add(requestId);
    _stopped.add(requestId);
    _gate?.complete();
  }

  @override
  void cancelAll() {
    for (final id in List<String>.from(started)) {
      cancel(id);
    }
  }
}
