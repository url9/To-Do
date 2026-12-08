import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/http_service.dart';
import 'package:todo/services/plugin_file_service.dart';

/// A file handle used as a request body must be streamed from disk.
///
/// Reading the whole handle into memory (as base64 in JS, then decoded on the
/// host) made a 200 MB upload allocate several hundred MB; the gateway now
/// receives a path plus an exact `Content-Length` and pipes the bytes.
class _CapturingTransport implements HttpTransport {
  HttpRequest? last;

  @override
  Future<HttpResponse> send(HttpRequest request) async {
    last = request;
    return const HttpResponse(status: 200, body: 'ok');
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    last = request;
    yield 'ok';
  }

  @override
  void cancel(String requestId) {}

  @override
  void cancelAll() {}
}

void main() {
  group('file handle range reads', () {
    late io.Directory dir;
    late PluginFileService service;
    late String handleId;
    final bytes = List<int>.generate(4096, (i) => i % 251);

    setUp(() async {
      dir = await io.Directory.systemTemp.createTemp('body_file_stream');
      final file = io.File('${dir.path}/blob.bin');
      await file.writeAsBytes(bytes);
      service = PluginFileService(
        root: io.Directory('${dir.path}/handles'),
        picker: (opts) async => <String>[file.path],
      );
      final picked = await service.pick('p1', <String, dynamic>{});
      handleId = '${((picked['files'] as List).single as Map)['id']}';
    });

    tearDown(() async => dir.delete(recursive: true));

    test('only the requested range is returned', () async {
      final head = await service.read('p1', handleId, <String, dynamic>{
        'offset': 10,
        'length': 5,
      });
      expect(head['size'], 5);
      expect(base64Decode(head['data'] as String), bytes.sublist(10, 15));

      final tail = await service.read('p1', handleId, <String, dynamic>{'offset': 4090});
      expect(base64Decode(tail['data'] as String), bytes.sublist(4090));
    });

    test('a range past the end clamps instead of throwing', () async {
      final read = await service.read('p1', handleId, <String, dynamic>{
        'offset': 4090,
        'length': 999,
      });
      expect(read['size'], 6);
      final beyond = await service.read('p1', handleId, <String, dynamic>{'offset': 99999});
      expect(beyond['size'], 0);
    });

    test('a full read still returns every byte', () async {
      final read = await service.read('p1', handleId, <String, dynamic>{'as': 'base64'});
      expect(read['size'], 4096);
      expect(base64Decode(read['data'] as String), bytes);
    });
  });

  group('resolvePath', () {
    late io.Directory dir;
    late PluginFileService service;

    setUp(() async {
      dir = await io.Directory.systemTemp.createTemp('body_file_resolve');
      service = PluginFileService(root: io.Directory('${dir.path}/handles'));
    });

    tearDown(() async => dir.delete(recursive: true));

    test('returns path, length and mime for the owning plugin only', () async {
      final handle = await service.temp('p1', <String, dynamic>{
        'name': 'note.md',
        'data': base64Encode(utf8.encode('hello')),
      });
      final id = '${handle['id']}';

      final resolved = await service.resolvePath('p1', id);
      expect(resolved, isNotNull);
      expect(resolved!.length, 5);
      expect(resolved.name, 'note.md');
      expect(resolved.mime, 'text/markdown');
      expect(await io.File(resolved.path).readAsString(), 'hello');

      // Never resolvable by another plugin, nor for an unknown id.
      expect(await service.resolvePath('p2', id), isNull);
      expect(await service.resolvePath('p1', 'f_missing'), isNull);
    });

    test('returns null once the file is gone', () async {
      final handle = await service.temp('p1', <String, dynamic>{
        'name': 'gone.bin',
        'data': base64Encode(<int>[1, 2, 3]),
      });
      final id = '${handle['id']}';
      final resolved = await service.resolvePath('p1', id);
      await io.File(resolved!.path).delete();
      expect(await service.resolvePath('p1', id), isNull);
    });
  });

  group('gateway hands the file path to the transport', () {
    test('bodyFilePath and contentLength are forwarded, never the bytes', () async {
      final transport = _CapturingTransport();
      final gateway = HttpGateway(transport: transport, enabled: true);

      final result = await gateway.request(
        requestId: 'r1',
        url: 'https://api.example.com/upload',
        method: 'PUT',
        bodyFilePath: '/tmp/blob.bin',
        contentLength: 1234,
      );

      expect(result.ok, isTrue);
      expect(transport.last!.bodyFilePath, '/tmp/blob.bin');
      expect(transport.last!.contentLength, 1234);
      expect(transport.last!.bodyBytes, isNull);
      expect(transport.last!.body, isNull);
    });
  });

  group('IoHttpTransport streams a file body', () {
    late io.HttpServer server;
    late io.Directory dir;
    late io.File file;
    int? serverContentLength;
    List<int> received = <int>[];
    bool chunked = false;

    setUp(() async {
      received = <int>[];
      serverContentLength = null;
      chunked = false;
      dir = await io.Directory.systemTemp.createTemp('body_file_io');
      file = io.File('${dir.path}/payload.bin');
      await file.writeAsBytes(List<int>.generate(3 * 1024 * 1024, (i) => i % 251));
      server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
      server.listen((io.HttpRequest request) async {
        serverContentLength = request.contentLength;
        chunked = request.headers.value('transfer-encoding') != null;
        final builder = <int>[];
        await for (final chunk in request) {
          builder.addAll(chunk);
        }
        received = builder;
        request.response.statusCode = 200;
        request.response.write('done');
        await request.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });

    HttpRequest fileRequest(String id) => HttpRequest(
          requestId: id,
          uri: Uri.parse('http://127.0.0.1:${server.port}/upload'),
          method: 'POST',
          headers: const <String, String>{},
          bodyFilePath: file.path,
          contentLength: file.lengthSync(),
          timeout: const Duration(seconds: 30),
        );

    test('send pipes the bytes with an exact Content-Length', () async {
      final response = await IoHttpTransport().send(fileRequest('f1'));
      expect(response.status, 200);
      expect(response.body, 'done');
      expect(chunked, isFalse);
      expect(serverContentLength, file.lengthSync());
      expect(received.length, file.lengthSync());
      expect(received, await file.readAsBytes());
    });

    test('stream pipes the same body and yields the response text', () async {
      final chunks = <String>[];
      await for (final chunk in IoHttpTransport().stream(fileRequest('f2'))) {
        chunks.add(chunk);
      }
      expect(chunks.join(), 'done');
      expect(serverContentLength, file.lengthSync());
      expect(received.length, file.lengthSync());
    });

    test('text and byte bodies keep an exact Content-Length too', () async {
      final transport = IoHttpTransport();
      await transport.send(HttpRequest(
        requestId: 't1',
        uri: Uri.parse('http://127.0.0.1:${server.port}/text'),
        method: 'POST',
        headers: const <String, String>{},
        body: 'héllo',
        timeout: const Duration(seconds: 30),
      ));
      expect(serverContentLength, 6);
      expect(utf8.decode(received), 'héllo');

      await transport.send(HttpRequest(
        requestId: 'b1',
        uri: Uri.parse('http://127.0.0.1:${server.port}/bytes'),
        method: 'POST',
        headers: const <String, String>{},
        bodyBytes: <int>[1, 2, 3],
        timeout: const Duration(seconds: 30),
      ));
      expect(serverContentLength, 3);
      expect(received, <int>[1, 2, 3]);
    });
  });
}
