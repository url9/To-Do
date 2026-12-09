import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/services/plugin_engine.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Tests for the per-plugin host isolate (API 3.7).
///
/// Two layers are covered on purpose. The bookkeeping — a killed engine must
/// fail its handler, must be dropped, must not take other plugins with it — is
/// driven by a fake engine so it runs anywhere. The preemption itself cannot be
/// faked: only a real QuickJS call blocks, so those tests need the native
/// library and skip when it is absent.

/// flutter_js loads its native bridge from `LIBQUICKJSC_TEST_PATH` under
/// `flutter test`; on a device the library ships inside the APK. Without the
/// variable the worker isolate cannot build an engine, so these tests would fail
/// for an environmental reason rather than a code one.
final bool _hasQuickJs = Platform.environment.containsKey('LIBQUICKJSC_TEST_PATH');
const String _needsQuickJs =
    'needs LIBQUICKJSC_TEST_PATH pointing at libquickjs_c_bridge_plugin.so';

/// An engine that behaves like a settled handler: it records every script and
/// answers the two probes the driver reads back.
class _ScriptedEngine implements PluginEngine {
  _ScriptedEngine();

  final List<String> scripts = <String>[];

  /// Bundles evaluated, i.e. handler runs that reached this engine.
  int runs = 0;
  bool disposed = false;

  @override
  Future<String?> evaluate(String code) async {
    scripts.add(code);
    // The bundle declares the same globals the probes read, so it is matched by
    // the call that starts the handler.
    if (code.contains('__todoRunHandler')) {
      runs += 1;
      return '';
    }
    if (code.startsWith('JSON.stringify(__TODO_ASYNC_STATE__)')) {
      return '{"done":true,"value":{"ran":true},"error":null}';
    }
    if (code.startsWith('JSON.stringify(__TODO_INTENTS__')) return '[]';
    return '';
  }

  @override
  Future<void> pump() async {}

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// An engine its supervisor already killed: every step reports the death.
class _DeadEngine implements PluginEngine {
  _DeadEngine(this.reason);

  final String reason;
  final List<String> scripts = <String>[];
  bool disposed = false;

  @override
  Future<String?> evaluate(String code) async {
    scripts.add(code);
    throw PluginEngineDeadException(reason);
  }

  @override
  Future<void> pump() async {
    throw PluginEngineDeadException(reason);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

PluginRecord _plugin(String id, {String source = 'module.exports = { render: function(){} };'}) =>
    PluginRecord(
      manifest: PluginManifest(
        id: id,
        name: LocalizedText(en: id, zh: id),
        version: '1.0.0',
        description: const LocalizedText(en: '', zh: ''),
        main: 'index.js',
      ),
      source: 'installed',
      files: <String, String>{'index.js': source},
    );

void main() {
  group('engine death bookkeeping', () {
    test('a killed engine fails its handler with the supervisor reason', () async {
      const reason = 'handler killed: exceeded 10000ms of JavaScript CPU time';
      final dead = _DeadEngine(reason);
      final runtime = PluginRuntime(
        assetLoader: (String _) async => '',
        engineFactory: (String _) => dead,
        networkEnabled: () => true,
        handlerTimeout: const Duration(seconds: 5),
        pumpInterval: const Duration(milliseconds: 2),
      );

      final result = await runtime.invoke(_plugin('alpha'), 'render');

      expect(
        result.error,
        reason,
        reason: 'a preempted handler must report why, not look like a plugin '
            'that returned nothing',
      );
      expect(result.data, isNull);
      expect(dead.scripts, isNotEmpty, reason: 'the bundle reached the engine');
      expect(dead.disposed, isTrue,
          reason: 'a dead engine must not stay in the per-plugin LRU');
      runtime.dispose();
    });

    test('the next run of the same plugin gets a fresh engine', () async {
      final dead = _DeadEngine('handler killed');
      final fresh = _ScriptedEngine();
      var creations = 0;
      final runtime = PluginRuntime(
        assetLoader: (String _) async => '',
        engineFactory: (String _) => creations++ == 0 ? dead : fresh,
        networkEnabled: () => true,
        handlerTimeout: const Duration(seconds: 5),
        pumpInterval: const Duration(milliseconds: 2),
      );

      final first = await runtime.invoke(_plugin('alpha'), 'render');
      expect(first.error, 'handler killed');

      final second = await runtime.invoke(_plugin('alpha'), 'render');
      expect(second.error, isNull);
      expect(second.data, <String, dynamic>{'ran': true});
      expect(creations, 2, reason: 'the killed sandbox was not handed out again');
      expect(fresh.runs, 1);
      runtime.dispose();
    });

    test('one runaway plugin does not disturb another plugin engine', () async {
      final betas = <_ScriptedEngine>[];
      final runtime = PluginRuntime(
        assetLoader: (String _) async => '',
        engineFactory: (String pluginId) {
          if (pluginId == 'alpha') return _DeadEngine('handler killed');
          final engine = _ScriptedEngine();
          betas.add(engine);
          return engine;
        },
        networkEnabled: () => true,
        handlerTimeout: const Duration(seconds: 5),
        pumpInterval: const Duration(milliseconds: 2),
      );

      expect((await runtime.invoke(_plugin('alpha'), 'render')).error,
          'handler killed');

      // beta keeps ONE engine across runs: its isolate is reused, and alpha's
      // death neither dropped it nor forced a rebuild.
      expect((await runtime.invoke(_plugin('beta'), 'render')).error, isNull);
      expect((await runtime.invoke(_plugin('beta'), 'render')).error, isNull);
      expect(betas, hasLength(1));
      expect(betas.single.runs, 2);
      runtime.dispose();
    });
  });

  group('real isolate engine', () {
    test('plugin JavaScript runs on its own isolate', () async {
      final engine = IsolatePluginEngine();
      expect(await engine.evaluate('1 + 1'), '2');
      await engine.pump();
      expect(await engine.evaluate('JSON.stringify({ok: [1, 2]})'),
          '{"ok":[1,2]}');
      await engine.dispose();
      // Disposal is terminal, exactly like a kill: nobody may keep evaluating
      // into a freed QuickJS runtime.
      await expectLater(
        engine.evaluate('1 + 1'),
        throwsA(isA<PluginEngineDeadException>()),
      );
    },
        skip: _hasQuickJs ? false : _needsQuickJs,
        timeout: const Timeout(Duration(seconds: 60)));

    test('a script that will not return is killed at its CPU budget', () async {
      // 4e8 QuickJS iterations take seconds, so finishing inside the budget
      // would mean the budget was never enforced.
      final engine = IsolatePluginEngine(budget: const Duration(milliseconds: 200));
      final started = DateTime.now();
      await expectLater(
        engine.evaluate('var i = 0; while (i < 400000000) { i += 1; } i;'),
        throwsA(isA<PluginEngineDeadException>()
            .having((PluginEngineDeadException e) => e.message, 'message',
                contains('handler killed'))),
      );
      final elapsed = DateTime.now().difference(started);
      expect(elapsed, lessThan(const Duration(milliseconds: 1500)),
          reason: 'the long-running script was cut short, not awaited');
      // A killed engine is terminal, and the caller is still in charge.
      await expectLater(
        engine.evaluate('1 + 1'),
        throwsA(isA<PluginEngineDeadException>()),
      );
      final replacement = IsolatePluginEngine();
      expect(await replacement.evaluate('1 + 1'), '2');
      await replacement.dispose();
    },
        skip: _hasQuickJs ? false : _needsQuickJs,
        timeout: const Timeout(Duration(seconds: 60)));

    test('a synchronous loop in a handler no longer freezes the host', () async {
      // The wall-clock handler timeout is deliberately far above the CPU budget:
      // only the supervisor kill can end this run.
      final runtime = PluginRuntime(
        assetLoader: (String path) async => File(path).readAsStringSync(),
        engineFactory: (String _) =>
            IsolatePluginEngine(budget: const Duration(milliseconds: 500)),
        networkEnabled: () => true,
        handlerTimeout: const Duration(seconds: 30),
      );
      // Bounded rather than endless so the killed worker releases its thread;
      // the statement still needs seconds, not milliseconds.
      final record = _plugin(
        'spinner',
        source: 'module.exports = { render: function () {'
            ' var i = 0; while (i < 400000000) { i += 1; } return {i: i}; } };',
      );

      var ticks = 0;
      final timer = Timer.periodic(const Duration(milliseconds: 20), (_) {
        ticks += 1;
      });
      final result = await runtime.invoke(record, 'render');
      timer.cancel();

      expect(result.error, contains('handler killed'));
      expect(
        ticks,
        greaterThan(0),
        reason: 'the host isolate kept running while plugin JS spun',
      );
      // The plugin is not poisoned: its next handler gets a clean isolate.
      expect((await runtime.invoke(_plugin('spinner'), 'render')).error, isNull);
      runtime.dispose();
    },
        skip: _hasQuickJs ? false : _needsQuickJs,
        timeout: const Timeout(Duration(seconds: 60)));
  });
}
