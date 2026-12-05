import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Contract tests for the TodoBridge host API.
///
/// assets/bridge/protocol.json is the single source of truth for the API
/// version and method list. todo-bridge.js is the shipped implementation.
/// These tests keep the two in lockstep so an API bump cannot leave a stale
/// method list, version string or test assertion behind.
void main() {
  final protocol = jsonDecode(File(kProtocolAsset).readAsStringSync()) as Map<String, dynamic>;
  final bridge = File(kBridgeAsset).readAsStringSync();
  final shim = File(kNodeShimAsset).readAsStringSync();

  final version = protocol['version'] as String;
  final identity = (protocol['identity'] as List).cast<String>();
  final readMethods = (protocol['readMethods'] as List).cast<String>();
  final intents = (protocol['intents'] as Map).cast<String, String>();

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
        expect(bridge, contains('$method: function'),
            reason: 'bridge missing intent method: $method');
        expect(bridge, contains("intent('$op'"),
            reason: 'bridge method $method must enqueue intent op $op');
      });
    });

    test('no duplicate intent ops in the protocol', () {
      expect(intents.values.toSet(), hasLength(intents.length));
    });

    test('node shim exposes CommonJS essentials', () {
      for (final token in ['module', 'exports', 'require']) {
        expect(shim, contains(token), reason: 'node shim missing: $token');
      }
    });

    test('node shim traps async constructs (no event loop)', () {
      for (final token in [
        '__todoAsyncTrap',
        'var Promise',
        'var fetch',
        'var XMLHttpRequest',
        'var setInterval',
        'var queueMicrotask',
      ]) {
        expect(shim, contains(token), reason: 'shim missing async trap: $token');
      }
    });

    test('runtime rejects thenable handler results (async handlers)', () {
      final runtime = File('lib/services/plugin_runtime.dart').readAsStringSync();
      expect(runtime, contains("typeof __todoData.then === 'function'"),
          reason: 'runtime must reject async handlers returning a thenable');
    });

    test('bundle assets are declared in pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final asset in [kBridgeAsset, kNodeShimAsset, kProtocolAsset]) {
        expect(pubspec, contains('- $asset'), reason: 'pubspec missing asset: $asset');
      }
    });
  });
}
