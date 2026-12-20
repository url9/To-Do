import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Verifies the v3.0 async bridge by running the shipped shim + bridge inside
/// Node (which, like QuickJS, has native Promise + async generators). This
/// exercises the real JS source without needing the QuickJS native library.
///
/// Asserted:
///  * namespace-only API (v3), no flat methods
///  * fetch() enqueues netFetch instead of opening a socket
///  * __todoSettle resolves the Promise with a Response-like value
///  * net.batch / Promise.all drive parallel requests through the same proxy
///  * net.stream yields host-pushed chunks via an async iterator
///  * cancel rejects in-flight Promises and closes streams
///  * every network bypass throws
void main() {
  final shim = File(kNodeShimAsset).readAsStringSync();
  final bridge = File(kBridgeAsset).readAsStringSync();

  String runNode(String script) {
    final result = Process.runSync(
      'node',
      <String>['-e', '$bridge\n$shim\n$script'],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (result.exitCode != 0) {
      fail('node exited ${result.exitCode}: ${result.stderr}');
    }
    return (result.stdout as String).trim();
  }

  group('async bridge (3.0)', () {
    test('API is namespace-only with the v3 version', () {
      final out = runNode('''
        console.log(JSON.stringify({
          version: TodoBridge.version,
          flat: typeof TodoBridge.allTasks,
          tasksAll: typeof TodoBridge.tasks.all,
          netFetch: typeof TodoBridge.net.fetch,
          netBatch: typeof TodoBridge.net.batch,
          netStream: typeof TodoBridge.net.stream,
          netCancel: typeof TodoBridge.net.cancel,
          authAuthorize: typeof TodoBridge.auth.authorize,
          storageGet: typeof TodoBridge.storage.get,
          storagePut: typeof TodoBridge.storage.put,
          storageRemove: typeof TodoBridge.storage.remove,
          storageCacheGet: typeof TodoBridge.storage.cacheGet,
          storageCachePut: typeof TodoBridge.storage.cachePut,
          storageCacheRemove: typeof TodoBridge.storage.cacheRemove,
          storageInfo: typeof TodoBridge.storage.info,
          storageAdminOverview: typeof TodoBridge.storage.admin.overview,
          storageAdminSetQuota: typeof TodoBridge.storage.admin.setQuota,
          storageAdminClearCache: typeof TodoBridge.storage.admin.clearCache,
          navOpenStorage: typeof TodoBridge.nav.openStorage,
          setContributions: typeof TodoBridge.plugins.setContributions,
          netRemote: typeof TodoBridge.net.remote,
          secretsSet: typeof TodoBridge.secrets.set,
          secretsList: typeof TodoBridge.secrets.list,
          cryptoHmac: typeof TodoBridge.crypto.hmac,
          cryptoDigest: typeof TodoBridge.crypto.digest,
          fsPick: typeof TodoBridge.fs.pick,
          fsRead: typeof TodoBridge.fs.read,
          jobStart: typeof TodoBridge.job.start,
          jobStatus: typeof TodoBridge.job.status,
          notifyShow: typeof TodoBridge.notify.show,
          cacheGet: typeof TodoBridge.cache.get
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['version'], '3.11.0');
      expect(value['flat'], 'undefined', reason: 'flat API must be gone in v3');
      expect(value['tasksAll'], 'function');
      expect(value['netFetch'], 'function');
      expect(value['netBatch'], 'function');
      expect(value['netStream'], 'function');
      expect(value['netCancel'], 'function');
      expect(value['authAuthorize'], 'function');
      expect(value['storageGet'], 'function');
      expect(value['storagePut'], 'function');
      expect(value['storageRemove'], 'function');
      expect(value['storageCacheGet'], 'function');
      expect(value['storageCachePut'], 'function');
      expect(value['storageCacheRemove'], 'function');
      expect(value['storageInfo'], 'function');
      expect(value['storageAdminOverview'], 'function');
      expect(value['storageAdminSetQuota'], 'function');
      expect(value['storageAdminClearCache'], 'function');
      expect(value['navOpenStorage'], 'function');
      expect(value['setContributions'], 'function');
      expect(value['netRemote'], 'function');
      expect(value['secretsSet'], 'function');
      expect(value['secretsList'], 'function');
      expect(value['cryptoHmac'], 'function');
      expect(value['cryptoDigest'], 'function');
      expect(value['fsPick'], 'function');
      expect(value['fsRead'], 'function');
      expect(value['jobStart'], 'function');
      expect(value['jobStatus'], 'function');
      expect(value['notifyShow'], 'function');
      expect(value['cacheGet'], 'function');
    });

    test('storage read returns an isolated clone and writes are intents', () {
      final out = runNode('''
        var __TODO_STORAGE__ = { title: 'Day Tracker', goals: [1, 2] };
        var doc = TodoBridge.storage.get();
        doc.goals.push(3);
        var afterMutation = TodoBridge.storage.get().goals.length;
        TodoBridge.storage.put({ title: 'v2' });
        TodoBridge.storage.remove();
        console.log(JSON.stringify({
          title: doc.title,
          afterMutation: afterMutation,
          intents: __TODO_INTENTS__
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['title'], 'Day Tracker');
      // Mutating the returned clone must not affect the injected object.
      expect(value['afterMutation'], 2);
      final intents = value['intents'] as List;
      expect(intents, hasLength(2));
      expect((intents[0] as Map)['op'], 'storagePut');
      expect(((intents[0] as Map)['args'] as Map)['document'], {'title': 'v2'});
      expect((intents[1] as Map)['op'], 'storageRemove');
    });

    test('fetch enqueues a netFetch intent, no socket', () {
      final out = runNode('''
        fetch('https://api.example.com/x', { method: 'POST', body: 'hi' });
        console.log(JSON.stringify(__TODO_INTENTS__));
      ''');
      final intents = jsonDecode(out) as List;
      expect(intents, hasLength(1));
      final intent = intents.first as Map<String, dynamic>;
      expect(intent['op'], 'netFetch');
      final args = intent['args'] as Map<String, dynamic>;
      expect(args['url'], 'https://api.example.com/x');
      expect(args['method'], 'POST');
      expect(args['body'], 'hi');
      expect(args['requestId'], isNotEmpty);
    });

    test('__todoSettle resolves the Promise with a Response-like value', () {
      final out = runNode('''
        fetch('https://api.example.com/me').then(function (r) {
          return r.json().then(function (j) {
            console.log(JSON.stringify({ ok: r.ok, status: r.status, name: j.name }));
          });
        });
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoSettle(id, true, { ok: true, status: 200, body: '{"name":"Ada"}' });
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['ok'], isTrue);
      expect(value['status'], 200);
      expect(value['name'], 'Ada');
    });

    // The host injects an object literal, but a payload can also arrive as an
    // escaped JSON string (hosts used to encode it twice) or as a bare reason.
    // Reading `payload.status` off either of those silently produced an empty
    // Response, so the shim normalizes before it looks at anything.
    test('__todoSettle accepts an escaped JSON string payload', () {
      final out = runNode('''
        fetch('https://api.example.com/me').then(function (r) {
          return r.json().then(function (j) {
            console.log(JSON.stringify({ ok: r.ok, status: r.status, name: j.name }));
          });
        });
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoSettle(id, true, JSON.stringify({ ok: true, status: 200, body: '{"name":"Ada"}' }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['ok'], isTrue);
      expect(value['status'], 200);
      expect(value['name'], 'Ada');
    });

    test('__todoSettle rejects with the payload error, not a generic text', () {
      final out = runNode('''
        fetch('https://api.example.com/me').catch(function (e) {
          console.log(JSON.stringify({ message: e.message }));
        });
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoSettle(id, false, JSON.stringify({ error: 'redirect not allowed: host not allowed' }));
      ''');
      expect(
        (jsonDecode(out) as Map<String, dynamic>)['message'],
        'redirect not allowed: host not allowed',
      );
    });

    test('__todoSettleValue accepts a string payload and resolves the raw value',
        () {
      final out = runNode('''
        TodoBridge.net.remote('cos', '/put', { key: 'a' }).then(function (r) {
          console.log(JSON.stringify({ status: r.status, fileId: r.fileId }));
        });
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoSettleValue(id, true, JSON.stringify({ ok: true, status: 200, fileId: 'f9' }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['status'], 200);
      expect(value['fileId'], 'f9');
    });

    test('__todoSettleAll turns a bare reason string into the rejection message',
        () {
      final out = runNode('''
        fetch('https://a.example.com/1').catch(function (e) {
          console.log(JSON.stringify({ message: e.message }));
        });
        __todoSettleAll(false, 'handler timeout');
      ''');
      expect(
        (jsonDecode(out) as Map<String, dynamic>)['message'],
        'handler timeout',
        reason: 'the reason the host gave must reach the plugin',
      );
    });

    test('net.batch drives parallel requests through the same proxy', () {
      final out = runNode('''
        TodoBridge.net.batch([
          { url: 'https://a.example.com/1' },
          { url: 'https://b.example.com/2' }
        ]).then(function (rs) {
          console.log(JSON.stringify(rs.map(function (r) { return r.status; })));
        });
        for (var i = 0; i < __TODO_INTENTS__.length; i++) {
          var id = __TODO_INTENTS__[i]['args']['requestId'];
          __todoSettle(id, true, { ok: true, status: 200, body: 'x' });
        }
      ''');
      expect(jsonDecode(out), <dynamic>[200, 200]);
    });

    test('net.stream yields host-pushed chunks via async iterator', () {
      final out = runNode('''
        var it = TodoBridge.net.stream('https://s.example.com/events');
        var chunks = [];
        var collected = (async function () {
          for await (var c of it) { chunks.push(c); }
          console.log(JSON.stringify(chunks));
        })();
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoPushChunk(id, 'a', false, null);
        __todoPushChunk(id, 'b', false, null);
        __todoPushChunk(id, null, true, null);
      ''');
      expect(jsonDecode(out), <dynamic>['a', 'b']);
    });

    test('__todoSettleAll rejects every in-flight Promise (module off = local)', () {
      final out = runNode('''
        var settled = [];
        var done = 0;
        function onSettle(tag) {
          return function (e) {
            settled.push(tag + ':' + e.message);
            done += 1;
            if (done === 2) {
              console.log(JSON.stringify({
                settled: settled,
                pending: Object.keys(__TODO_ASYNC_PENDING__).length
              }));
            }
          };
        }
        fetch('https://a.example.com/1').catch(onSettle('a'));
        fetch('https://b.example.com/2').catch(onSettle('b'));
        __todoSettleAll(false, { error: 'gateway disabled' });
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      final settled = value['settled'] as List;
      expect(settled, hasLength(2),
          reason: 'every in-flight fetch must be rejected when the module closes');
      expect(settled.join(' '), contains('gateway disabled'));
      expect(value['pending'], 0, reason: 'no Promise may remain pending after shutdown');
    });

    test('net.cancel rejects the matching in-flight Promise', () {
      final out = runNode('''
        var a = fetch('https://a.example.com/1').catch(function (e) { return 'a:' + e.message; });
        var b = fetch('https://b.example.com/2').catch(function (e) { return 'b:' + e.message; });
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoCancel(id);
        var idB = __TODO_INTENTS__[1]['args']['requestId'];
        __todoSettle(idB, true, { ok: true, status: 200, body: '' });
        Promise.all([a, b]).then(function (r) {
          console.log(JSON.stringify({
            results: r,
            pending: Object.keys(__TODO_ASYNC_PENDING__).length
          }));
        });
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      final results = value['results'] as List;
      expect(results[0], 'a:cancelled', reason: 'cancelled request must reject');
      expect((results[1] as Map<String, dynamic>)['ok'], isTrue,
          reason: 'other in-flight requests must be untouched');
      expect(value['pending'], 0, reason: 'no request remains pending after settle');
    });

    test('cancel closes a stream buffer with an error', () {
      final out = runNode('''
        var it = TodoBridge.net.stream('https://s.example.com/x');
        var err = null;
        (async function () {
          try { for await (var c of it) {} }
          catch (e) { err = e.message; }
          console.log(JSON.stringify({ err: err }));
        })();
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoCancel(id);
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['err'], 'cancelled');
    });

    test('all network bypasses throw', () {
      // The traps are declared as top-level bindings by the shim. In `node -e`
      // a `var` does not shadow `globalThis`, and Node ships a real global
      // WebSocket, so the identifiers are referenced directly here.
      final out = runNode('''
        var names = ['XMLHttpRequest', 'WebSocket', 'EventSource'];
        var ctors = [XMLHttpRequest, WebSocket, EventSource];
        var threw = [];
        for (var i = 0; i < names.length; i++) {
          try {
            new ctors[i]('https://evil.example.com');
          } catch (e) { threw.push(names[i]); }
        }
        try { navigator.sendBeacon('https://evil.example.com', 'x'); }
        catch (e) { threw.push('sendBeacon'); }
        console.log(JSON.stringify(threw));
      ''');
      expect(jsonDecode(out), containsAll(<String>[
        'XMLHttpRequest', 'WebSocket', 'EventSource', 'sendBeacon',
      ]));
    });
  });
}
