import 'dart:async';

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
class JobService {
  JobService({required JobStepRunner runStep, this.onUpdate})
      : _runStep = runStep;

  final JobStepRunner _runStep;
  final JobUpdate? onUpdate;

  static const int maxSteps = 32;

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
    final steps = (spec['steps'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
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
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    _bucket(pluginId)[jobId] = job;
    unawaited(_run(pluginId, job, steps, retry));
    return <String, dynamic>{'id': jobId, 'total': steps.length};
  }

  Future<void> _run(
    String pluginId,
    Map<String, dynamic> job,
    List<Map<String, dynamic>> steps,
    Map<String, dynamic> retry,
  ) async {
    final maxRetry = (retry['max'] as num?)?.toInt() ?? 0;
    final retryCodes = (retry['codes'] as List? ?? const <dynamic>[])
        .map((e) => (e as num).toInt())
        .toSet();
    final backoff = Duration(
      milliseconds: (retry['backoffMs'] as num?)?.toInt() ?? 0,
    );

    for (var i = 0; i < steps.length; i++) {
      if (_isCancelled(pluginId, job['id'] as String)) {
        _finish(job, 'cancelled');
        return;
      }
      job['step'] = i;
      _touch(pluginId, job);

      var attempt = 0;
      Map<String, dynamic> result;
      while (true) {
        try {
          result = await _runStep(pluginId, steps[i]);
        } catch (e) {
          result = <String, dynamic>{'ok': false, 'error': '$e'};
        }
        final ok = result['ok'] == true;
        final code = (result['status'] as num?)?.toInt();
        final retryable = !ok && code != null && retryCodes.contains(code);
        if (ok || !retryable || attempt >= maxRetry) break;
        attempt++;
        if (backoff > Duration.zero) {
          await Future<void>.delayed(backoff);
        }
        if (_isCancelled(pluginId, job['id'] as String)) {
          _finish(job, 'cancelled');
          return;
        }
      }

      (job['results'] as List).add(result);
      _touch(pluginId, job);
      if (result['ok'] != true) {
        _finish(job, 'error', result['error']?.toString());
        return;
      }
    }
    _finish(job, 'done');
  }

  bool _isCancelled(String pluginId, String jobId) =>
      _cancelled.contains(_cancelKey(pluginId, jobId));

  void _touch(String pluginId, Map<String, dynamic> job) {
    job['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    onUpdate?.call(pluginId, _copy(job));
  }

  void _finish(Map<String, dynamic> job, String status, [String? error]) {
    job['status'] = status;
    if (error != null) job['error'] = error;
    job['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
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
