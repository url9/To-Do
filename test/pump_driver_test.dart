import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_runtime.dart';
import 'package:todo/services/storage_service.dart';
import 'package:todo/widgets/plugin_invoke.dart';

/// Regression for the "enabling the Network Module freezes the app" bug.
///
/// The async driver used to hammer the sandbox: every 10 ms it re-serialized
/// the WHOLE `__TODO_INTENTS__` array (bodies included) and re-read the async
/// state. `evaluate` is a synchronous FFI call into QuickJS, so that loop kept
/// the UI isolate busy, starved the request completions it was waiting for, and
/// each handler then ran until the 30 s safety timeout. Because handler runs are
/// serialized on one shared runtime, a single network plugin stalled every
/// plugin screen at once.
///
/// Asserted here:
///  * the driver wakes on a host result instead of waiting for its next tick
///  * each intent is marshalled to Dart exactly once, however long the wait
class _Sandbox extends FlutterJsPlatformEmpty {
  _Sandbox(this.intents);

  /// Intents the sandbox reports, in order. The test appends more while the
  /// handler runs, exactly like a plugin awaiting one request after another.
  final List<Map<String, dynamic>> intents;

  /// Every `evaluate` payload, for byte-level assertions.
  final List<String> evaluated = <String>[];

  /// The slice offsets the driver asked for, in order.
  final List<int> reads = <int>[];

  /// What the driver actually received for each slice request.
  final List<String> serialized = <String>[];

  bool done = false;
  int stateReads = 0;

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    evaluated.add(code);
    if (code.contains('JSON.stringify(__TODO_ASYNC_STATE__)')) {
      stateReads += 1;
      return JsEvalResult(
        jsonEncode(<String, dynamic>{
          'done': done,
          'value': done ? <String, dynamic>{'ok': true} : null,
          'error': null,
        }),
        null,
      );
    }
    final slice = RegExp(r'__TODO_INTENTS__\.slice\((\d+)\)').firstMatch(code);
    if (slice != null) {
      final from = int.parse(slice.group(1)!);
      reads.add(from);
      final tail = from >= intents.length
          ? const <Map<String, dynamic>>[]
          : intents.sublist(from, intents.length);
      final body = jsonEncode(tail);
      serialized.add(body);
      return JsEvalResult(body, null);
    }
    if (code.contains('JSON.stringify(__TODO_INTENTS__)')) {
      return JsEvalResult(jsonEncode(intents), null);
    }
    if (code.startsWith('__todoSettle(') || code.startsWith('__todoSettleValue(')) {
      final settled = RegExp(r'^__todoSettle\w*\("(.*?)"').firstMatch(code)?.group(1);
      // A handler that awaited its first request now issues the next one; the
      // last request in the chain settles the handler.
      if (settled == 'net_last') {
        done = true;
      } else {
        intents.add(_fetch('net_last', 'BODY_LAST'));
      }
    }
    return JsEvalResult('', null);
  }

  @override
  int executePendingJob() => 0;

  @override
  void dispose() {}
}

Map<String, dynamic> _fetch(String requestId, String body) => <String, dynamic>{
      'op': 'netFetch',
      'args': <String, dynamic>{
        'requestId': requestId,
        'url': 'https://example.com/$requestId',
        'method': 'POST',
        'body': body,
      },
    };

PluginRecord _plugin(String id) => PluginRecord(
      manifest: PluginManifest(
        id: id,
        name: LocalizedText(en: id, zh: id),
        version: '1.0.0',
        description: const LocalizedText(en: '', zh: ''),
        main: 'index.js',
      ),
      source: 'installed',
      files: <String, String>{'index.js': 'module.exports = { render: async function(){} };'},
    );

/// Runtime that records how often AppState asked it to run a handler.
class _CountingRuntime extends PluginRuntime {
  _CountingRuntime(this.gate)
      : super(runtimeFactory: FlutterJsPlatformEmpty.new, assetLoader: (String _) async => '');

  final Completer<void>? gate;
  int runs = 0;
  final List<String> calls = <String>[];
  final List<String> forgotten = <String>[];

  @override
  Future<PluginInvokeResult> invoke(
    PluginRecord record,
    String handler, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) async {
    // The load/install handshake also runs a handler; only real calls count.
    if (handler != 'describe') {
      runs += 1;
      calls.add('$handler ${jsonEncode(payload)}');
      await gate?.future;
    }
    return PluginInvokeResult(data: <String, dynamic>{'runs': runs});
  }

  @override
  void forget(String pluginId) {
    forgotten.add(pluginId);
    super.forget(pluginId);
  }

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('async driver', () {
    test('wakes on the host result instead of waiting for the next tick', () async {
      final sandbox = _Sandbox(<Map<String, dynamic>>[_fetch('net_first', 'BODY_ONE')]);
      final runtime = PluginRuntime(
        runtimeFactory: () => sandbox,
        assetLoader: (String _) async => '',
        // The safety-net period is deliberately huge: the handler may only
        // finish if the settle itself wakes the driver.
        pumpInterval: const Duration(seconds: 30),
        handlerTimeout: const Duration(seconds: 5),
        networkEnabled: () => true,
        fetcher: (Map<String, dynamic> spec) async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return HttpFetchResult(ok: true, status: 200, body: '{}');
        },
      );

      final watch = Stopwatch()..start();
      final result = await runtime.invoke(_plugin('alpha'), 'render');
      watch.stop();

      expect(result.error, isNull);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)),
          reason: 'the driver polled instead of waking on the result');
      expect(sandbox.done, isTrue);
      // Three handler steps (first request, second request, settle) — a polling
      // driver would have read the state thousands of times in the same window.
      expect(sandbox.stateReads, lessThan(10));
    });

    test('serializes each intent exactly once while the queue grows', () async {
      final sandbox = _Sandbox(<Map<String, dynamic>>[_fetch('net_first', 'BODY_ONE')]);
      final runtime = PluginRuntime(
        runtimeFactory: () => sandbox,
        assetLoader: (String _) async => '',
        pumpInterval: const Duration(milliseconds: 5),
        handlerTimeout: const Duration(seconds: 5),
        networkEnabled: () => true,
        fetcher: (Map<String, dynamic> spec) async =>
            HttpFetchResult(ok: true, status: 200, body: '{}'),
      );

      await runtime.invoke(_plugin('alpha'), 'render');

      // One intent was outstanding at a time, and the driver only ever asked
      // for the tail it had not seen (offsets 0 then 1), never the whole array.
      expect(sandbox.reads, <int>[0, 1], reason: 'intents were re-serialized');
      final wire = sandbox.serialized.join('');
      expect('BODY_ONE'.allMatches(wire).length, 1);
      expect('BODY_LAST'.allMatches(wire).length, 1);
    });

    test('a gateway error still settles the handler', () async {
      final sandbox = _Sandbox(<Map<String, dynamic>>[_fetch('net_first', 'BODY_ONE')]);
      final runtime = PluginRuntime(
        runtimeFactory: () => sandbox,
        assetLoader: (String _) async => '',
        pumpInterval: const Duration(seconds: 30),
        handlerTimeout: const Duration(seconds: 5),
        networkEnabled: () => true,
        fetcher: (Map<String, dynamic> spec) async =>
            HttpFetchResult.error('host not allowed'),
      );

      final result = await runtime.invoke(_plugin('alpha'), 'render');
      expect(result.error, isNull);
      expect(sandbox.done, isTrue);
    });
  });

  group('invoke single-flight', () {
    late AppState state;
    late _CountingRuntime runtime;

    Future<AppState> boot(Completer<void>? gate) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      runtime = _CountingRuntime(gate);
      final booted = AppState(
        storage: StorageService(key: 'single_flight_test'),
        pluginRuntime: runtime,
      );
      await booted.load();
      await booted.installPlugin(_plugin('alpha'));
      return booted;
    }

    test('identical concurrent invokes run the handler once', () async {
      final gate = Completer<void>();
      state = await boot(gate);

      final first = state.invokePlugin('alpha', 'render', <String, dynamic>{'month': '2026-12'});
      final second = state.invokePlugin('alpha', 'render', <String, dynamic>{'month': '2026-12'});
      expect(identical(first, second), isTrue);

      gate.complete();
      await Future.wait(<Future<PluginInvokeResult>>[first, second]);
      expect(runtime.runs, 1);
      state.dispose();
    });

    test('a different payload is a separate run, and a finished one may rerun', () async {
      state = await boot(null);

      await state.invokePlugin('alpha', 'render', <String, dynamic>{'month': '2026-12'});
      await state.invokePlugin('alpha', 'render', <String, dynamic>{'month': '2026-11'});
      await state.invokePlugin('alpha', 'render', <String, dynamic>{'month': '2026-12'});
      expect(runtime.runs, 3);
      expect(runtime.calls.length, 3);
      state.dispose();
    });

    test('disabled and unknown plugins never reach the runtime', () async {
      state = await boot(null);

      final unknown = await state.invokePlugin('missing', 'render');
      expect(unknown.data, isNull);
      expect(runtime.runs, 0);

      final off = _plugin('beta').copyWith(enabled: false);
      await state.installPlugin(off);
      final result = await state.invokePlugin('beta', 'render');
      expect(result.data, isNull);
      expect(runtime.runs, 0);
      state.dispose();
    });

    test('a plugin that goes away gives up its QuickJS context', () async {
      state = await boot(null);
      // Installing replaces the code, so the host starts from a clean context.
      expect(runtime.forgotten, <String>['alpha']);

      await state.togglePlugin('alpha'); // off
      expect(runtime.forgotten.length, 2, reason: 'disabling frees the context');
      expect(runtime.forgotten.last, 'alpha');

      await state.togglePlugin('alpha'); // on again — nothing to free
      expect(runtime.forgotten.length, 2);

      final record = state.plugins.firstWhere((p) => p.manifest.id == 'alpha');
      await state.uninstallPlugin(record);
      expect(runtime.forgotten.length, 3, reason: 'uninstalling frees the context');
      state.dispose();
    });
  });

  // The widget test must build its AppState in setUp: AppState.load() reads the
  // bridge assets through rootBundle, which never completes inside the
  // fake-async zone a testWidgets body runs in.
  group('PluginInvokeBuilder', () {
    late AppState shown;
    late _CountingRuntime counted;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      counted = _CountingRuntime(null);
      shown = AppState(
        storage: StorageService(key: 'invoke_builder_test'),
        pluginRuntime: counted,
      );
      await shown.load();
      await shown.installPlugin(_plugin('alpha'));
    });

    Widget app(String token) => ChangeNotifierProvider<AppState>.value(
          value: shown,
          child: MaterialApp(
            home: Scaffold(
              body: PluginInvokeBuilder(
                pluginId: 'alpha',
                handler: 'render',
                token: token,
                builder: (context, data) => Text(
                  '${data['runs']}',
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
          ),
        );

    testWidgets('rebuilding the screen does not re-run the handler', (tester) async {
      await tester.pumpWidget(app('fixed'));
      await tester.pumpAndSettle();
      expect(counted.runs, 1);

      // Gateway and job traffic notifies, so an ancestor that watches AppState
      // rebuilds. That must not queue another handler run.
      await shown.installPlugin(_plugin('gamma'));
      await shown.installPlugin(_plugin('delta'));
      await tester.pumpAndSettle();

      expect(counted.runs, 1);
      expect(find.text('1'), findsOneWidget);

      // Only an input change refreshes, and only once.
      await tester.pumpWidget(app('changed'));
      await tester.pumpAndSettle();
      expect(counted.runs, 2);
    });
  });
}
