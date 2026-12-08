import 'dart:async';
import 'dart:convert';

import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Regression for the "one plugin can stall every other plugin" limit.
///
/// PluginRuntime used to own a single shared JavascriptRuntime: every handler
/// was evaluated into the SAME global context, so the host had to run one
/// handler at a time. A plugin waiting on a slow request therefore blocked every
/// other plugin's page behind it. Each plugin now owns its own context, and the
/// driver state (intent cursor, wake waiters, serialization lock) lives with it.
///
/// This fake models one QuickJS context faithfully: globals written by an
/// evaluate() are what the next read sees, and nothing is shared with another
/// instance — which is exactly the isolation the runtime is expected to buy.
class _Context extends FlutterJsPlatformEmpty {
  _Context() : serial = ++_made;

  static int _made = 0;

  /// Every context ever built, in creation order. Cleared between tests.
  static final List<_Context> created = <_Context>[];

  /// Disambiguates a rebuilt context from the one it replaced.
  final int serial;

  /// Plugin id whose bundle was last evaluated here.
  String? pluginId;

  /// Bundles evaluated, i.e. handler runs that entered this context.
  int runs = 0;

  /// Runs currently occupying the context, and the high-water mark. Two runs of
  /// one plugin must never overlap; the old shared runtime relied on that.
  int activeRuns = 0;
  int maxActiveRuns = 0;

  /// Promise settlements the host injected.
  int settles = 0;

  bool settled = false;
  bool disposed = false;

  /// requestId of the netFetch intent the current run reports. Cleared once the
  /// driver has read it, so the tail cursor never re-emits it.
  String? _pendingRequest;

  /// The request id this context's [run]-th handler issues.
  String request(int run) => 'req_${pluginId}_x$serial.$run';

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    if (disposed) throw StateError('evaluate on a freed context');

    final idMatch = RegExp(r'var __TODO_PLUGIN_ID__ = "(.*?)";').firstMatch(code);
    if (idMatch != null) {
      pluginId = idMatch.group(1);
      runs += 1;
      activeRuns += 1;
      if (activeRuns > maxActiveRuns) maxActiveRuns = activeRuns;
      settled = false;
      _pendingRequest = request(runs);
      return JsEvalResult('', null);
    }

    if (code.contains('JSON.stringify(__TODO_ASYNC_STATE__)')) {
      return JsEvalResult(
        jsonEncode(<String, dynamic>{
          'done': settled,
          'value': settled
              ? <String, dynamic>{'pluginId': pluginId, 'run': runs}
              : null,
          'error': null,
        }),
        null,
      );
    }

    final slice = RegExp(r'__TODO_INTENTS__\.slice\((\d+)\)').firstMatch(code);
    if (slice != null) {
      final from = int.parse(slice.group(1)!);
      final request = from == 0 ? _pendingRequest : null;
      _pendingRequest = null;
      final tail = request == null
          ? const <Map<String, dynamic>>[]
          : <Map<String, dynamic>>[
              <String, dynamic>{
                'op': 'netFetch',
                'args': <String, dynamic>{
                  'requestId': request,
                  'url': 'https://example.com/$request',
                },
              },
            ];
      return JsEvalResult(jsonEncode(tail), null);
    }

    if (code.contains('JSON.stringify(__TODO_INTENTS__)')) {
      return JsEvalResult('[]', null);
    }

    if (code.startsWith('__todoSettle(') || code.startsWith('__todoSettleAll(')) {
      settles += 1;
      settled = true;
      if (activeRuns > 0) activeRuns -= 1;
      return JsEvalResult('', null);
    }

    return JsEvalResult('', null);
  }

  @override
  int executePendingJob() => 0;

  @override
  void dispose() {
    disposed = true;
  }
}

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

/// Runtime whose gateway hands every dispatched request to the test.
class _Harness {
  _Harness({Duration? handlerTimeout, Duration? pumpInterval}) {
    runtime = PluginRuntime(
      assetLoader: (String _) async => '',
      runtimeFactory: () {
        final context = _Context();
        _Context.created.add(context);
        return context;
      },
      networkEnabled: () => true,
      handlerTimeout: handlerTimeout ?? const Duration(seconds: 5),
      pumpInterval: pumpInterval ?? const Duration(milliseconds: 2),
      fetcher: (Map<String, dynamic> spec) {
        final gate = Completer<HttpFetchResult>();
        pending['${spec['requestId']}'] = gate;
        return gate.future;
      },
    );
  }

  late final PluginRuntime runtime;

  /// Requests the host dispatched, keyed by request id, waiting for the test to
  /// deliver the response.
  final Map<String, Completer<HttpFetchResult>> pending =
      <String, Completer<HttpFetchResult>>{};

  /// [pluginId]'s most recent context — the live one, after a forget/rebuild.
  _Context contextFor(String pluginId) =>
      _Context.created.lastWhere((c) => c.pluginId == pluginId);

  /// A context exists before its first bundle is evaluated (the host loads the
  /// bridge assets first), so requests are found by their id, not by context.
  String? _keyFor(String pluginId, int run) {
    String? found;
    for (final key in pending.keys) {
      if (key.contains('req_${pluginId}_x') && key.endsWith('.$run')) found = key;
    }
    return found;
  }

  bool waiting(String pluginId, int run) => _keyFor(pluginId, run) != null;

  void release(String pluginId, int run) {
    pending[_keyFor(pluginId, run)]!.complete(
      HttpFetchResult(ok: true, status: 200, body: '{}'),
    );
  }
}

Future<void> _waitFor(bool Function() condition, String reason) async {
  for (var i = 0; i < 2000; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  throw StateError('timed out waiting: $reason');
}

void main() {
  setUp(() => _Context.created.clear());

  test('each plugin runs on its own QuickJS context', () async {
    final harness = _Harness();

    final alpha = harness.runtime.invoke(_plugin('alpha'), 'render');
    final beta = harness.runtime.invoke(_plugin('beta'), 'render');
    await _waitFor(() => harness.pending.length == 2, 'both requests dispatched');
    harness.release('alpha', 1);
    harness.release('beta', 1);

    final results = await Future.wait(<Future<PluginInvokeResult>>[alpha, beta]);
    expect(results[0].data?['pluginId'], 'alpha');
    expect(results[1].data?['pluginId'], 'beta');
    expect(_Context.created.length, 2, reason: 'one context per plugin');
    expect(_Context.created.map((c) => c.pluginId), <String>['alpha', 'beta']);
    harness.runtime.dispose();
  });

  test('a plugin waiting on the network does not delay another plugin', () async {
    final harness = _Harness();

    final slow = harness.runtime.invoke(_plugin('alpha'), 'render');
    await _waitFor(() => harness.pending.isNotEmpty, 'alpha requested');

    // alpha is still parked on its request; beta must not queue behind it.
    final fast = harness.runtime.invoke(_plugin('beta'), 'render');
    await _waitFor(() => harness.waiting('beta', 1), 'beta requested');
    harness.release('beta', 1);

    final betaResult = await fast.timeout(
      const Duration(seconds: 2),
      onTimeout: () => throw StateError('beta was blocked behind alpha'),
    );
    expect(betaResult.data?['pluginId'], 'beta');
    expect(harness.contextFor('beta').runs, 1);
    expect(harness.contextFor('alpha').runs, 1, reason: 'alpha still holds its own context');

    harness.release('alpha', 1);
    final alphaResult = await slow.timeout(const Duration(seconds: 2));
    expect(alphaResult.data?['pluginId'], 'alpha');
    harness.runtime.dispose();
  });

  test('runs of one plugin still take their context one at a time', () async {
    final harness = _Harness();

    final first = harness.runtime.invoke(_plugin('alpha'), 'render');
    await _waitFor(() => harness.pending.isNotEmpty, 'first run requested');
    final second = harness.runtime.invoke(_plugin('alpha'), 'render');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final context = harness.contextFor('alpha');
    expect(context.runs, 1, reason: 'a queued run must not enter the context early');
    expect(context.maxActiveRuns, 1);

    harness.release('alpha', 1);
    await _waitFor(() => harness.waiting('alpha', 2), 'second run requested');
    expect(context.runs, 2);
    expect(context.maxActiveRuns, 1, reason: 'two runs of one plugin overlapped');
    harness.release('alpha', 2);

    final results = await Future.wait(<Future<PluginInvokeResult>>[first, second]);
    expect(results[0].data?['run'], 1);
    expect(results[1].data?['run'], 2);
    harness.runtime.dispose();
  });

  test('forget frees an idle context and the next run rebuilds it', () async {
    final harness = _Harness();
    final first = harness.runtime.invoke(_plugin('alpha'), 'render');
    await _waitFor(() => harness.pending.isNotEmpty, 'alpha requested');
    harness.release('alpha', 1);
    await first;

    harness.runtime.forget('alpha');
    expect(_Context.created.single.disposed, isTrue);

    final again = harness.runtime.invoke(_plugin('alpha'), 'render');
    await _waitFor(() => harness.pending.length == 2, 'rebuilt run requested');
    expect(_Context.created.length, 2);
    expect(harness.contextFor('alpha').runs, 1, reason: 'a rebuilt context is a fresh one');
    harness.release('alpha', 1);
    expect((await again).data?['pluginId'], 'alpha');
    harness.runtime.dispose();
  });

  test('forget mid-run frees the context only when the run ends', () async {
    final harness = _Harness();
    final running = harness.runtime.invoke(_plugin('alpha'), 'render');
    await _waitFor(() => harness.pending.isNotEmpty, 'alpha requested');

    final context = harness.contextFor('alpha');
    harness.runtime.forget('alpha');
    expect(context.disposed, isFalse, reason: 'the driver is still evaluating into it');

    harness.release('alpha', 1);
    await running;
    expect(context.disposed, isTrue);

    // A later run gets a new context rather than the freed one.
    final next = harness.runtime.invoke(_plugin('alpha'), 'render');
    await _waitFor(() => harness.pending.length == 2, 'next run requested');
    expect(_Context.created.length, 2);
    expect(harness.contextFor('alpha').disposed, isFalse);
    harness.release('alpha', 1);
    await next;
    harness.runtime.dispose();
  });

  test('live contexts stay bounded by kMaxLiveSandboxes', () async {
    final harness = _Harness();
    final ids = <String>[
      for (var i = 0; i < PluginRuntime.kMaxLiveSandboxes + 3; i++) 'plugin.$i'
    ];

    // One plugin at a time, so every earlier context is idle and evictable.
    for (final id in ids) {
      final result = harness.runtime.invoke(_plugin(id), 'render');
      await _waitFor(() => harness.waiting(id, 1), '$id requested');
      harness.release(id, 1);
      expect((await result).data?['pluginId'], id);
    }

    final live = _Context.created.where((c) => !c.disposed).length;
    expect(live, lessThanOrEqualTo(PluginRuntime.kMaxLiveSandboxes),
        reason: 'idle contexts beyond the cap must be freed');
    expect(_Context.created.length, ids.length, reason: 'one context per plugin created');
    harness.runtime.dispose();
  });

  test('a response that lands after its run was abandoned is dropped', () async {
    final harness = _Harness(
      handlerTimeout: const Duration(milliseconds: 40),
      pumpInterval: const Duration(milliseconds: 5),
    );

    final result = await harness.runtime.invoke(_plugin('alpha'), 'render');
    expect(result.error, 'handler timeout');

    final context = harness.contextFor('alpha');
    expect(context.settles, 1, reason: 'the timeout settled the pending promise');

    // The gateway answer arrives late — nobody is waiting for it any more.
    harness.release('alpha', 1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(context.settles, 1, reason: 'a stale result must not be injected');

    // The next run is unaffected by the orphaned response.
    final next = harness.runtime.invoke(_plugin('alpha'), 'render');
    await _waitFor(() => harness.waiting('alpha', 2), 'second run requested');
    harness.release('alpha', 2);
    expect((await next).data?['run'], 2);
    expect(context.settles, 2);
    harness.runtime.dispose();
  });

  test('dispose frees every live context', () async {
    final harness = _Harness();
    final futures = <Future<PluginInvokeResult>>[
      harness.runtime.invoke(_plugin('alpha'), 'render'),
      harness.runtime.invoke(_plugin('beta'), 'render'),
    ];
    await _waitFor(() => harness.pending.length == 2, 'both requested');
    harness.release('alpha', 1);
    harness.release('beta', 1);
    await Future.wait(futures);
    expect(_Context.created.every((c) => !c.disposed), isTrue);

    harness.runtime.dispose();
    expect(_Context.created.every((c) => c.disposed), isTrue);
  });
}
