import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Verifies the v2.4 async bridge contract by running the shipped shim + bridge
/// inside Node (which, like QuickJS, has native Promise). This exercises the
/// real JS source without needing the QuickJS native library in the test VM.
///
/// What is asserted:
///  * fetch() enqueues a netFetch intent instead of opening a socket
///  * __todoSettle resolves the Promise with a Response-like value
///  * Promise.all drives parallel requests through the same proxy
///  * every network bypass (XHR/WebSocket/EventSource/sendBeacon) throws
///  * the namespaced API and legacy flat API are both present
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

  group('async bridge (2.4)', () {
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
        // Host settles with a JSON body.
        var id = __TODO_INTENTS__[0]['args']['requestId'];
        __todoSettle(id, true, { ok: true, status: 200, body: '{"name":"Ada"}' });
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['ok'], isTrue);
      expect(value['status'], 200);
      expect(value['name'], 'Ada');
    });

    test('Promise.all drives parallel requests through the same proxy', () {
      final out = runNode('''
        var results = [];
        Promise.all([
          fetch('https://a.example.com/1'),
          fetch('https://b.example.com/2')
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

    test('all network bypasses throw', () {
      final out = runNode('''
        var names = ['XMLHttpRequest', 'WebSocket', 'EventSource'];
        var threw = [];
        for (var i = 0; i < names.length; i++) {
          try {
            var Ctor = globalThis[names[i]];
            new Ctor('https://evil.example.com');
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

    test('namespaced API and legacy flat API coexist', () {
      final out = runNode('''
        console.log(JSON.stringify({
          version: TodoBridge.version,
          flat: typeof TodoBridge.allTasks,
          tasksAll: typeof TodoBridge.tasks.all,
          netFetch: typeof TodoBridge.net.fetch,
          authAuthorize: typeof TodoBridge.auth.authorize,
          legacyTasksCallable: typeof TodoBridge.tasks
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['version'], '2.4.0');
      expect(value['flat'], 'function');
      expect(value['tasksAll'], 'function');
      expect(value['netFetch'], 'function');
      expect(value['authAuthorize'], 'function');
      // Callable namespace: legacy `tasks(key)` still works.
      expect(value['legacyTasksCallable'], 'function');
    });
  });
}
