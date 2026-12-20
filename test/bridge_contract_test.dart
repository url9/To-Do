import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Contract tests for the TodoBridge host API (namespace-only surface).
///
/// assets/bridge/protocol.json is the single source of truth for the API
/// version and namespace/method list. todo-bridge.js + node-shim.js are the
/// shipped implementation. These tests keep the two in lockstep.
void main() {
  final protocol = jsonDecode(File(kProtocolAsset).readAsStringSync()) as Map<String, dynamic>;
  final bridge = File(kBridgeAsset).readAsStringSync();
  final shim = File(kNodeShimAsset).readAsStringSync();

  final version = protocol['version'] as String;
  final intents = (protocol['intents'] as Map).cast<String, String>();
  final namespaces = (protocol['namespaces'] as Map).cast<String, List<dynamic>>();

  group('bridge protocol contract (3.11)', () {
    test('protocol.json declares a semantic API version on the v3 line', () {
      expect(version, matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(version.split('.').first, '3', reason: 'bridge must be on the v3 API line');
      expect(protocol.containsKey('readMethods'), isFalse,
          reason: 'v3 has no flat readMethods; namespaces are the only surface');
      expect(protocol.containsKey('identity'), isFalse,
          reason: 'v3 has no flat identity methods; they live under lists');
    });

    test('todo-bridge.js version matches protocol.json', () {
      expect(bridge, contains("version: '$version'"),
          reason: 'bridge version must equal protocol.json version ($version)');
    });

    test('every declared namespace exists with its members in the bridge', () {
      namespaces.forEach((ns, members) {
        expect(bridge, contains('$ns: {'), reason: 'bridge missing namespace: $ns');
        for (final member in members) {
          // `admin` is a nested namespace object; all other members are
          // functions. Accept both declaration forms.
          expect(
            bridge.contains('$member: function') || bridge.contains('$member: {'),
            isTrue,
            reason: 'bridge namespace $ns missing member: $member',
          );
        }
      });
    });

    test('every intent method and op is declared in the bridge', () {
      intents.forEach((method, op) {
        // netFetch/netStream/hostCall are produced by the shim, not bridge methods.
        if (method == 'netFetch' || method == 'netStream' || method == 'hostCall') {
          expect(shim, contains("op: '$op'"),
              reason: 'shim must enqueue $op intent');
          return;
        }
        // netCancel/netCancelAll are produced inside net.* bridge methods.
        expect(bridge, contains("intent('$op'"),
            reason: 'bridge must enqueue intent op $op');
      });
    });

    test('no duplicate intent ops in the protocol', () {
      expect(intents.values.toSet(), hasLength(intents.length));
    });

    test('flat API is fully removed (no legacy aliases)', () {
      // A flat method would be defined directly on `api` as a top-level key,
      // whereas current API methods all live inside a namespace object (`ns: {`).
      // The runtime-level absence is asserted in async_bridge_test.dart via Node.
      expect(bridge, isNot(contains('attach(')),
          reason: 'the API must not use the callable-namespace compatibility shim');
      expect(bridge, contains('global.TodoBridge = api;'),
          reason: 'bridge must still export the API object');
    });

    test('node shim exposes CommonJS essentials', () {
      for (final token in ['module', 'exports', 'require']) {
        expect(shim, contains(token), reason: 'node shim missing: $token');
      }
    });

    test('shim routes all network through the gateway and traps bypasses', () {
      expect(shim, contains('function fetch('), reason: 'shim must define fetch proxy');
      expect(shim, contains("op: 'netFetch'"), reason: 'fetch must enqueue netFetch');
      expect(shim, contains('function __todoStream('), reason: 'shim must define stream proxy');
      expect(shim, contains("op: 'netStream'"), reason: 'stream must enqueue netStream');
      expect(shim, contains('function __todoPushChunk('), reason: 'shim must pump stream chunks');
      expect(shim, contains('function __todoCancel('), reason: 'shim must support cancel');
      expect(shim, contains('__todoSettle'), reason: 'shim must accept host settlement');
      for (final token in ['XMLHttpRequest', 'EventSource', 'WebSocket', 'sendBeacon']) {
        expect(shim, contains(token), reason: 'shim must trap bypass: $token');
      }
      expect(shim, contains('__todoRunHandler'), reason: 'shim must trap async handler state');
    });

    test('runtime drives async handlers and chunk streams', () {
      final runtime = File('lib/services/plugin_runtime.dart').readAsStringSync();
      // Since API 3.7 JS execution lives behind the engine seam: pumping the
      // microtask queue and the xhr guard are in plugin_engine.dart.
      final engine = File('lib/services/plugin_engine.dart').readAsStringSync();
      expect(runtime, contains('__todoSettle'),
          reason: 'runtime must settle plugin Promises from the host');
      expect(runtime, contains('__todoPushChunk'),
          reason: 'runtime must pump stream chunks into JS');
      expect(engine, contains('executePendingJob'),
          reason: 'runtime must pump the JS microtask queue');
      expect(engine, contains('xhr: false'),
          reason: 'runtime must disable native fetch/XHR polyfills');
      expect(runtime, contains('handler timeout'),
          reason: 'runtime must bound async handler wall time');
    });

    test('plugin JavaScript runs on its own host isolate (API 3.7)', () {
      final runtime = File('lib/services/plugin_runtime.dart').readAsStringSync();
      final engine = File('lib/services/plugin_engine.dart').readAsStringSync();
      expect(engine, contains('Isolate.spawn('),
          reason: 'every plugin engine must leave the UI isolate');
      expect(engine, contains('priority: Isolate.immediate'),
          reason: 'a handler stuck in a synchronous loop must be killable');
      expect(engine, contains('PluginEngineDeadException'),
          reason: 'a killed engine must fail its handler instead of hanging it');
      expect(runtime, isNot(contains('getJavascriptRuntime')),
          reason: 'only the engine worker may create a QuickJS runtime');
      expect(runtime, isNot(contains('.executePendingJob()')),
          reason: 'the driver must not reach past the engine seam into QuickJS');
    });

    test('bundle assets are declared in pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final asset in [kBridgeAsset, kNodeShimAsset, kProtocolAsset]) {
        expect(pubspec, contains('- $asset'), reason: 'pubspec missing asset: $asset');
      }
    });
  });
}
