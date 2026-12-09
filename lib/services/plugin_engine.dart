import 'dart:async';
import 'dart:isolate';

import 'package:flutter_js/flutter_js.dart';

/// Default wall-clock budget for one synchronous step of plugin JavaScript.
///
/// A step is a single `evaluate` or microtask pump. QuickJS interprets a whole
/// statement in one native call, so a handler stuck in a *synchronous* loop
/// never returns from it and can only be stopped from outside — see
/// [IsolatePluginEngine]. Ten seconds is far above any legitimate single
/// evaluation, and the overall run stays bounded by the runtime's own handler
/// timeout.
const Duration kEngineCpuBudget = Duration(seconds: 10);

/// How long the supervisor waits for a worker isolate to report that its
/// QuickJS engine exists before it gives up on that engine.
const Duration kEngineStartupBudget = Duration(seconds: 5);

/// The QuickJS engine behind a plugin sandbox.
///
/// This is the execution seam the runtime drives. Because the runtime only ever
/// awaits, the same async driver runs against a real host isolate
/// ([IsolatePluginEngine], the production default) or against an in-process
/// engine ([InProcessPluginEngine], used by tests that inject a fake
/// `runtimeFactory` and need to observe it directly).
abstract class PluginEngine {
  /// Evaluates [code] and completes with its stringified value.
  ///
  /// Throws [PluginEngineDeadException] when the engine stopped before the call
  /// finished or was already gone; callers must not retry on a dead engine.
  Future<String?> evaluate(String code);

  /// Runs QuickJS' ready Promise jobs (the microtask queue) once.
  Future<void> pump();

  /// Frees the engine and everything it owns. Never throws.
  Future<void> dispose();
}

/// Thrown when a plugin's engine is gone, either because it was killed for
/// overrunning its CPU budget or because its isolate stopped.
///
/// The message is host-authored and safe to surface verbatim as a plugin error.
class PluginEngineDeadException implements Exception {
  const PluginEngineDeadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Drives a [JavascriptRuntime] on the calling isolate.
///
/// Only used through `PluginRuntime(runtimeFactory: ...)`, i.e. by tests with a
/// fake context that want to see the exact scripts the host injects. It
/// deliberately has no CPU budget: a fake cannot block, and the real enforcement
/// lives in [IsolatePluginEngine].
class InProcessPluginEngine implements PluginEngine {
  InProcessPluginEngine(this._runtime);

  final JavascriptRuntime _runtime;
  bool _disposed = false;

  @override
  Future<String?> evaluate(String code) async {
    _checkAlive();
    return _runtime.evaluate(code).stringResult;
  }

  @override
  Future<void> pump() async {
    _checkAlive();
    _runtime.executePendingJob();
  }

  void _checkAlive() {
    if (_disposed) throw const PluginEngineDeadException('engine disposed');
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      _runtime.dispose();
    } catch (_) {
      // Teardown must not break the host: a leaked heap is a memory regression,
      // never a safety one.
    }
  }
}

/// One QuickJS engine living on its own host isolate.
///
/// Two things change once plugin scripts leave the UI isolate:
///
/// * A synchronous `while (true)` loop no longer freezes the app. The handler
///   burns CPU on *its* thread while the UI keeps painting.
/// * The overrun becomes killable. flutter_js' `QuickJsRuntime2.timeout` cannot
///   help here — its interrupt callback is a Dart callback, and the worker
///   isolate cannot run Dart while it is inside the synchronous FFI call that
///   started the loop. So the supervisor times the request out on this side and
///   kills the worker.
///
/// A killed engine is terminal: every in-flight and later call fails with
/// [PluginEngineDeadException] and the owner must build a fresh engine.
///
/// Cost of the kill: `Isolate.kill` is only delivered at a safepoint, so a
/// worker spinning inside a native QuickJS call keeps its thread until that
/// call finally returns — for a truly endless loop, until the process exits.
/// The app itself stays responsive, every other plugin keeps running, and the
/// offending plugin gets a clean isolate on its next handler call.
class IsolatePluginEngine implements PluginEngine {
  IsolatePluginEngine({
    this.budget = kEngineCpuBudget,
    this.stackSize = 1024 * 1024,
  });

  /// Maximum time one engine step may take before the worker is killed.
  final Duration budget;

  /// QuickJS stack size handed to the engine inside the worker.
  final int stackSize;

  static const String opEvaluate = 'evaluate';
  static const String opPump = 'pump';
  static const String opShutdown = 'shutdown';

  final Map<int, Completer<String?>> _pending = <int, Completer<String?>>{};

  ReceivePort? _replies;
  ReceivePort? _errors;
  Isolate? _isolate;
  SendPort? _worker;
  Future<void>? _starting;
  bool _dead = false;
  int _seq = 0;

  @override
  Future<String?> evaluate(String code) =>
      _step(<Object?>[_seq++, opEvaluate, code]);

  @override
  Future<void> pump() async {
    await _step(<Object?>[_seq++, opPump, null]);
  }

  /// Sends one request and waits for its reply, killing the worker if the reply
  /// does not arrive within [budget] — the preemption a blocking plugin cannot
  /// give us from the inside.
  Future<String?> _step(List<Object?> request) async {
    final id = request[0] as int;
    final completer = Completer<String?>();
    try {
      // Registered only once the worker is up: a completer nobody waits on would
      // turn the teardown below into an unhandled async error.
      await _ensureUp();
      _pending[id] = completer;
      _worker!.send(request);
      return await completer.future
          .timeout(budget, onTimeout: () => throw TimeoutException(null, budget));
    } on TimeoutException {
      _pending.remove(id);
      final error = PluginEngineDeadException(
        'handler killed: exceeded ${budget.inMilliseconds}ms of JavaScript '
        'CPU time',
      );
      await _kill(error.message);
      throw error;
    } catch (error) {
      _pending.remove(id);
      if (error is PluginEngineDeadException) rethrow;
      await _kill('plugin engine stopped: $error');
      throw const PluginEngineDeadException('plugin engine stopped');
    }
  }

  /// Spawns the worker once and waits until its QuickJS engine exists, so the
  /// first `evaluate` can never race ahead of engine creation.
  Future<void> _ensureUp() async {
    if (_worker != null && !_dead) return;
    if (_dead) throw const PluginEngineDeadException('plugin engine stopped');
    final starting = _starting ??= _start();
    await starting;
    if (_dead) throw const PluginEngineDeadException('plugin engine stopped');
  }

  Future<void> _start() async {
    // Two ports: the handshake port is closed as soon as the worker's command
    // port arrives, so replies need their own permanent one.
    final ready = ReceivePort();
    final replies = _replies = ReceivePort();
    replies.listen(_onReply);
    final errors = _errors = ReceivePort();
    // A worker that throws on its own takes its engine with it: the supervisor
    // has to treat that as a death, or every handler waiting on it would hang.
    errors.listen((Object? event) {
      unawaited(_kill('plugin isolate stopped: $event'));
    });
    try {
      _isolate = await Isolate.spawn(
        _runWorker,
        <Object?>[ready.sendPort, replies.sendPort, stackSize],
        debugName: 'todo-plugin-engine',
        onError: errors.sendPort,
      );
      final port = await ready.first.timeout(
        kEngineStartupBudget,
        onTimeout: () => throw TimeoutException(null),
      );
      _worker = port as SendPort;
    } catch (error) {
      await _kill('plugin engine could not start: $error');
      rethrow;
    } finally {
      ready.close();
    }
  }

  void _onReply(Object? message) {
    if (message is! List || message.length < 3) return;
    final completer = _pending.remove(message[0]);
    if (completer == null || completer.isCompleted) return;
    final error = message[2];
    if (error != null) {
      completer.completeError(PluginEngineDeadException('$error'));
      return;
    }
    completer.complete(message[1] as String?);
  }

  /// Marks this engine unusable, fails everyone waiting on it and stops the
  /// worker. Safe to call more than once.
  Future<void> _kill(String reason) async {
    if (_dead) return;
    _dead = true;
    _worker = null;
    final waiters = List<Completer<String?>>.of(_pending.values);
    _pending.clear();
    for (final completer in waiters) {
      if (!completer.isCompleted) {
        completer.completeError(PluginEngineDeadException(reason));
      }
    }
    final isolate = _isolate;
    _isolate = null;
    _replies?.close();
    _replies = null;
    _errors?.close();
    _errors = null;
    isolate?.kill(priority: Isolate.immediate);
  }

  @override
  Future<void> dispose() async {
    final worker = _worker;
    if (worker != null) {
      try {
        // Ask nicely first: this is the only path that frees the QuickJS heap
        // the worker owns. A killed runaway never gets here.
        worker.send(<Object?>[-1, opShutdown, null]);
      } catch (_) {
        // Already unreachable; the teardown below still reclaims the isolate.
      }
    }
    await _kill('engine disposed');
  }
}

/// Worker entry point: builds the sandbox engine and serves requests until the
/// supervisor stops it.
///
/// Top-level and closing over nothing, so it survives the trip into a new
/// isolate. `xhr: false` is THE security boundary and is re-asserted here: a
/// QuickJS instance created off the UI isolate must not gain a native fetch
/// polyfill any more than one created on it.
void _runWorker(List<Object?> boot) {
  final handshake = boot[0] as SendPort;
  final replyTo = boot[1] as SendPort;
  final stackSize = boot[2] as int;
  final runtime = getJavascriptRuntime(
    xhr: false,
    extraArgs: <String, dynamic>{'stackSize': stackSize},
  );
  final commands = ReceivePort();
  handshake.send(commands.sendPort);
  commands.listen((Object? message) {
    if (message is! List || message.length < 2) return;
    final id = message[0];
    final op = message[1];
    if (op == IsolatePluginEngine.opShutdown) {
      replyTo.send(<Object?>[id, null, null]);
      commands.close();
      runtime.dispose();
      return;
    }
    try {
      if (op == IsolatePluginEngine.opPump) {
        runtime.executePendingJob();
        replyTo.send(<Object?>[id, null, null]);
        return;
      }
      final result = runtime.evaluate('${message[2]}');
      replyTo.send(<Object?>[id, result.stringResult, null]);
    } catch (error) {
      replyTo.send(<Object?>[id, null, 'engine worker failed: $error']);
    }
  });
}
