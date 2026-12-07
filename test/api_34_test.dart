import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/http_service.dart';
import 'package:todo/services/job_service.dart';
import 'package:todo/services/plugin_file_service.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/plugin_runtime.dart';
import 'package:todo/services/secure_store_service.dart';
import 'package:todo/services/storage_service.dart';

/// API 3.4 contract (Dart side).
///
/// Covers the security-critical parts of the new surface:
///  * secrets are write-only, keystore-backed, and never appear in the
///    snapshot, the persisted app-state document or `storage`
///  * file handles are per-plugin and short-lived
///  * jobs retry/cancel and never block the handler
///  * the gateway still carries binary bodies, headers and per-request budgets
///  * crypto/atob/TextEncoder produce correct vectors
class _MemSecureBackend implements SecureStoreBackend {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<Set<String>> keys() async => values.keys.toSet();
}

class _CapturingTransport implements HttpTransport {
  _CapturingTransport(this.response);

  HttpRequest? last;
  final HttpResponse response;

  @override
  Future<HttpResponse> send(HttpRequest request) async {
    last = request;
    return response;
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    final result = await send(request);
    yield result.body;
  }

  @override
  void cancel(String requestId) {}

  @override
  void cancelAll() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});

  group('secrets are isolated from normal storage', () {
    test('set stores in the keystore backend, list exposes names only', () async {
      final backend = _MemSecureBackend();
      final store = SecureStoreService(backend: backend);

      await store.set('p1', 'imaApiKey', 'SEKRET-VALUE');
      await store.set('p1', 'imaClientId', 'CLIENT');
      expect(backend.values.values, contains('SEKRET-VALUE'));
      expect(await store.get('p1', 'imaApiKey'), 'SEKRET-VALUE');
      expect(await store.names('p1'), containsAll(<String>['imaApiKey', 'imaClientId']));

      await store.remove('p1', 'imaClientId');
      expect(await store.names('p1'), isNot(contains('imaClientId')));
    });

    test('secret values never leak into snapshot or persisted JSON', () async {
      final backend = _MemSecureBackend();
      final state = AppState(
        storage: StorageService(key: 'api34_secrets'),
        pluginManager: PluginManager(),
        secureStore: SecureStoreService(backend: backend),
      );
      await state.load();

      await state.applyIntent('secretsSet', <String, dynamic>{
        '__pluginId': 'p1',
        'name': 'imaApiKey',
        'value': 'TOPSECRET',
      });

      // Present in the keystore…
      expect(backend.values.values, contains('TOPSECRET'));
      // …but absent from the snapshot (names only) and from persisted state.
      final snapshotJson = jsonEncode(state.pluginSnapshot());
      expect(snapshotJson.contains('TOPSECRET'), isFalse);
      expect(
        ((state.pluginSnapshot()['secretNames'] as Map)['p1'] as List),
        contains('imaApiKey'),
      );

      await state.persist();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('api34_secrets') ?? '', isNot(contains('TOPSECRET')));
    });
  });

  group('file handles', () {
    test('pick/read/temp/remove are scoped per plugin', () async {
      final dir = await Directory.systemTemp.createTemp('api34_files');
      final picked = File('${dir.path}/note.md');
      await picked.writeAsString('hello');
      final service = PluginFileService(
        root: Directory('${dir.path}/handles'),
        picker: (opts) async => <String>[picked.path],
      );

      final result = await service.pick('p1', <String, dynamic>{});
      final handle = (result['files'] as List).single as Map;
      expect(handle['name'], 'note.md');
      expect(handle['mime'], 'text/markdown');

      final read = await service.read('p1', '${handle['id']}', <String, dynamic>{'as': 'utf8'});
      expect(read['data'], 'hello');
      // Another plugin cannot read this handle.
      expect(service.info('p2', '${handle['id']}'), isNull);

      final temp = await service.temp('p1', <String, dynamic>{
        'name': 'x.bin',
        'data': base64Encode(<int>[1, 2, 3, 4]),
      });
      expect(temp['size'], 4);
      expect(await service.remove('p1', '${temp['id']}'), isTrue);

      await dir.delete(recursive: true);
    });
  });

  group('jobs', () {
    test('runs steps in order and reports done', () async {
      final service = JobService(runStep: (pluginId, step) async {
        return <String, dynamic>{'ok': true, 'status': 200};
      });
      await service.start('p1', <String, dynamic>{
        'id': 'j1',
        'steps': <dynamic>[
          <String, dynamic>{'kind': 'request'},
          <String, dynamic>{'kind': 'request'},
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final job = service.status('p1', 'j1')!;
      expect(job['status'], 'done');
      expect((job['results'] as List), hasLength(2));
    });

    test('retries retryable status and then fails', () async {
      var calls = 0;
      final service = JobService(runStep: (pluginId, step) async {
        calls++;
        return <String, dynamic>{'ok': false, 'status': 110010};
      });
      await service.start('p1', <String, dynamic>{
        'id': 'j2',
        'steps': <dynamic>[
          <String, dynamic>{'kind': 'request'},
        ],
        'retry': <String, dynamic>{'max': 2, 'codes': <int>[110010]},
      });
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(calls, 3); // first try + 2 retries
      expect(service.status('p1', 'j2')!['status'], 'error');
    });
  });

  group('gateway still carries binary + headers + budgets', () {
    test('binary body/response and response headers', () async {
      final transport = _CapturingTransport(HttpResponse(
        status: 200,
        body: '',
        bodyBytes: <int>[1, 2, 3],
        headers: <String, String>{'content-type': 'image/png'},
      ));
      final gateway = HttpGateway(transport: transport, enabled: true);

      final result = await gateway.request(
        requestId: 'r1',
        url: 'https://api.example.com/upload',
        method: 'PUT',
        bodyBytes: <int>[9, 9, 9],
        binary: true,
      );

      expect(transport.last!.bodyBytes, <int>[9, 9, 9]);
      expect(result.bodyBase64, base64Encode(<int>[1, 2, 3]));
      expect(result.headers?['content-type'], 'image/png');
    });

    test('per-request maxResponseBytes truncates', () async {
      final transport = _CapturingTransport(HttpResponse(
        status: 200,
        body: '',
        bodyBytes: <int>[1, 2, 3, 4, 5],
      ));
      final gateway = HttpGateway(transport: transport, enabled: true);
      final result = await gateway.request(
        requestId: 'r2',
        url: 'https://api.example.com/x',
        maxResponseBytes: 2,
        binary: true,
      );
      expect(result.truncated, isTrue);
      expect(base64Decode(result.bodyBase64!), <int>[1, 2]);
    });

    test('https + allow-list are still enforced', () async {
      final gateway = HttpGateway(
        transport: _CapturingTransport(HttpResponse(status: 200, body: '')),
        enabled: true,
        allowedHosts: const <String>['api.example.com'],
      );
      expect(gateway.validateUrl('http://api.example.com/x'), 'https required');
      expect(gateway.validateUrl('https://evil.test/x'), 'host not allowed');
      expect(gateway.validateUrl('https://api.example.com/x'), isNull);
    });
  });

  group('crypto and encoders (shipped JS)', () {
    final shim = File(kNodeShimAsset).readAsStringSync();
    final bridge = File(kBridgeAsset).readAsStringSync();

    String runNode(String script) {
      final result = Process.runSync(
        'node',
        <String>['-e', '$bridge\n$shim\n$script'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) fail('node exited ${result.exitCode}: ${result.stderr}');
      return (result.stdout as String).trim();
    }

    test('SHA-1 and HMAC-SHA1 match known vectors', () {
      final out = runNode('''
        console.log(JSON.stringify({
          sha1: TodoBridge.crypto.digest('sha1', 'abc'),
          hmac: TodoBridge.crypto.hmac('sha1', 'key', 'The quick brown fox jumps over the lazy dog'),
          hmacB64: TodoBridge.crypto.hmac('sha1', 'key', 'The quick brown fox jumps over the lazy dog', { as: 'base64' })
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['sha1'], 'a9993e364706816aba3e25717850c26c9cd0d89d');
      expect(value['hmac'], 'de7c9b85b8b78aa6bc8a7a36f70a90701c9db4d9');
      expect(value['hmacB64'], isNotEmpty);
    });

    test('atob/btoa and TextEncoder round-trip', () {
      final out = runNode('''
        var enc = new TextEncoder().encode('中a');
        var dec = new TextDecoder().decode(enc);
        console.log(JSON.stringify({
          bytes: Array.prototype.slice.call(enc),
          decoded: dec,
          roundtrip: atob(btoa('hello')),
          b64: btoa('abc')
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['bytes'], <int>[228, 184, 173, 97]);
      expect(value['decoded'], '中a');
      expect(value['roundtrip'], 'hello');
      expect(value['b64'], 'YWJj');
    });

    test('secrets.list exposes names only, no getter', () {
      final out = runNode('''
        var __TODO_SECRETS__ = ['imaApiKey'];
        console.log(JSON.stringify({
          list: TodoBridge.secrets.list(),
          has: TodoBridge.secrets.has('imaApiKey'),
          getter: typeof TodoBridge.secrets.get
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect((value['list'] as List).single, <String, dynamic>{'key': 'imaApiKey', 'set': true});
      expect(value['has'], isTrue);
      expect(value['getter'], 'undefined');
    });
  });
}
