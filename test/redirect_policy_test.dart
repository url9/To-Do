import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/http_service.dart';

/// One request as the local server actually received it.
class _Seen {
  _Seen(this.method, this.path, this.body, this.authorization, this.cookie);

  final String method;
  final String path;
  final String body;
  final String? authorization;
  final String? cookie;
}

/// Loopback server that answers canned redirects and records every hop, so the
/// transport's redirect walk can be observed from the other side.
class _HopServer {
  final List<_Seen> seen = <_Seen>[];
  final Map<String, (int, String)> redirects = <String, (int, String)>{};
  String leafBody = 'leaf';
  late io.HttpServer _server;

  Future<void> start() async {
    // Any-IPv4 so both 127.0.0.1 and 127.0.0.2 reach the same listener: the
    // cross-host rules can be exercised without involving DNS.
    _server = await io.HttpServer.bind(io.InternetAddress.anyIPv4, 0);
    _server.listen((io.HttpRequest request) async {
      final builder = <int>[];
      await for (final chunk in request) {
        builder.addAll(chunk);
      }
      seen.add(_Seen(
        request.method,
        request.uri.path,
        utf8.decode(builder, allowMalformed: true),
        request.headers.value('authorization'),
        request.headers.value('cookie'),
      ));
      final hop = redirects[request.uri.path];
      if (hop != null) {
        request.response.statusCode = hop.$1;
        request.response.headers.set('location', hop.$2);
        request.response.write('redirecting');
      } else {
        request.response.write(leafBody);
      }
      await request.response.close();
    });
  }

  /// URL on the loopback address, i.e. the host the client asked for.
  String url(String path) => 'http://127.0.0.1:${_server.port}$path';

  /// Same machine, different host address — enough to look cross-host to the
  /// credential stripper without needing a second server.
  String otherHostUrl(String path) => 'http://127.0.0.2:${_server.port}$path';

  Future<void> stop() => _server.close(force: true);
}

/// Policy for transport-level tests: only the marked path is off-limits.
String? _blockSecret(Uri target) =>
    target.path.startsWith('/secret') ? 'secret hop' : null;

HttpRequest _request(
  String id,
  String url, {
  String method = 'GET',
  String? body,
  Map<String, String> headers = const <String, String>{},
  bool followRedirects = true,
  RedirectPolicy? policy = _blockSecret,
}) =>
    HttpRequest(
      requestId: id,
      uri: Uri.parse(url),
      method: method,
      headers: headers,
      body: body,
      timeout: const Duration(seconds: 15),
      followRedirects: followRedirects,
      redirectPolicy: policy,
    );

/// Transport that refuses a request the way the real one does after a hop leaves
/// the allow-list, so the gateway's error text can be asserted.
class _RefusingTransport implements HttpTransport {
  _RefusingTransport(this.failure);

  final Object failure;
  final List<HttpRequest> sent = <HttpRequest>[];

  @override
  Future<HttpResponse> send(HttpRequest request) async {
    sent.add(request);
    throw failure;
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    sent.add(request);
    throw failure;
  }

  @override
  void cancel(String requestId) {}

  @override
  void cancelAll() {}
}

/// Transport that answers immediately, so the gateway's wiring can be inspected.
class _RecordingTransport implements HttpTransport {
  final List<HttpRequest> sent = <HttpRequest>[];

  @override
  Future<HttpResponse> send(HttpRequest request) async {
    sent.add(request);
    return const HttpResponse(status: 200, body: 'ok');
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    sent.add(request);
    yield 'chunk';
  }

  @override
  void cancel(String requestId) {}

  @override
  void cancelAll() {}
}

void main() {
  group('IoHttpTransport walks redirects itself', () {
    late _HopServer server;
    late IoHttpTransport transport;

    setUp(() async {
      server = _HopServer();
      await server.start();
      transport = IoHttpTransport();
    });

    tearDown(() async {
      await server.stop();
    });

    test('a hop the policy refuses is never contacted', () async {
      server.redirects['/a'] = (302, server.url('/b'));
      server.redirects['/b'] = (302, server.url('/secret/x'));

      await expectLater(
        transport.send(_request('r1', server.url('/a'))),
        throwsA(isA<HttpPolicyException>().having(
            (e) => e.message, 'message', 'redirect not allowed: secret hop')),
      );
      expect(server.seen.map((s) => s.path), <String>['/a', '/b']);
    });

    test('an allowed chain is followed to the final response', () async {
      server.redirects['/a'] = (301, server.url('/b'));
      server.redirects['/b'] = (302, server.url('/c'));

      final response = await transport.send(_request('r2', server.url('/a')));
      expect(response.status, 200);
      expect(response.body, 'leaf');
      expect(server.seen.map((s) => s.path), <String>['/a', '/b', '/c']);
    });

    test('301, 302 and 303 continue as a bodyless GET', () async {
      for (final status in <int>[301, 302, 303]) {
        server.seen.clear();
        server.redirects['/a'] = (status, server.url('/b'));
        await transport.send(_request(
          'post-$status',
          server.url('/a'),
          method: 'POST',
          body: 'payload',
        ));
        expect(server.seen.map((s) => (s.method, s.body)), <(String, String)>[
          ('POST', 'payload'),
          ('GET', ''),
        ], reason: '$status should drop method and body');
      }
    });

    test('307 and 308 keep the method and re-send the body', () async {
      for (final status in <int>[307, 308]) {
        server.seen.clear();
        server.redirects['/a'] = (status, server.url('/b'));
        await transport.send(_request(
          'keep-$status',
          server.url('/a'),
          method: 'POST',
          body: 'payload',
        ));
        expect(server.seen.map((s) => (s.method, s.body)), <(String, String)>[
          ('POST', 'payload'),
          ('POST', 'payload'),
        ], reason: '$status must preserve method and body');
      }
    });

    test('credentials are dropped when a hop changes host', () async {
      server.redirects['/a'] = (302, server.otherHostUrl('/b'));
      await transport.send(_request(
        'r3',
        server.url('/a'),
        headers: const <String, String>{
          'authorization': 'Bearer remote-key',
          'cookie': 'session=abc',
          'x-api-version': '1',
        },
      ));
      expect(server.seen[0].authorization, 'Bearer remote-key');
      expect(server.seen[1].authorization, isNull);
      expect(server.seen[1].cookie, isNull);
      // Nothing else is credential-shaped, so the rest still travels on.
      expect(server.seen[1].path, '/b');
    });

    test('a same-host hop keeps its headers', () async {
      server.redirects['/a'] = (302, server.url('/b'));
      await transport.send(_request(
        'r4',
        server.url('/a'),
        headers: const <String, String>{'authorization': 'Bearer same-host'},
      ));
      expect(server.seen[1].authorization, 'Bearer same-host');
    });

    test('the hop chain is capped', () async {
      server.redirects['/a'] = (302, server.url('/a'));
      await expectLater(
        transport.send(_request('r5', server.url('/a'))),
        throwsA(isA<HttpPolicyException>().having(
            (e) => e.message, 'message', 'too many redirects')),
      );
      expect(server.seen.length, IoHttpTransport.maxRedirects + 1);
    });

    test('followRedirects: false hands back the 3xx untouched', () async {
      server.redirects['/a'] = (302, server.url('/secret/x'));
      final response = await transport.send(_request(
        'r6',
        server.url('/a'),
        followRedirects: false,
      ));
      expect(response.status, 302);
      expect(response.body, 'redirecting');
      expect(server.seen.map((s) => s.path), <String>['/a']);
    });

    test('a 3xx with no usable Location ends the walk', () async {
      server.redirects['/a'] = (302, 'ftp://127.0.0.1:${server.seen.length}/b');
      final response = await transport.send(_request('r7', server.url('/a')));
      expect(response.status, 302);
      expect(server.seen.length, 1);
    });

    test('a missing policy leaves hop-following to the caller', () async {
      server.redirects['/a'] = (302, server.url('/secret/x'));
      // The gateway always supplies a policy; this path exists for host-side
      // callers that police URLs themselves. The chain is still walked by us,
      // one validated-by-the-caller request at a time, never by dart:io.
      final response = await transport.send(_request(
        'r8',
        server.url('/a'),
        policy: null,
      ));
      expect(response.status, 200);
      expect(server.seen.map((s) => s.path), <String>['/a', '/secret/x']);
    });

    test('stream applies the same walk and the same refusal', () async {
      server.redirects['/a'] = (302, server.url('/b'));
      final chunks = <String>[];
      await for (final chunk
          in transport.stream(_request('r9', server.url('/a')))) {
        chunks.add(chunk);
      }
      expect(chunks.join(), 'leaf');
      expect(server.seen.map((s) => s.path), <String>['/a', '/b']);

      server.seen.clear();
      server.redirects['/b'] = (302, server.url('/secret/x'));
      await expectLater(
        transport.stream(_request('r10', server.url('/a'))).toList(),
        throwsA(isA<HttpPolicyException>()),
      );
      expect(server.seen.map((s) => s.path), <String>['/a', '/b']);
    });
  });

  group('HttpGateway polices every hop', () {
    test('requests and streams carry the host hop policy', () async {
      final transport = _RecordingTransport();
      final gateway = HttpGateway(
        transport: transport,
        enabled: true,
        allowedHosts: const <String>['api.example.com'],
      );
      await gateway.request(
        requestId: 'r1',
        url: 'https://api.example.com/start',
      );
      await gateway
          .stream(requestId: 's1', url: 'https://api.example.com/sse')
          .toList();
      expect(transport.sent.length, 2);

      final policies = transport.sent.map((r) => r.redirectPolicy).toList();
      expect(policies, everyElement(isNotNull), reason: 'the gateway must police hops');
      final policy = policies.first!;
      expect(policy(Uri.parse('https://api.example.com/next')), isNull);
      expect(policy(Uri.parse('https://sub.api.example.com/next')), isNull);
      expect(policy(Uri.parse('https://evil.com/next')), 'host not allowed');
      expect(policy(Uri.parse('http://api.example.com/next')), 'https required');
    });

    test('a refused hop reaches the plugin without a transport prefix',
        () async {
      final gateway = HttpGateway(
        transport: _RefusingTransport(
          const HttpPolicyException('redirect not allowed: host not allowed'),
        ),
        enabled: true,
      );
      final result = await gateway.request(
        requestId: 'r1',
        url: 'https://api.example.com/start',
      );
      expect(result.ok, isFalse);
      expect(result.error, 'redirect not allowed: host not allowed');
    });

    test('a refused hop on a stream keeps the same message', () async {
      final gateway = HttpGateway(
        transport: _RefusingTransport(const HttpPolicyException('too many redirects')),
        enabled: true,
      );
      final results = <HttpResult>[];
      gateway.results.listen(results.add);
      // The gateway swallows the failure into the recorded result: a plugin
      // streaming a blocked chain simply sees the stream end.
      final chunks = await gateway
          .stream(requestId: 's1', url: 'https://api.example.com/sse')
          .toList();
      expect(chunks, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(results.single.error, 'too many redirects');
    });

    test('an ordinary transport failure keeps its prefix', () async {
      final gateway = HttpGateway(
        transport: _RefusingTransport(const io.SocketException('closed')),
        enabled: true,
      );
      final result = await gateway.request(
        requestId: 'r1',
        url: 'https://api.example.com/start',
      );
      expect(result.error, startsWith('request failed:'));
    });
  });
}
