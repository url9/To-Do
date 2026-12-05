import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Contract tests for the TodoBridge host API.
///
/// assets/bridge/protocol.json is the single source of truth for the API
/// version and method list. todo-bridge.js + node-shim.js are the shipped
/// implementation. These tests keep the two in lockstep so an API bump cannot
/// leave a stale method list, version string or assertion behind.
void main() {
  final protocol = jsonDecode(File(kProtocolAsset).readAsStringSync()) as Map<String, dynamic>;
  final bridge = File(kBridgeAsset).readAsStringSync();
  final shim = File(kNodeShimAsset).readAsStringSync();

  final version = protocol['version'] as String;
  final identity = (protocol['identity'] as List).cast<String>();
  final readMethods = (protocol['readMethods'] as List).cast<String>();
  final intents = (protocol['intents'] as Map).cast<String, String>();
  final namespaces = (protocol['namespaces'] as Map).cast<String, List<dynamic>>();

  group('bridge protocol contract', () {
    test('protocol.json declares a semantic API version', () {
      expect(version, matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(version.split('.').first, '2', reason: 'bridge is still on the v2 API line');
    });

    test('todo-bridge.js version matches protocol.json', () {
      expect(bridge, contains("version: '$version'"),
          reason: 'bridge version must equal protocol.json version ($version)');
    });

    test('every identity and read method is declared in the bridge', () {
      for (final method in [...identity, ...readMethods]) {
        expect(bridge, contains('$method: function'),
            reason: 'bridge missing read/identity method: $method');
      }
    });

    test('every intent method and op is declared in the bridge', () {
      intents.forEach((method, op) {
        // netFetch is produced by the shim's fetch proxy, not a bridge method.
        if (method == 'netFetch') {
          expect(shim, contains("op: 'netFetch'"),
              reason: 'shim fetch must enqueue netFetch intent');
          return;
        }
        expect(bridge, contains('$method: function'),
            reason: 'bridge missing intent method: $method');
        expect(bridge, contains("intent('$op'"),
            reason: 'bridge method $method must enqueue intent op $op');
      });
    });

    test('no duplicate intent ops in the protocol', () {
      expect(intents.values.toSet(), hasLength(intents.length));
    });

    test('every declared namespace exists with its members in the bridge', () {
      namespaces.forEach((ns, members) {
        // A namespace is either a fresh object (api.net = {...}) or members
        // attached onto an existing callable alias (attach(api.tasks, ...)).
        final declared = bridge.contains('api.$ns = ') || bridge.contains('attach(api.$ns,');
        expect(declared, isTrue, reason: 'bridge missing namespace: $ns');
        for (final member in members) {
          // Members appear either as object-literal keys (`rename: function`)
          // or as attach() string args (`'all'`).
          final present = bridge.contains('$member:') || bridge.contains("'$member'");
          expect(present, isTrue,
              reason: 'bridge namespace $ns missing member: $member');
        }
      });
    });

    test('node shim exposes CommonJS essentials', () {
      for (final token in ['module', 'exports', 'require']) {
        expect(shim, contains(token), reason: 'node shim missing: $token');
      }
    });

    test('shim routes fetch through the gateway and traps network bypasses', () {
      expect(shim, contains('function fetch('), reason: 'shim must define fetch proxy');
      expect(shim, contains('op: \'netFetch\''), reason: 'fetch must enqueue netFetch');
      expect(shim, contains('__todoSettle'), reason: 'shim must accept host settlement');
      for (final token in ['XMLHttpRequest', 'EventSource', 'WebSocket', 'sendBeacon']) {
        expect(shim, contains(token), reason: 'shim must trap bypass: $token');
      }
      expect(shim, contains('__todoRunHandler'), reason: 'shim must trap async handler state');
    });

    test('runtime drives async handlers instead of rejecting thenables', () {
      final runtime = File('lib/services/plugin_runtime.dart').readAsStringSync();
      expect(runtime, contains('__todoSettle'),
          reason: 'runtime must settle plugin Promises from the host');
      expect(runtime, contains('executePendingJob'),
          reason: 'runtime must pump the JS microtask queue');
      expect(runtime, contains('xhr: false'),
          reason: 'runtime must disable native fetch/XHR polyfills');
      expect(runtime, contains('handler timeout'),
          reason: 'runtime must bound async handler wall time');
    });

    test('bundle assets are declared in pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final asset in [kBridgeAsset, kNodeShimAsset, kProtocolAsset]) {
        expect(pubspec, contains('- $asset'), reason: 'pubspec missing asset: $asset');
      }
    });
  });
}
