import 'dart:async';
import 'dart:convert';

/// Executes one step of a job. Supplied by the host (it owns the gateway and
/// the plugin's declared remotes). Returns a result map with at least `ok`
/// and, for retry decisions, an optional numeric `status`.
typedef JobStepRunner = Future<Map<String, dynamic>> Function(
  String pluginId,
  Map<String, dynamic> step,
);

/// Emitted after every step and on completion so the host can surface
/// progress through the notification channel.
typedef JobUpdate = void Function(
  String pluginId,
  Map<String, dynamic> job,
);

/// Background multi-step job runner.
///
/// A plugin starts a job and gets an id immediately; the steps run on the host
/// after the synchronous handler has returned, so a long upload never hits the
/// 30 s handler budget. State is mirrored into the plugin snapshot
/// (`jobs[pluginId][id]`) so the next handler invocation can read it.
///
/// Success is not "HTTP 2xx" only: a step may declare `okWhen` to judge the
/// response envelope (e.g. ima returns HTTP 200 with `{"code":110021}` when it
/// throttles), and `retry.bodyCodes` retries on an envelope code instead of an
/// HTTP status. The resolved envelope code is exposed on every step result.
///
/// Job metadata survives a restart: the host persists [exportState] and feeds
/// it back through [restore], where a job that was still running comes back as
/// `interrupted` and can be continued with [resume].
class JobService {
  JobService({required JobStepRunner runStep, this.onUpdate})
      : _runStep = runStep;

  final JobStepRunner _runStep;
  final JobUpdate? onUpdate;

  static const int maxSteps = 32;

  /// Result keys worth persisting. Step bodies are deliberately dropped: a
  /// response body can be megabytes and may contain user content.
  static const List<String> _persistedResultKeys = <String>[
    'ok',
    'status',
    'code',
    'error',
  ];

  final Map<String, Map<String, Map<String, dynamic>>> _jobs =
      <String, Map<String, Map<String, dynamic>>>{};
  final Set<String> _cancelled = <String>{};

  String _cancelKey(String pluginId, String jobId) => '$pluginId\u0000$jobId';

  Map<String, Map<String, dynamic>> _bucket(String pluginId) =>
      _jobs.putIfAbsent(pluginId, () => <String, Map<String, dynamic>>{});

  Future<Map<String, dynamic>> start(
    String pluginId,
    Map<String, dynamic> spec,
  ) async {
    final steps = _parseSteps(spec);
    if (steps.isEmpty) return <String, dynamic>{'error': 'no steps'};
    if (steps.length > maxSteps) return <String, dynamic>{'error': 'too many steps'};

    final requested = (spec['id'] as String?)?.trim() ?? '';
    final jobId = requested.isNotEmpty
        ? requested
        : 'job_${DateTime.now().microsecondsSinceEpoch}';
    if (_bucket(pluginId).containsKey(jobId)) {
      return <String, dynamic>{'error': 'duplicate job id'};
    }
    final retry = Map<String, dynamic>.from(spec['retry'] as Map? ?? const <String, dynamic>{});
    final job = <String, dynamic>{
      'id': jobId,
      'status': 'running',
      'step': 0,
      'total': steps.length,
      'results': <dynamic>[],
      'error': null,
      // A job may opt out of host notifications (`notify: false`).
      'notify': spec['notify'] as bool? ?? true,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    _bucket(pluginId)[jobId] = job;
    unawaited(_run(pluginId, job, steps, retry));
    return <String, dynamic>{'id': jobId, 'total': steps.length};
  }

  /// Continues a job that is not running: the plugin re-supplies the step
  /// specs (the host never persists them, they may carry headers and bodies)
  /// and the chain resumes after the steps that already succeeded. The step
  /// that failed is re-run, and so is a step that was still in flight when the
  /// app died (it left no result).
  Future<Map<String, dynamic>> resume(
    String pluginId,
    String jobId,
    Map<String, dynamic> spec,
  ) async {
    final job = _bucket(pluginId)[jobId];
    if (job == null) return <String, dynamic>{'error': 'unknown job id'};
    final status = '${job['status']}';
    if (status == 'running') return <String, dynamic>{'error': 'job is running'};
    if (status == 'done') return <String, dynamic>{'error': 'job already finished'};

    final steps = _parseSteps(spec);
    if (steps.length > maxSteps) return <String, dynamic>{'error': 'too many steps'};
    final results = job['results'] as List;
    final last = results.isEmpty ? null : results.last;
    if (last is Map && last['ok'] != true) results.removeLast();
    final completed = results.length;
    if (steps.length <= completed) {
      return <String, dynamic>{'error': 'step count mismatch'};
    }

    final retry = Map<String, dynamic>.from(spec['retry'] as Map? ?? const <String, dynamic>{});
    _cancelled.remove(_cancelKey(pluginId, jobId));
    job['status'] = 'running';
    job['error'] = null;
    job['total'] = steps.length;
    if (spec['notify'] is bool) job['notify'] = spec['notify'];
    _touch(pluginId, job);
    unawaited(_run(pluginId, job, steps, retry, startAt: completed));
    return <String, dynamic>{'id': jobId, 'total': steps.length, 'resumeFrom': completed};
  }

  static List<Map<String, dynamic>> _parseSteps(Map<String, dynamic> spec) =>
      (spec['steps'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  Future<void> _run(
    String pluginId,
    Map<String, dynamic> job,
    List<Map<String, dynamic>> steps,
    Map<String, dynamic> retry, {
    int startAt = 0,
  }) async {
    final jobId = job['id'] as String;
    for (var i = startAt; i < steps.length; i++) {
      if (_isCancelled(pluginId, jobId)) {
        _finish(pluginId, job, 'cancelled');
        return;
      }
      job['step'] = i;
      _touch(pluginId, job);

      final result = await _runWithRetry(pluginId, jobId, steps[i], retry);
      if (_isCancelled(pluginId, jobId)) {
        _finish(pluginId, job, 'cancelled');
        return;
      }
      (job['results'] as List).add(result);
      _touch(pluginId, job);
      if (result['ok'] != true) {
        _finish(pluginId, job, 'error', result['error']?.toString());
        return;
      }
    }
    _finish(pluginId, job, 'done');
  }

  /// Runs one step, retrying while the failure is retryable and the attempt
  /// budget allows. Returns the final (envelope-judged) result.
  Future<Map<String, dynamic>> _runWithRetry(
    String pluginId,
    String jobId,
    Map<String, dynamic> step,
    Map<String, dynamic> retry,
  ) async {
    final maxRetry = (retry['max'] as num?)?.toInt() ?? 0;
    final backoff = Duration(
      milliseconds: (retry['backoffMs'] as num?)?.toInt() ?? 0,
    );
    var attempt = 0;
    while (true) {
      final result = _judge(step, await _invokeStep(pluginId, step), retry);
      final done = result['ok'] == true ||
          attempt >= maxRetry ||
          !_isRetryable(result, retry) ||
          _isCancelled(pluginId, jobId);
      if (done) return result;
      attempt++;
      if (backoff > Duration.zero) {
        await Future<void>.delayed(backoff);
      }
    }
  }

  Future<Map<String, dynamic>> _invokeStep(
    String pluginId,
    Map<String, dynamic> step,
  ) async {
    try {
      return await _runStep(pluginId, step);
    } catch (e) {
      return <String, dynamic>{'ok': false, 'error': '$e'};
    }
  }

  /// Applies the step's envelope verdict to a raw runner result.
  ///
  /// * `okWhen: { path, equals }` — the step only succeeds when the value at
  ///   the dotted `path` inside the decoded JSON body equals `equals`. Without
  ///   `equals` the path must simply resolve to a non-null value.
  /// * `retry.bodyPath` (default `code`) resolves the envelope code that is
  ///   exposed as `code` on the result and matched against `retry.bodyCodes`.
  static Map<String, dynamic> _judge(
    Map<String, dynamic> step,
    Map<String, dynamic> result,
    Map<String, dynamic> retry,
  ) {
    final body = _decodeBody(result['body']);
    var ok = result['ok'] == true;
    final okWhen = step['okWhen'];
    if (ok && okWhen is Map) {
      final path = okWhen['path'];
      if (path is String && path.isNotEmpty) {
        final actual = readPath(body, path);
        ok = okWhen.containsKey('equals')
            ? _valuesEqual(actual, okWhen['equals'])
            : actual != null;
      }
    }
    final raw = readPath(body, (retry['bodyPath'] as String?) ?? 'code');
    return <String, dynamic>{
      ...result,
      'ok': ok,
      if (raw is num) 'code': raw.toInt(),
    };
  }

  static bool _isRetryable(
    Map<String, dynamic> result,
    Map<String, dynamic> retry,
  ) {
    final status = (result['status'] as num?)?.toInt();
    final code = (result['code'] as num?)?.toInt();
    final statusCodes = _intSet(retry['codes']);
    final bodyCodes = _intSet(retry['bodyCodes']);
    return (status != null && statusCodes.contains(status)) ||
        (code != null && bodyCodes.contains(code));
  }

  static Set<int> _intSet(Object? raw) => (raw as List? ?? const <dynamic>[])
      .whereType<num>()
      .map((e) => e.toInt())
      .toSet();

  /// Decodes a step body into JSON, tolerating a body that is already decoded.
  static Object? _decodeBody(Object? body) {
    if (body is Map || body is List) return body;
    if (body is! String || body.isEmpty) return null;
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// Resolves a dotted path (`data.code`, `list.0.id`) inside decoded JSON.
  static Object? readPath(Object? node, String path) {
    if (path.isEmpty) return node;
    var current = node;
    for (final segment in path.split('.')) {
      if (current is Map) {
        current = current[segment];
      } else if (current is List) {
        final index = int.tryParse(segment);
        current = index != null && index >= 0 && index < current.length
            ? current[index]
            : null;
      } else {
        return null;
      }
      if (current == null) return null;
    }
    return current;
  }

  static bool _valuesEqual(Object? a, Object? b) {
    if (a is num && b is num) return a.toDouble() == b.toDouble();
    return a == b;
  }

  bool _isCancelled(String pluginId, String jobId) =>
      _cancelled.contains(_cancelKey(pluginId, jobId));

  void _touch(String pluginId, Map<String, dynamic> job) {
    job['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    onUpdate?.call(pluginId, _copy(job));
  }

  /// Terminal transition. Emits an update so the host persists the final
  /// state and can surface the completion notification.
  void _finish(
    String pluginId,
    Map<String, dynamic> job,
    String status, [
    String? error,
  ]) {
    job['status'] = status;
    if (error != null) job['error'] = error;
    _touch(pluginId, job);
  }

  /// Serializable job metadata, keyed by plugin id then job id.
  ///
  /// Step specs are never persisted (they may carry headers, bodies and file
  /// handles) and result bodies are dropped, so the document stays small and
  /// holds no user payload.
  Map<String, dynamic> exportState() => <String, dynamic>{
        for (final entry in _jobs.entries)
          entry.key: <String, dynamic>{
            for (final job in entry.value.entries)
              job.key: _persistable(job.value),
          },
      };

  static Map<String, dynamic> _persistable(Map<String, dynamic> job) =>
      <String, dynamic>{
        'id': job['id'],
        'status': job['status'],
        'step': job['step'],
        'total': job['total'],
        'error': job['error'],
        'notify': job['notify'] ?? true,
        'updatedAt': job['updatedAt'],
        'results': <Map<String, dynamic>>[
          for (final result in (job['results'] as List))
            if (result is Map) _persistableResult(Map<String, dynamic>.from(result)),
        ],
      };

  static Map<String, dynamic> _persistableResult(Map<String, dynamic> result) =>
      <String, dynamic>{
        for (final key in _persistedResultKeys)
          if (result[key] != null) key: result[key],
      };

  /// Rebuilds job state from a persisted document. A job that was still
  /// running when the app died comes back as `interrupted`: its completed
  /// results are kept and the plugin can continue it with [resume].
  void restore(Map<String, dynamic> raw) {
    _jobs.clear();
    _cancelled.clear();
    raw.forEach((pluginId, bucket) {
      if (bucket is! Map) return;
      final restored = <String, Map<String, dynamic>>{};
      bucket.forEach((jobId, job) {
        if (job is! Map) return;
        final entry = Map<String, dynamic>.from(job);
        entry['id'] = '${entry['id'] ?? jobId}';
        entry['status'] = '${entry['status']}' == 'running'
            ? 'interrupted'
            : '${entry['status']}';
        entry['step'] = (entry['step'] as num?)?.toInt() ?? 0;
        entry['total'] = (entry['total'] as num?)?.toInt() ?? 0;
        entry['updatedAt'] = (entry['updatedAt'] as num?)?.toInt() ?? 0;
        entry['results'] = (entry['results'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        restored['$jobId'] = entry;
      });
      if (restored.isNotEmpty) _jobs[pluginId] = restored;
    });
  }

  Map<String, dynamic> _copy(Map<String, dynamic> job) => <String, dynamic>{
        ...job,
        'results': [
          for (final r in (job['results'] as List)) Map<String, dynamic>.from(r as Map),
        ],
      };

  Map<String, dynamic>? status(String pluginId, String jobId) {
    final job = _bucket(pluginId)[jobId];
    return job == null ? null : _copy(job);
  }

  List<Map<String, dynamic>> list(String pluginId) => _bucket(pluginId)
      .values
      .map(_copy)
      .toList()
    ..sort((a, b) => (b['updatedAt'] as int).compareTo(a['updatedAt'] as int));

  bool cancel(String pluginId, String jobId) {
    final job = _bucket(pluginId)[jobId];
    if (job == null) return false;
    if (job['status'] != 'running') return false;
    _cancelled.add(_cancelKey(pluginId, jobId));
    return true;
  }

  /// Drops finished jobs older than [maxAge] so a chatty plugin cannot grow
  /// the snapshot without bound.
  void prune({Duration maxAge = const Duration(hours: 1)}) {
    final cutoff = DateTime.now().subtract(maxAge).millisecondsSinceEpoch;
    for (final bucket in _jobs.values) {
      bucket.removeWhere((_, job) =>
          job['status'] != 'running' && (job['updatedAt'] as int) < cutoff);
    }
  }
}
