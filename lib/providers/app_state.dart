import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/services/http_service.dart';
import 'package:todo/services/job_service.dart';
import 'package:todo/services/oauth_service.dart';
import 'package:todo/services/plugin_file_service.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/plugin_runtime.dart';
import 'package:todo/services/secure_store_service.dart';
import 'package:todo/services/storage_service.dart';
import 'package:uuid/uuid.dart';

/// Built-in smart lists that filter tasks across all user lists.
///
/// [tasks] holds unassigned tasks (tasks that do not belong to any custom
/// list). Smart lists are views, not storage: a task added from a smart list
/// always lands in the unassigned [tasks] bucket with the matching flag.
enum SmartList { myDay, important, planned, tasks }

/// A navigation request emitted when a plugin (or the host) asks to open a
/// smart list, a custom list or a task. The shell listens and pushes the
/// matching page with a right-to-left transition.
class NavTarget {
  const NavTarget(this.kind, this.value);

  /// One of: `smart`, `list`, `task`, `home`, `compose`.
  final String kind;
  final String value;
}

/// A notification surfaced by a plugin (API 3.4 `notify.show`). The shell
/// listens for these and presents them non-modally; nothing is persisted.
class PluginNotification {
  const PluginNotification({
    required this.id,
    required this.title,
    required this.body,
    this.progress,
    this.clear = false,
  });

  final String id;
  final String title;
  final String body;
  final Map<String, dynamic>? progress;

  /// True when the plugin asked to dismiss a previously shown notification.
  final bool clear;
}

/// Single source of truth for tasks, lists, preferences and plugin state.
class AppState extends ChangeNotifier {
  AppState({
    StorageService? storage,
    StorageService? jobStorage,
    PluginManager? pluginManager,
    OAuthFlow? oauthFlow,
    HttpGateway? httpGateway,
    SecureStoreService? secureStore,
    PluginFileService? fileService,
    JobService? jobService,
    PluginRuntime? pluginRuntime,
  })  : _storage = storage ?? StorageService(),
        _jobStorage = jobStorage ?? StorageService(key: 'todo_jobs'),
        _pluginManager = pluginManager ?? PluginManager(),
        _oauthFlow = oauthFlow ?? OAuthFlow(),
        _httpGateway = httpGateway ?? HttpGateway(),
        _secureStore = secureStore ?? SecureStoreService(),
        _fileService = fileService ?? PluginFileService(),
        _pluginRuntime = pluginRuntime {
    _jobService =
        jobService ?? JobService(runStep: _runJobStep, onUpdate: _onJobUpdate);
    _oauthSub = _oauthFlow.results.listen((_) => _notifyResults());
    _httpSub = _httpGateway.results.listen((_) => _notifyResults());
  }

  /// Coalesced rebuild trigger for gateway/OAuth/job traffic.
  ///
  /// A single plugin handler can finish dozens of requests, and every one of
  /// them used to notify on its own. Plugin screens watch `AppState`, so that
  /// turned into a rebuild per result — and because those screens re-ran their
  /// handler on rebuild, it became an unbounded invoke queue on the serialized
  /// QuickJS runtime. One notify per [_notifyQuietPeriod] keeps the UI live
  /// without the feedback storm.
  static const Duration _notifyQuietPeriod = Duration(milliseconds: 60);
  Timer? _notifyTimer;

  void _notifyResults() {
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(_notifyQuietPeriod, () {
      _notifyTimer = null;
      notifyListeners();
    });
  }

  final StorageService _storage;

  /// Separate document for job metadata. Keeping it out of [persist] avoids a
  /// write race between a long-running job and an ordinary state change.
  final StorageService _jobStorage;
  final PluginManager _pluginManager;
  final Uuid _uuid = const Uuid();

  /// Keystore-backed, write-only secret store. Secrets are never persisted in
  /// app state, never injected into the snapshot and never exported.
  final SecureStoreService _secureStore;
  SecureStoreService get secureStore => _secureStore;

  /// File-handle registry. Bytes stay on disk; plugins only hold ids.
  final PluginFileService _fileService;

  /// Background job runner for multi-step host work.
  late final JobService _jobService;

  /// Secret *names* per plugin, cached so pluginSnapshot() stays synchronous.
  /// Refreshed on load and after every secretsSet/Remove.
  Map<String, List<String>> _secretNames = <String, List<String>>{};

  /// Plugin notifications for the shell to present (never persisted).
  final StreamController<PluginNotification> _notifyController =
      StreamController<PluginNotification>.broadcast();
  Stream<PluginNotification> get notifications => _notifyController.stream;

  /// Native OAuth / deep-link bridge, injectable for tests. Plugins start a
  /// flow via an intent and read the code back from the snapshot.
  final OAuthFlow _oauthFlow;
  OAuthFlow get oauthFlow => _oauthFlow;
  StreamSubscription<OAuthResult>? _oauthSub;

  /// Controlled network gateway for plugin traffic. Injectable for tests and
  /// opened/closed by the `builtin.network` (Network Module) switch.
  final HttpGateway _httpGateway;
  HttpGateway get httpGateway => _httpGateway;
  StreamSubscription<HttpResult>? _httpSub;

  /// Hosts the user has allowed through the Network Module gateway. Persisted
  /// in app storage; an empty list means every HTTPS host is allowed.
  List<String> _httpAllowedHosts = const <String>[];
  List<String> get httpAllowedHosts => List<String>.unmodifiable(_httpAllowedHosts);

  /// Pre-seeded custom list. It is an ordinary list: it can be deleted.
  static const String inboxListId = 'inbox';

  /// Sentinel for tasks that do not belong to any custom list. These tasks
  /// surface in the "Tasks" smart list.
  static const String unassignedListId = '';

  List<Todo> _todos = <Todo>[];
  List<TodoList> _lists = <TodoList>[];
  List<PluginRecord> _plugins = <PluginRecord>[];
  Map<String, int> _sessions = <String, int>{};

  /// Time-span log: what was done between which hours, one entry per span.
  /// Entries: { id, date, category, startAt, endAt, minutes, note, todoId? }.
  List<Map<String, dynamic>> _sessionLog = <Map<String, dynamic>>[];

  /// Per-plugin persistent storage: one isolated JSON document keyed by plugin
  /// id. Uninstalling a plugin deliberately leaves its document in place so a
  /// reinstall recovers the data (localStorage-like semantics). Only the host
  /// stamps the caller id on writes, so a plugin cannot touch another's slot.
  Map<String, Map<String, dynamic>> _pluginStorage = <String, Map<String, dynamic>>{};
  static const int _pluginStorageLimit = 64 * 1024; // fallback cap for built-ins

  /// The Storage Module (a built-in plugin) is the only plugin allowed to run
  /// privileged storage-management intents (read every plugin's usage, change
  /// another plugin's quota, clear another plugin's cache). The host stamps
  /// the caller id on every intent, so the check here cannot be spoofed.
  static const String storageModuleId = 'builtin.storage';

  /// Hard ceiling shared by all *external* (user-installed, non-built-in)
  /// plugins. Built-ins are host functionality and neither occupy a share of
  /// this budget nor appear in the management UI.
  static const int storageTotalLimitBytes = 500 * 1024 * 1024; // 500 MiB

  /// Smallest quota the host will accept for a single external plugin.
  static const int storageMinQuotaBytes = 1024; // 1 KiB

  /// Per-plugin cache document, isolated exactly like [pluginStorage] and
  /// counted as part of "data". Clearing a plugin's cache removes this doc.
  Map<String, Map<String, dynamic>> _pluginCache = <String, Map<String, dynamic>>{};

  /// Manual quota overrides keyed by plugin id. A plugin without an override
  /// uses the equal-share default (total / number of external plugins).
  Map<String, int> _pluginQuotaOverrides = <String, int>{};

  /// Last-invocation timestamp (epoch milliseconds) per plugin id. Feeds the
  /// "last used" sort in the Storage Module management UI.
  Map<String, int> _pluginLastUsed = <String, int>{};

  /// Per-plugin runtime contribution overrides, keyed by plugin id. Each value
  /// is a partial contributions map (quickActions/homeCards/goals/tabs arrays);
  /// only the keys present override the manifest, and an empty array withdraws
  /// that contribution type. Persisted so overrides survive reloads; uninstall
  /// deliberately keeps them so a reinstall restores the same contributions.
  Map<String, Map<String, dynamic>> _pluginContributions = <String, Map<String, dynamic>>{};

  /// Baseline contributions declared by each plugin's `describe()` at load
  /// time. In-memory only: refreshed every launch so a built-in plugin that
  /// ships with a new app version picks up its new declaration. Persisted
  /// [setContributions] overrides take priority over this baseline.
  Map<String, Map<String, dynamic>> _describedContributions = <String, Map<String, dynamic>>{};

  ThemeMode _themeMode = ThemeMode.system;
  Locale _locale = const Locale('zh');

  // Preferences
  bool _confirmBeforeDelete = true;
  bool _weekStartsOnMonday = true;
  bool _showEmptySmartLists = true;
  bool _notificationsEnabled = true;

  bool _loaded = false;

  /// Navigation requests from plugins, consumed by the app shell.
  final StreamController<NavTarget> _navController = StreamController<NavTarget>.broadcast();
  Stream<NavTarget> get navRequests => _navController.stream;
  void requestNavigation(NavTarget target) {
    if (!_navController.isClosed) _navController.add(target);
  }

  PluginRuntime? _pluginRuntime;

  /// Lazily-created bridge runtime. The host injects the snapshot provider and
  /// intent applier so plugins can read state and request writes declaratively.
  PluginRuntime get pluginRuntime => _pluginRuntime ??= PluginRuntime(
        snapshotProvider: pluginSnapshot,
        intentApplier: applyIntent,
        // Every plugin fetch() is driven through this single gateway. The
        // module switch is checked both here (reject immediately when off)
        // and continuously by the runtime driver (abort in-flight work).
        fetcher: _fetchThroughGateway,
        streamer: _streamThroughGateway,
        hostCallHandler: _handleHostCall,
        networkEnabled: () => networkModuleEnabled,
      );

  /// Bridges a JS fetch() spec to the controlled HTTP gateway and maps the
  /// outcome to a Response-like payload for the Promise in the sandbox.
  ///
  /// API 3.4: the spec may carry `bodyEncoding: 'base64'`, `bodyFile` (a file
  /// handle), `responseType: 'text'|'base64'|'file'`, `timeoutMs`,
  /// `maxResponseBytes` and `followRedirects`. Binary bytes are decoded or
  /// written to a temp file on the host; they never enter the JS heap unless
  /// the plugin explicitly asks for base64.
  Future<HttpFetchResult> _fetchThroughGateway(Map<String, dynamic> spec) async {
    final pluginId = '${spec['__pluginId'] ?? ''}';
    final headers = (spec['headers'] as Map?)?.map(
          (key, value) => MapEntry<String, String>('$key', '$value'),
        ) ??
        <String, String>{};

    List<int>? bodyBytes;
    String? bodyFilePath;
    int? bodyLength;
    final bodyFile = spec['bodyFile'] as String?;
    if (bodyFile != null && bodyFile.isNotEmpty) {
      // Stream the handle straight from disk: a large upload never has to be
      // held in memory as base64 (JS side) and then decoded (host side).
      final resolved = await _fileService.resolvePath(pluginId, bodyFile);
      if (resolved == null) {
        return HttpFetchResult.error('file handle unavailable');
      }
      bodyFilePath = resolved.path;
      bodyLength = resolved.length;
    } else if (spec['body'] is String && spec['bodyEncoding'] == 'base64') {
      try {
        bodyBytes = base64Decode(spec['body'] as String);
      } catch (_) {
        return HttpFetchResult.error('invalid base64 body');
      }
    }

    final responseType = '${spec['responseType'] ?? 'text'}';
    final timeoutMs = (spec['timeoutMs'] as num?)?.toInt();
    final maxBytes = (spec['maxResponseBytes'] as num?)?.toInt();
    final follow = spec['followRedirects'] as bool? ?? true;

    final result = await _httpGateway.request(
      requestId: '${spec['requestId']}',
      namespace: pluginId,
      url: '${spec['url']}',
      method: '${spec['method'] ?? 'GET'}',
      headers: headers,
      body: bodyBytes == null ? spec['body'] as String? : null,
      bodyBytes: bodyBytes,
      bodyFilePath: bodyFilePath,
      contentLength: bodyLength,
      timeout: timeoutMs == null
          ? null
          : Duration(milliseconds: timeoutMs.clamp(1, 600000)),
      // Default 8 MiB for binary transfers; the gateway still enforces its own
      // hard ceiling and the host caps the declared value.
      maxResponseBytes: (maxBytes ?? (8 * 1024 * 1024)).clamp(1, 64 * 1024 * 1024),
      followRedirects: follow,
      binary: responseType != 'text',
    );

    if (responseType == 'file' && result.ok && result.bodyBase64 != null) {
      final name = _fileNameFrom(result.headers, result.requestId);
      final handle = await _fileService.temp(pluginId, <String, dynamic>{
        'name': name,
        'data': result.bodyBase64,
      });
      return HttpFetchResult(
        ok: handle['id'] != null,
        status: result.status,
        statusText: result.statusText,
        headers: result.headers,
        fileId: handle['id'] as String?,
        size: handle['size'] as int?,
        encoding: 'file',
        error: handle['error'] as String?,
      );
    }

    return HttpFetchResult(
      ok: result.ok,
      status: result.status,
      statusText: result.statusText,
      body: result.body,
      bodyBase64: result.bodyBase64,
      headers: result.headers,
      error: result.error,
      encoding: responseType == 'text' ? 'text' : 'base64',
      truncated: result.truncated,
    );
  }

  String _fileNameFrom(Map<String, String>? headers, String fallback) {
    final disposition = headers?['content-disposition'] ??
        headers?['Content-Disposition'];
    if (disposition != null) {
      final match = RegExp(r'''filename\*?=(?:UTF-8'')?"?([^";]+)''')
          .firstMatch(disposition);
      if (match != null) return Uri.decodeComponent(match.group(1)!.trim());
    }
    return 'download_$fallback.bin';
  }

  /// Generic host RPC reached from JS via __todoCall. Only methods the host
  /// knows are handled; anything else fails closed. The plugin id is stamped
  /// by PluginRuntime, never supplied by the plugin.
  Future<Map<String, dynamic>> _handleHostCall(
    String method,
    Map<String, dynamic> args,
    String pluginId,
  ) async {
    switch (method) {
      case 'fs.pick':
        return _fileService.pick(pluginId, args);
      case 'fs.read':
        final id = args['id'] as String?;
        if (id == null) return <String, dynamic>{'error': 'missing file id'};
        return _fileService.read(pluginId, id, args);
      case 'fs.temp':
        return _fileService.temp(pluginId, args);
      case 'fs.remove':
        final id = args['id'] as String?;
        if (id == null) return <String, dynamic>{'error': 'missing file id'};
        return <String, dynamic>{'removed': await _fileService.remove(pluginId, id)};
      case 'job.start':
        return _jobService.start(pluginId, args);
      case 'job.resume':
        final id = args['id'] as String?;
        if (id == null) return <String, dynamic>{'error': 'missing job id'};
        return _jobService.resume(pluginId, id, args);
      case 'remote.request':
        return _remoteRequest(pluginId, args);
      default:
        return <String, dynamic>{'error': 'unknown host method: $method'};
    }
  }

  /// Executes a request against a remote declared in the plugin manifest.
  ///
  /// The origin is hard-bound: the final URL is built from the declared origin
  /// and the relative path, so a secret can only ever go to that host. Headers
  /// whose values are secrets are resolved from the keystore on the host; the
  /// JS side never receives them. A `bodyFile` handle is streamed from disk.
  Future<Map<String, dynamic>> _remoteRequest(
    String pluginId,
    Map<String, dynamic> args,
  ) async {
    final remoteId = args['remoteId'] as String?;
    if (remoteId == null) return <String, dynamic>{'ok': false, 'error': 'missing remoteId'};
    final (remote, uri, error) =
        _resolveRemote(pluginId, remoteId, args['path'] as String? ?? '');
    if (remote == null || uri == null) {
      return <String, dynamic>{'ok': false, 'error': error ?? 'unknown remote'};
    }

    final headers = <String, String>{...remote.staticHeaders};
    headers.addAll(await _secureStore.resolve(pluginId, remote.secretHeaders));
    final extra = (args['headers'] as Map?)?.map(
      (key, value) => MapEntry<String, String>('$key', '$value'),
    );
    if (extra != null) headers.addAll(extra);

    final body = args['body'];
    final bodyFile = args['bodyFile'] as String?;
    final file = bodyFile == null || bodyFile.isEmpty
        ? null
        : await _fileService.resolvePath(pluginId, bodyFile);
    if (bodyFile != null && bodyFile.isNotEmpty && file == null) {
      return <String, dynamic>{'ok': false, 'error': 'file handle unavailable'};
    }
    final result = await _httpGateway.request(
      requestId: 'remote_${DateTime.now().microsecondsSinceEpoch}',
      namespace: pluginId,
      url: uri.toString(),
      method: '${args['method'] ?? (body == null && file == null ? 'GET' : 'POST')}',
      headers: headers,
      body: file != null || body == null ? null : (body is String ? body : jsonEncode(body)),
      bodyFilePath: file?.path,
      contentLength: file?.length,
      binary: false,
    );
    return <String, dynamic>{
      'ok': result.ok,
      'status': result.status,
      'statusText': result.statusText,
      'body': result.body,
      'headers': result.headers ?? const <String, String>{},
      if (result.error != null) 'error': result.error,
    };
  }

  /// Resolves a declared remote and its relative path to a bound absolute URI.
  /// Returns `(null, null, reason)` when the remote is unknown, its origin is
  /// invalid, the path is absolute or the built URI escapes the declared origin.
  (PluginRemote?, Uri?, String?) _resolveRemote(
    String pluginId,
    String remoteId,
    String path,
  ) {
    final record = _plugins
        .where((p) => p.manifest.id == pluginId)
        .cast<PluginRecord?>()
        .firstWhere((p) => p != null, orElse: () => null);
    final remote = record?.manifest.remotes
        .where((r) => r.id == remoteId)
        .cast<PluginRemote?>()
        .firstWhere((r) => r != null, orElse: () => null);
    if (remote == null) return (null, null, 'unknown remote');

    final origin = Uri.tryParse(remote.origin);
    if (origin == null || origin.host.isEmpty) {
      return (null, null, 'invalid remote origin');
    }
    if (path.contains('://') || path.startsWith('//')) {
      return (null, null, 'absolute path not allowed');
    }
    final normalizedPath = path.startsWith('/') ? path.substring(1) : path;
    final uri = Uri.parse('${remote.origin.replaceAll(RegExp(r'/+$'), '')}/$normalizedPath');
    if (uri.host != origin.host || uri.scheme != origin.scheme) {
      return (null, null, 'origin mismatch');
    }
    return (remote, uri, null);
  }

  /// One job step. A `request` step goes through a declared remote when
  /// `remote` is set, otherwise a direct (gateway-validated) HTTPS URL.
  Future<Map<String, dynamic>> _runJobStep(
    String pluginId,
    Map<String, dynamic> step,
  ) async {
    final kind = '${step['kind'] ?? 'request'}';
    if (kind == 'request' || kind == 'upload') {
      if (step['remote'] != null) {
        final args = <String, dynamic>{
          'remoteId': step['remote'],
          'path': step['path'] ?? '',
          'method': step['method'],
          'body': step['body'],
          if (step['bodyFile'] != null) 'bodyFile': step['bodyFile'],
        };
        final result = await _remoteRequest(pluginId, args);
        return <String, dynamic>{
          'ok': result['ok'] == true,
          'status': result['status'],
          'body': result['body'],
          if (result['error'] != null) 'error': result['error'],
        };
      }
      final url = step['url'] as String?;
      if (url == null) return <String, dynamic>{'ok': false, 'error': 'missing url'};
      final bodyFile = step['bodyFile'] as String?;
      final file = bodyFile == null || bodyFile.isEmpty
          ? null
          : await _fileService.resolvePath(pluginId, bodyFile);
      if (bodyFile != null && bodyFile.isNotEmpty && file == null) {
        return <String, dynamic>{'ok': false, 'error': 'file handle unavailable'};
      }
      final result = await _httpGateway.request(
        requestId: 'job_${DateTime.now().microsecondsSinceEpoch}',
        namespace: pluginId,
        url: url,
        method: '${step['method'] ?? 'POST'}',
        headers: (step['headers'] as Map?)?.map(
              (key, value) => MapEntry<String, String>('$key', '$value'),
            ) ??
            const <String, String>{},
        body: file != null || step['body'] == null ? null : jsonEncode(step['body']),
        bodyFilePath: file?.path,
        contentLength: file?.length,
      );
      return <String, dynamic>{
        'ok': result.ok,
        'status': result.status,
        'body': result.body,
        if (result.error != null) 'error': result.error,
      };
    }
    return <String, dynamic>{'ok': false, 'error': 'unknown step kind: $kind'};
  }

  void _onJobUpdate(String pluginId, Map<String, dynamic> job) {
    _notifyResults();
    // Keep the persisted document bounded and in step with the runner.
    _jobService.prune();
    unawaited(_persistJobs());
    final status = '${job['status']}';
    if (status != 'done' && status != 'error') return;
    // A job may opt out (`notify: false`) and the user's switch always wins.
    if (job['notify'] == false || !_notificationsEnabled) return;
    final l10n = _l10n;
    _notifyController.add(PluginNotification(
      id: 'job:${job['id']}',
      title: status == 'done' ? l10n.jobCompleteTitle : l10n.jobFailedTitle,
      body: l10n.jobStepsProgress('${job['step']}', '${job['total']}'),
    ));
  }

  /// Writes job metadata to its own document. Never throws: a storage failure
  /// must not break a running job.
  Future<void> _persistJobs() async {
    try {
      await _jobStorage.save(<String, dynamic>{'jobs': _jobService.exportState()});
    } catch (_) {}
  }

  /// Restores persisted job metadata. A job that was still running when the
  /// app died comes back as `interrupted` so the plugin can resume it.
  Future<void> _restoreJobs() async {
    try {
      final data = await _jobStorage.load();
      final jobs = data?['jobs'];
      if (jobs is Map) {
        _jobService.restore(Map<String, dynamic>.from(jobs));
      }
    } catch (_) {
      // Corrupt job metadata must not block startup.
    }
    _jobService.prune();
  }

  /// Bridges a JS net.stream() spec to the controlled gateway's chunk stream.
  Stream<String> _streamThroughGateway(Map<String, dynamic> spec) {
    final headers = (spec['headers'] as Map?)?.map(
          (key, value) => MapEntry<String, String>('$key', '$value'),
        ) ??
        <String, String>{};
    return _httpGateway.stream(
      requestId: '${spec['requestId']}',
      namespace: '${spec['__pluginId'] ?? ''}',
      url: '${spec['url']}',
      method: '${spec['method'] ?? 'GET'}',
      headers: headers,
      body: spec['body'] as String?,
    );
  }

  List<Todo> get todos => List.unmodifiable(_todos);

  /// `(total, done)` over every task. This is the cheap change signal plugin
  /// home cards refresh on: they render exactly these numbers, and re-running a
  /// handler on every rebuild is what stalled the runtime.
  (int, int) get todoTally {
    var done = 0;
    for (final todo in _todos) {
      if (todo.done) done += 1;
    }
    return (_todos.length, done);
  }
  List<TodoList> get lists => List.unmodifiable(_lists);
  List<PluginRecord> get plugins => List.unmodifiable(_plugins);
  List<PluginRecord> get enabledPlugins => _plugins.where((p) => p.enabled).toList();
  List<PluginRecord> get builtinPlugins => _plugins.where((p) => p.builtin).toList();

  /// Returns the override list for a plugin's contribution type, or null when
  /// the plugin has not overridden it. An empty override list is returned as
  /// an empty (non-null) list, which is how a plugin withdraws a contribution.
  List<Map<String, dynamic>>? _contributionOverride(String pluginId, String key) {
    // Persisted setContributions() overrides win; otherwise fall back to the
    // describe() baseline refreshed at load. A key present with an empty list
    // is a deliberate withdrawal and must not fall through to the baseline.
    for (final layer in <Map<String, Map<String, dynamic>>>[
      _pluginContributions,
      _describedContributions,
    ]) {
      final override = layer[pluginId];
      if (override == null || !override.containsKey(key)) continue;
      final value = override[key];
      if (value is! List) return null;
      return value
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return null;
  }

  List<PluginHomeCard> homeCardsFor(PluginRecord record) {
    final override = _contributionOverride(record.manifest.id, 'homeCards');
    return override != null
        ? override.map(PluginHomeCard.fromJson).toList()
        : record.manifest.homeCards;
  }

  /// Generic cards from a plugin, honouring a runtime contribution override.
  List<PluginCard> cardsFor(PluginRecord record) {
    final override = _contributionOverride(record.manifest.id, 'cards');
    return override != null
        ? override.map(PluginCard.fromJson).toList()
        : record.manifest.cards;
  }

  List<PluginAction> quickActionsFor(PluginRecord record) {
    final override = _contributionOverride(record.manifest.id, 'quickActions');
    return override != null
        ? override.map(PluginAction.fromJson).toList()
        : record.manifest.actions;
  }

  List<PluginGoal> goalsFor(PluginRecord record) {
    final override = _contributionOverride(record.manifest.id, 'goals');
    return override != null
        ? override.map(PluginGoal.fromJson).toList()
        : record.manifest.goals;
  }

  /// Host policy caps. A plugin contributes at most one primary tab and two
  /// secondary tabs. These are named host constants, not plugin-controlled
  /// values, so the policy can change without touching the manifest schema.
  static const int maxPrimaryTabsPerPlugin = 1;
  static const int maxSecondaryTabsPerPlugin = 2;

  /// Resolves the effective role of each tab. Old manifests have no `role`:
  /// the first tab is treated as primary, the rest as secondary, which
  /// preserves their meaning while enforcing the caps uniformly.
  PluginTabRole _effectiveRole(PluginTab tab, int index) =>
      tab.role ?? (index == 0 ? PluginTabRole.primary : PluginTabRole.secondary);

  /// Applies the per-plugin tab caps while preserving declaration order.
  List<PluginTab> _enforceTabPolicy(List<PluginTab> tabs) {
    var primaryLeft = maxPrimaryTabsPerPlugin;
    var secondaryLeft = maxSecondaryTabsPerPlugin;
    final kept = <PluginTab>[];
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs[i];
      final role = _effectiveRole(tab, i);
      if (role == PluginTabRole.primary && primaryLeft > 0) {
        kept.add(tab);
        primaryLeft--;
      } else if (role == PluginTabRole.secondary && secondaryLeft > 0) {
        kept.add(tab);
        secondaryLeft--;
      }
    }
    return kept;
  }

  List<PluginTab> tabsFor(PluginRecord record) {
    final override = _contributionOverride(record.manifest.id, 'tabs');
    final tabs = override != null
        ? override.map((e) => PluginTab.fromJson(e, record.manifest.id)).toList()
        : record.manifest.tabs;
    return _enforceTabPolicy(tabs);
  }

  List<PluginSettingsEntry> settingsEntriesFor(PluginRecord record) {
    final override = _contributionOverride(record.manifest.id, 'settingsEntries');
    return override != null
        ? override.map(PluginSettingsEntry.fromJson).toList()
        : record.manifest.settingsEntries;
  }

  /// All Settings-page entries contributed by enabled plugins.
  List<(PluginRecord, PluginSettingsEntry)> get enabledSettingsEntries =>
      <(PluginRecord, PluginSettingsEntry)>[
        for (final record in enabledPlugins)
          for (final entry in settingsEntriesFor(record)) (record, entry),
      ];

  /// Contribution counts for the plugin screen — reflects live overrides, not
  /// just the static manifest, so the UI stays truthful after a plugin changes
  /// its contributions at runtime.
  (int goals, int actions, int cards, int tabs) contributionCounts(PluginRecord record) => (
        goalsFor(record).length,
        quickActionsFor(record).length,
        homeCardsFor(record).length,
        tabsFor(record).length,
      );

  /// All home cards contributed by enabled plugins, paired with their owner.
  List<(PluginRecord, PluginHomeCard)> get enabledHomeCards => <(PluginRecord, PluginHomeCard)>[
        for (final record in enabledPlugins)
          for (final card in homeCardsFor(record)) (record, card),
      ];

  /// All generic cards contributed by enabled plugins, paired with their owner.
  List<(PluginRecord, PluginCard)> get enabledCards => <(PluginRecord, PluginCard)>[
        for (final record in enabledPlugins)
          for (final card in cardsFor(record)) (record, card),
      ];

  /// Generic cards that explicitly opted into the home screen via
  /// `mirrorToHome`. The home list consumes only these; every generic card
  /// still renders in its own plugin tab regardless of this flag.
  List<(PluginRecord, PluginCard)> get enabledHomeMirrorCards => <(PluginRecord, PluginCard)>[
        for (final entry in enabledCards)
          if (entry.$2.mirrorToHome) entry,
      ];

  /// All quick actions contributed by enabled plugins, paired with their owner.
  /// The pull-down tray renders exactly this list, so any plugin can add a
  /// shortcut through the same public contribution point as the built-in.
  List<(PluginRecord, PluginAction)> get enabledQuickActions => <(PluginRecord, PluginAction)>[
        for (final record in enabledPlugins)
          for (final action in quickActionsFor(record)) (record, action),
      ];

  /// The single switch that owns the whole pull-down capability: the built-in
  /// Quick Actions plugin. Third-party action contributions must NOT keep the
  /// tray alive once this plugin is turned off — otherwise disabling it would
  /// appear to do nothing whenever another plugin also contributes actions.
  bool get quickActionsTrayEnabled {
    for (final record in _plugins) {
      if (record.manifest.id == 'builtin.quickActions') return record.enabled;
    }
    return false;
  }

  ThemeMode get themeMode => _themeMode;
  Locale get locale => _locale;
  bool get loaded => _loaded;

  bool get confirmBeforeDelete => _confirmBeforeDelete;
  bool get weekStartsOnMonday => _weekStartsOnMonday;
  bool get showEmptySmartLists => _showEmptySmartLists;
  bool get notificationsEnabled => _notificationsEnabled;

  /// Host capabilities a plugin may probe before it relies on them.
  ///
  /// `secrets` and `files` reflect platform availability (a keystore or picker
  /// plugin that is not registered on this platform turns them off instead of
  /// throwing); `network` and `notifications` reflect the user's switches; the
  /// rest are always provided by the host itself.
  Map<String, bool> capabilities() => <String, bool>{
        'network': networkModuleEnabled,
        'secrets': _secureStore.available,
        'files': _fileService.available,
        'notifications': _notificationsEnabled,
        'jobs': true,
        'crypto': true,
        'binary': true,
      };

  /// Localizations for host-emitted surfaces (job notifications, capability
  /// failures). Falls back to English for an unsupported locale.
  AppLocalizations get _l10n {
    try {
      return lookupAppLocalizations(_locale);
    } catch (_) {
      return lookupAppLocalizations(const Locale('en'));
    }
  }

  List<TodoList> get sortedLists {
    final copy = [..._lists];
    copy.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return copy;
  }

  TodoList? listById(String id) {
    for (final l in _lists) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// Display name for a list id. Unassigned tasks belong to the "Tasks" smart
  /// list, which is localised by callers through [AppLocalizations.smartTasks].
  String listName(String id) => listById(id)?.name ?? id;

  Future<void> load() async {
    // Never let a storage/plugin failure crash startup.
    Map<String, dynamic>? loadedData;
    try {
      loadedData = await _storage.load();
      final data = loadedData;
      if (data != null) {
        _todos = (data['todos'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Todo.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _lists = (data['lists'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => TodoList.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _sessions = Map<String, dynamic>.from(data['sessions'] as Map? ?? const <String, dynamic>{})
            .map((key, value) => MapEntry(key, (value as num?)?.toInt() ?? 0));
        _sessionLog = (data['sessionLog'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _pluginStorage = _decodePluginMap(data['pluginStorage']);
        _pluginCache = _decodePluginMap(data['pluginCache']);
        _pluginQuotaOverrides = _decodeQuotaMap(data['pluginQuotaOverrides']);
        _pluginLastUsed = _decodeLastUsed(data['pluginLastUsed']);
        _pluginContributions = _decodePluginMap(data['pluginContributions']);
        _themeMode = _decodeTheme(data['themeMode'] as String?);
        final language = data['language'] as String? ?? 'zh';
        _locale = Locale(language);

        _confirmBeforeDelete = data['confirmBeforeDelete'] as bool? ?? true;
        _weekStartsOnMonday = data['weekStartsOnMonday'] as bool? ?? true;
        _showEmptySmartLists = data['showEmptySmartLists'] as bool? ?? true;
        _notificationsEnabled = data['notificationsEnabled'] as bool? ?? true;
        final savedHosts = data['httpAllowedHosts'] as List? ?? const <dynamic>[];
        _httpAllowedHosts = List<String>.unmodifiable(savedHosts.whereType<String>());
      }
      // Mirror the persisted allow-list onto the gateway before it is opened.
      _httpGateway.allowedHosts = _httpAllowedHosts;

    } catch (_) {
      // Fall back to empty state if persisted data is corrupt.
    }

    // Seed the Inbox only on first launch. It is an ordinary list: once the
    // user deletes it, it must not silently come back on the next launch.
    if (loadedData == null && !_lists.any((l) => l.id == inboxListId)) {
      _lists = <TodoList>[
        TodoList(id: inboxListId, name: 'Inbox', icon: 'inbox', sortOrder: -1),
        ..._lists,
      ];
    }

    final savedRecords = <PluginRecord>[];
    try {
      final data = await _storage.load();
      savedRecords.addAll((data?['plugins'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginRecord.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {
      // Ignore malformed saved plugin state.
    }

    List<PluginRecord> installed = const <PluginRecord>[];
    List<PluginRecord> builtin = const <PluginRecord>[];
    try {
      installed = await _pluginManager.loadInstalled();
      builtin = await _pluginManager.loadBuiltin();
    } catch (_) {
      // A plugin store failure must not prevent the app from starting.
    }
    // Built-ins are always present; user-installed plugins are appended.
    final all = <PluginRecord>[...builtin, ...installed];
    for (final saved in savedRecords) {
      final index = all.indexWhere((p) => p.manifest.id == saved.manifest.id);
      if (index >= 0) {
        all[index] = all[index].copyWith(enabled: saved.enabled);
      }
    }
    _plugins = all;
    await _secureStore.probe();
    await _refreshSecretNames();
    await _restoreJobs();
    _loaded = true;
    _syncNetworkGateway();
    await _refreshDescribedContributions();
    notifyListeners();
  }

  /// Loads secret names per plugin from the keystore so `secrets.list()` and
  /// the injected `__TODO_SECRETS__` stay accurate without exposing values.
  Future<void> _refreshSecretNames() async {
    final names = <String, List<String>>{};
    for (final record in _plugins) {
      try {
        final set = await _secureStore.names(record.manifest.id);
        if (set.isNotEmpty) names[record.manifest.id] = set.toList()..sort();
      } catch (_) {
        // A keystore failure must not block startup.
      }
    }
    _secretNames = names;
  }

  /// Asks each enabled plugin for its `describe().contributes` and stores it as
  /// the in-memory baseline. This connects the previously dormant
  /// [PluginRuntime.contributions] path: a plugin can declare contributions in
  /// JS instead of (or in addition to) its static manifest. Failures are
  /// isolated per plugin — a broken `describe` never blocks startup. Persisted
  /// setContributions() overrides still take priority over this baseline.
  Future<void> _refreshDescribedContributions() async {
    final described = <String, Map<String, dynamic>>{};
    for (final record in enabledPlugins) {
      try {
        final contributes = await pluginRuntime.contributions(record);
        if (contributes == null) continue;
        final clean = <String, dynamic>{};
        for (final key in _contributionKeys) {
          if (contributes[key] is! List) continue;
          final declared = (contributes[key] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          // describe() decides WHICH entries exist (omitting one withdraws it),
          // while the manifest fills in any field the JS declaration omitted.
          // Built-in describe() blocks historically omit localized titles, so
          // this merge keeps the UI labels intact without forcing a rewrite.
          final manifestEntries = _manifestContributionRows(record.manifest, key);
          clean[key] = declared.map((row) {
            final id = row['id'];
            final base = manifestEntries.firstWhere(
              (m) => m['id'] == id,
              orElse: () => <String, dynamic>{},
            );
            return <String, dynamic>{...base, ...row};
          }).toList();
        }
        if (clean.isNotEmpty) described[record.manifest.id] = clean;
      } catch (_) {
        // A plugin's broken describe() must not crash the app.
      }
    }
    _describedContributions = described;
  }

  /// JSON rows of a contribution type from a manifest, for field backfill.
  static List<Map<String, dynamic>> _manifestContributionRows(
    PluginManifest manifest,
    String key,
  ) {
    final rows = switch (key) {
      'quickActions' => manifest.actions.map((e) => e.toJson()),
      'homeCards' => manifest.homeCards.map((e) => e.toJson()),
      'goals' => manifest.goals.map((e) => e.toJson()),
      'tabs' => manifest.tabs.map((e) => e.toJson()),
      'settingsEntries' => manifest.settingsEntries.map((e) => e.toJson()),
      _ => const <Map<String, dynamic>>[],
    };
    return rows.toList();
  }

  /// Parses a persisted map-of-maps: { pluginId: { key: value } }.
  static Map<String, Map<String, dynamic>> _decodePluginMap(dynamic raw) =>
      (raw as Map? ?? const <String, dynamic>{}).map(
        (key, value) => MapEntry(
          '$key',
          value is Map
              ? Map<String, dynamic>.from(value)
              : <String, dynamic>{},
        ),
      );

  /// Parses { pluginId: intBytes } from persisted storage.
  static Map<String, int> _decodeQuotaMap(dynamic raw) =>
      (raw as Map? ?? const <String, dynamic>{}).map(
        (key, value) => MapEntry('$key', (value as num?)?.toInt() ?? 0),
      );

  /// Parses { pluginId: epochMillis } from persisted storage.
  static Map<String, int> _decodeLastUsed(dynamic raw) =>
      (raw as Map? ?? const <String, dynamic>{}).map(
        (key, value) => MapEntry('$key', (value as num?)?.toInt() ?? 0),
      );

  ThemeMode _decodeTheme(String? value) => switch (value) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> persist() async {
    await _storage.save(<String, dynamic>{
      'todos': _todos.map((t) => t.toJson()).toList(),
      'lists': _lists.map((l) => l.toJson()).toList(),
      'sessions': _sessions,
      'sessionLog': _sessionLog,
      'pluginStorage': _pluginStorage,
      'pluginCache': _pluginCache,
      'pluginQuotaOverrides': _pluginQuotaOverrides,
      'pluginLastUsed': _pluginLastUsed,
      'pluginContributions': _pluginContributions,
      'themeMode': switch (_themeMode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
      'language': _locale.languageCode,
      'confirmBeforeDelete': _confirmBeforeDelete,
      'weekStartsOnMonday': _weekStartsOnMonday,
      'showEmptySmartLists': _showEmptySmartLists,
      'notificationsEnabled': _notificationsEnabled,
      'httpAllowedHosts': _httpAllowedHosts,
      'plugins': _plugins.map((p) => p.toJson()).toList(),
    });
  }

  // ---------------------------------------------------------------------------
  // Preferences
  // ---------------------------------------------------------------------------

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await persist();
  }

  Future<void> setLocale(Locale locale) async {
    _locale = locale;
    notifyListeners();
    await persist();
  }

  Future<void> setConfirmBeforeDelete(bool value) async {
    _confirmBeforeDelete = value;
    notifyListeners();
    await persist();
  }

  Future<void> setWeekStartsOnMonday(bool value) async {
    _weekStartsOnMonday = value;
    notifyListeners();
    await persist();
  }

  Future<void> setShowEmptySmartLists(bool value) async {
    _showEmptySmartLists = value;
    notifyListeners();
    await persist();
  }

  Future<void> setNotificationsEnabled(bool value) async {
    _notificationsEnabled = value;
    notifyListeners();
    await persist();
  }

  // ---------------------------------------------------------------------------
  // Smart lists & list filtering
  // ---------------------------------------------------------------------------

  /// Tasks for a built-in smart list (all smart lists show undone tasks).
  ///
  /// Smart lists are views over the same tasks, not separate buckets. The
  /// "Tasks" list collects unassigned tasks: tasks that belong to no custom
  /// list. A task created from My Day / Important / Planned is still
  /// unassigned, so it shows up both in that smart list and in Tasks.
  List<Todo> todosForSmartList(SmartList list) {
    switch (list) {
      case SmartList.myDay:
        return _todos.where((t) => t.myDay && !t.done).toList()
          ..sort(_defaultSort);
      case SmartList.important:
        return _todos.where((t) => t.isImportant && !t.done).toList()
          ..sort(_defaultSort);
      case SmartList.planned:
        return _todos.where((t) => t.dueAt != null && !t.done).toList()
          ..sort((a, b) => (a.dueAt ?? DateTime.now()).compareTo(b.dueAt ?? DateTime.now()));
      case SmartList.tasks:
        return _todos.where((t) => t.listId.isEmpty && !t.done).toList()
          ..sort(_defaultSort);
    }
  }

  /// Tasks in a user-defined list, including undone and done by default.
  List<Todo> todosForList(String listId) {
    return _todos.where((t) => t.listId == listId).toList()..sort(_defaultSort);
  }

  int countForSmartList(SmartList list) => todosForSmartList(list).length;

  int countForList(String listId) => _todos.where((t) => t.listId == listId && !t.done).length;

  int _defaultSort(Todo a, Todo b) {
    if (a.isImportant != b.isImportant) return a.isImportant ? -1 : 1;
    final priority = b.priority.weight.compareTo(a.priority.weight);
    if (priority != 0) return priority;
    return b.createdAt.compareTo(a.createdAt);
  }

  // ---------------------------------------------------------------------------
  // Lists CRUD
  // ---------------------------------------------------------------------------

  Future<TodoList> addList(String name, {int accent = 0, String icon = 'list'}) async {
    final list = TodoList(
      id: _uuid.v4(),
      name: name.trim(),
      accent: accent,
      icon: icon,
      sortOrder: _lists.length,
      createdAt: DateTime.now(),
    );
    _lists.add(list);
    notifyListeners();
    await persist();
    return list;
  }

  Future<void> renameList(String id, String name) async {
    final index = _lists.indexWhere((l) => l.id == id);
    if (index < 0) return;
    _lists[index] = _lists[index].copyWith(name: name.trim());
    notifyListeners();
    await persist();
  }

  Future<void> updateListAccent(String id, int accent) async {
    final index = _lists.indexWhere((l) => l.id == id);
    if (index < 0) return;
    _lists[index] = _lists[index].copyWith(accent: accent);
    notifyListeners();
    await persist();
  }

  Future<void> deleteList(String id) async {
    // Any list, including the pre-seeded Inbox, can be deleted.
    _lists.removeWhere((l) => l.id == id);
    // Tasks from a deleted list become unassigned and surface in "Tasks"
    // instead of being dumped into Inbox.
    _todos = _todos.map((t) => t.listId == id ? t.copyWith(listId: unassignedListId) : t).toList();
    notifyListeners();
    await persist();
  }

  Future<TodoList?> duplicateList(String id) async {
    final source = listById(id);
    if (source == null) return null;
    final copy = await addList('${source.name} copy', accent: source.accent, icon: source.icon);
    // Copy undone tasks into the new list.
    final copies = _todos
        .where((t) => t.listId == id)
        .map((t) => t.copyWith(id: _uuid.v4(), listId: copy.id, createdAt: DateTime.now()))
        .toList();
    _todos.insertAll(0, copies);
    notifyListeners();
    await persist();
    return copy;
  }

  // ---------------------------------------------------------------------------
  // Tasks
  // ---------------------------------------------------------------------------

  Future<Todo> addTodo({
    required String title,
    String note = '',
    TodoCategory category = TodoCategory.general,
    TodoPriority priority = TodoPriority.normal,
    bool isImportant = false,
    bool myDay = false,
    DateTime? dueAt,
    DateTime? reminderAt,
    RepeatRule repeat = const RepeatRule(),
    List<TodoStep> steps = const <TodoStep>[],
    String listId = unassignedListId,
    int estimatedMinutes = 0,
    String? pluginId,
    Map<String, dynamic> meta = const <String, dynamic>{},
  }) async {
    final todo = Todo(
      id: _uuid.v4(),
      title: title,
      note: note,
      category: category,
      priority: priority,
      isImportant: isImportant,
      myDay: myDay,
      dueAt: dueAt,
      reminderAt: reminderAt,
      repeat: repeat,
      steps: steps,
      listId: listId,
      estimatedMinutes: estimatedMinutes,
      pluginId: pluginId,
      meta: meta,
      createdAt: DateTime.now(),
    );
    _todos.insert(0, todo);
    notifyListeners();
    await persist();
    return todo;
  }

  Future<void> updateTodo(Todo todo) async {
    final index = _todos.indexWhere((t) => t.id == todo.id);
    if (index < 0) return;
    _todos[index] = todo;
    notifyListeners();
    await persist();
  }

  Future<void> deleteTodo(String id) async {
    _todos.removeWhere((t) => t.id == id);
    notifyListeners();
    await persist();
  }

  /// Toggle completion. For recurring tasks, completing spawns the next
  /// occurrence and reschedules instead of leaving the task permanently done.
  Future<void> toggleTodo(String id) async {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final todo = _todos[index];
    // Mark the current task first (its slot stays at [index]), then insert the
    // next occurrence above it so indexes remain correct.
    final now = DateTime.now();
    _todos[index] = todo.copyWith(done: !todo.done, completedAt: todo.done ? null : now);
    if (!todo.done && !todo.repeat.isNone) {
      final base = todo.dueAt ?? DateTime.now();
      final next = todo.repeat.nextAfter(base);
      if (next != null && (todo.repeat.endAt == null || !next.isAfter(todo.repeat.endAt!))) {
        final occurrence = todo.copyWith(
          id: _uuid.v4(),
          dueAt: next,
          reminderAt: todo.reminderAt == null ? null : next,
          done: false,
          completedAt: null,
          createdAt: DateTime.now(),
        );
        _todos.insert(index, occurrence);
      }
    }
    // Completing a plugin quick-action task counts its planned minutes
    // towards the weekly goal, topping up whatever was logged manually.
    final becameDone = !todo.done;
    final ownerCategory = todo.pluginCategory;
    if (becameDone && ownerCategory != null && todo.estimatedMinutes > 0) {
      final finished = _todos[index];
      final remaining = todo.estimatedMinutes - finished.loggedMinutes;
      if (remaining > 0) {
        _todos[index] = finished.copyWith(loggedMinutes: finished.loggedMinutes + remaining);
        final sessionKey = '${_dateKey(now)}|$ownerCategory';
        _sessions[sessionKey] = (_sessions[sessionKey] ?? 0) + remaining;
      }
    }
    notifyListeners();
    await persist();
  }

  Future<void> toggleImportant(String id) async {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final todo = _todos[index];
    _todos[index] = todo.copyWith(isImportant: !todo.isImportant);
    notifyListeners();
    await persist();
  }

  Future<void> toggleMyDay(String id) async {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final todo = _todos[index];
    _todos[index] = todo.copyWith(myDay: !todo.myDay);
    notifyListeners();
    await persist();
  }

  Future<void> addStep(String todoId, String title) async {
    final index = _todos.indexWhere((t) => t.id == todoId);
    if (index < 0 || title.trim().isEmpty) return;
    final todo = _todos[index];
    final step = TodoStep(id: _uuid.v4(), title: title.trim());
    _todos[index] = todo.copyWith(steps: [...todo.steps, step]);
    notifyListeners();
    await persist();
  }

  Future<void> toggleStep(String todoId, String stepId) async {
    final index = _todos.indexWhere((t) => t.id == todoId);
    if (index < 0) return;
    final todo = _todos[index];
    final steps = todo.steps.map((s) => s.id == stepId ? s.copyWith(done: !s.done) : s).toList();
    _todos[index] = todo.copyWith(steps: steps);
    notifyListeners();
    await persist();
  }

  Future<void> deleteStep(String todoId, String stepId) async {
    final index = _todos.indexWhere((t) => t.id == todoId);
    if (index < 0) return;
    final todo = _todos[index];
    _todos[index] = todo.copyWith(steps: todo.steps.where((s) => s.id != stepId).toList());
    notifyListeners();
    await persist();
  }

  /// Adds focused minutes to a task and to the day's session totals.
  Future<void> logMinutes(String category, int minutes, {String? todoId}) async {
    if (minutes <= 0) return;
    if (todoId != null) {
      final index = _todos.indexWhere((t) => t.id == todoId);
      if (index >= 0) {
        final todo = _todos[index];
        _todos[index] = todo.copyWith(loggedMinutes: todo.loggedMinutes + minutes);
      }
    }
    final key = '${_dateKey(DateTime.now())}|$category';
    _sessions[key] = (_sessions[key] ?? 0) + minutes;
    notifyListeners();
    await persist();
  }

  /// Records a time span (what was done between which hours) into the
  /// session log and adds its minutes to the weekly aggregates. Same-day
  /// spans only: overnight work must be recorded as two entries.
  Future<Map<String, dynamic>?> logSession({
    required String category,
    required String startAt,
    required String endAt,
    String date = '',
    String note = '',
    String? todoId,
  }) async {
    final day = date.isNotEmpty ? date : _dateKey(DateTime.now());
    final start = _parseTime(startAt);
    final end = _parseTime(endAt);
    if (start == null || end == null) return null;
    if (!end.isAfter(start)) return null;
    final minutes = end.difference(start).inMinutes;
    if (minutes <= 0 || minutes > 24 * 60) return null;

    final entry = <String, dynamic>{
      'id': _uuid.v4(),
      'date': day,
      'category': category,
      'startAt': startAt,
      'endAt': endAt,
      'minutes': minutes,
      'note': note,
      if (todoId != null) 'todoId': todoId,
    };
    _sessionLog = [..._sessionLog, entry];
    final key = '$day|$category';
    _sessions[key] = (_sessions[key] ?? 0) + minutes;
    if (todoId != null) {
      final index = _todos.indexWhere((t) => t.id == todoId);
      if (index >= 0) {
        final todo = _todos[index];
        _todos[index] = todo.copyWith(loggedMinutes: todo.loggedMinutes + minutes);
      }
    }
    notifyListeners();
    await persist();
    return entry;
  }

  /// Removes a session-log entry and reverses its minute contributions.
  Future<bool> deleteSessionLog(String id) async {
    final index = _sessionLog.indexWhere((e) => e['id'] == id);
    if (index < 0) return false;
    final entry = _sessionLog[index];
    final minutes = (entry['minutes'] as num?)?.toInt() ?? 0;
    final key = '${entry['date']}|${entry['category']}';
    if (_sessions.containsKey(key)) {
      _sessions[key] = (_sessions[key] ?? 0) - minutes;
      if (_sessions[key]! <= 0) _sessions.remove(key);
    }
    final todoId = entry['todoId'] as String?;
    if (todoId != null) {
      final tIndex = _todos.indexWhere((t) => t.id == todoId);
      if (tIndex >= 0) {
        final todo = _todos[tIndex];
        final remaining = todo.loggedMinutes - minutes;
        _todos[tIndex] = todo.copyWith(loggedMinutes: remaining > 0 ? remaining : 0);
      }
    }
    _sessionLog = [..._sessionLog]..removeAt(index);
    notifyListeners();
    await persist();
    return true;
  }

  /// Parses 'HH:MM' into today's DateTime, or null when malformed.
  DateTime? _parseTime(String value) {
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(value.trim());
    if (match == null) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, int.parse(match.group(1)!), int.parse(match.group(2)!));
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// Minutes logged in the last seven days for a category.
  int weeklyMinutes(String category) {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    var total = 0;
    for (final entry in _sessions.entries) {
      final parts = entry.key.split('|');
      if (parts.length != 2 || parts[1] != category) continue;
      final date = DateTime.tryParse(parts[0]);
      if (date != null && !date.isBefore(cutoff)) total += entry.value;
    }
    for (final todo in _todos) {
      if (!todo.createdAt.isBefore(cutoff)) continue;
      final pluginCategory = todo.pluginCategory;
      final matches = pluginCategory == category ||
          (pluginCategory == null && todo.category.key == category);
      if (matches) total += todo.loggedMinutes;
    }
    return total;
  }

  String categoryKeyOf(Todo todo) => todo.pluginCategory ?? todo.category.key;

  int get streakDays {
    final activeDays = <String>{
      for (final entry in _sessions.entries) if (entry.value > 0) entry.key.split('|').first,
      for (final todo in _todos.where((t) => t.done)) _dateKey(todo.completedAt ?? todo.createdAt),
    };
    var streak = 0;
    var cursor = DateTime.now();
    while (activeDays.contains(_dateKey(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  // ---------------------------------------------------------------------------
  // Plugin storage quota / usage (Storage Module)
  // ---------------------------------------------------------------------------

  /// Human-readable size with insignificant trailing zeros removed, per the
  /// storage convention: 475.10 -> 475.1, 475.01 -> 475.01, 475.00 -> 475.
  /// Input is MiB as a double; the integer part is kept for whole numbers.
  static String formatMiB(double mib) {
    final fixed = mib.toStringAsFixed(2);
    final trimmed = fixed.contains('.')
        ? fixed.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '')
        : fixed;
    return trimmed.isEmpty ? '0' : trimmed;
  }

  /// Non-built-in, installed plugins are the only ones that consume the 500MB
  /// budget. Built-ins are treated as host functionality.
  List<PluginRecord> get _quotaPlugins => _plugins.where((p) => !p.builtin).toList();

  /// Equal-share default quota = total / number of external plugins. Returns
  /// 0 when there are none, so no division-by-zero and no dangling budget.
  int get defaultQuotaBytes {
    final count = _quotaPlugins.length;
    return count == 0 ? 0 : storageTotalLimitBytes ~/ count;
  }

  /// Effective quota for a plugin: its manual override, or the equal share.
  int quotaFor(String pluginId) =>
      _pluginQuotaOverrides[pluginId] ?? defaultQuotaBytes;

  /// Encoded byte length of a plugin's data document.
  int dataBytesFor(String pluginId) {
    final doc = _pluginStorage[pluginId];
    return doc == null ? 0 : utf8.encode(jsonEncode(doc)).length;
  }

  /// Encoded byte length of a plugin's cache document.
  int cacheBytesFor(String pluginId) {
    final doc = _pluginCache[pluginId];
    return doc == null ? 0 : utf8.encode(jsonEncode(doc)).length;
  }

  /// Plugin source bytes (JS files shipped with the plugin). This is the
  /// "plugin" portion of the detail breakdown; the app never writes to it.
  int pluginBytesFor(PluginRecord record) {
    var total = 0;
    for (final value in record.files.values) {
      total += utf8.encode(value).length;
    }
    return total;
  }

  /// Total mutable storage a plugin uses = data + cache (cache is part of data
  /// in the detail view; clearing it reduces this number).
  int usageBytesFor(String pluginId) => dataBytesFor(pluginId) + cacheBytesFor(pluginId);

  /// Sum of every external plugin's usage, in bytes.
  int get totalUsageBytes =>
      _quotaPlugins.fold<int>(0, (sum, p) => sum + usageBytesFor(p.manifest.id));

  /// Sum of every external plugin's effective quota. The invariant enforced
  /// by [setPluginQuota] is that this never exceeds [storageTotalLimitBytes].
  int get totalQuotaBytes =>
      _quotaPlugins.fold<int>(0, (sum, p) => sum + quotaFor(p.manifest.id));

  /// Snapshot of the management table consumed by the Storage Module UI and
  /// by its privileged bridge calls. Built-ins are excluded entirely.
  List<Map<String, dynamic>> storageOverview() {
    final rows = _quotaPlugins.map((p) {
      final id = p.manifest.id;
      final pluginBytes = pluginBytesFor(p);
      final data = dataBytesFor(id);
      final cache = cacheBytesFor(id);
      return <String, dynamic>{
        'id': id,
        'name': p.manifest.name.toJson(),
        'version': p.manifest.version,
        'enabled': p.enabled,
        'quotaBytes': quotaFor(id),
        'pluginBytes': pluginBytes,
        'dataBytes': data + cache, // cache is accounted inside "data"
        'cacheBytes': cache,
        'totalBytes': pluginBytes + data + cache,
        'lastUsedAt': _pluginLastUsed[id] ?? 0,
      };
    }).toList();
    rows.sort((a, b) => (b['totalBytes'] as int).compareTo(a['totalBytes'] as int));
    return rows;
  }

  /// Host-side quota change (called by the Storage Module UI). Only external
  /// plugins can be tuned; the new sum across all external plugins must stay
  /// within the 500MB ceiling and each share has a 1KiB floor.
  Future<bool> setPluginQuota(String pluginId, int bytes) async {
    final external = _quotaPlugins.any((p) => p.manifest.id == pluginId);
    if (!external) return false;
    if (bytes < storageMinQuotaBytes || bytes > storageTotalLimitBytes) return false;
    final others = _quotaPlugins
        .where((p) => p.manifest.id != pluginId)
        .fold<int>(0, (sum, p) => sum + quotaFor(p.manifest.id));
    if (others + bytes > storageTotalLimitBytes) return false;
    _pluginQuotaOverrides = Map<String, int>.of(_pluginQuotaOverrides)
      ..[pluginId] = bytes;
    notifyListeners();
    await persist();
    return true;
  }

  /// Clears one plugin's cache document (cache is part of data in the UI).
  Future<bool> clearPluginCache(String pluginId) async {
    if (!_pluginCache.containsKey(pluginId)) return false;
    _pluginCache = Map<String, Map<String, dynamic>>.of(_pluginCache)
      ..remove(pluginId);
    notifyListeners();
    await persist();
    return true;
  }

  /// Marks a plugin as used now. Called from [invokePlugin] for real handlers
  /// (not the load-time `describe` handshake) to drive the "last used" sort.
  void _touchPlugin(String pluginId) {
    _pluginLastUsed = Map<String, int>.of(_pluginLastUsed)
      ..[pluginId] = DateTime.now().millisecondsSinceEpoch;
  }

  // ---------------------------------------------------------------------------
  // Plugins
  // ---------------------------------------------------------------------------

  /// The Network Module built-in is the single on/off switch for all plugin
  /// network traffic. It is off by default (see its manifest) and closing it
  /// cancels every in-flight request through the gateway.
  static const String networkModuleId = 'builtin.network';

  bool get networkModuleEnabled => _plugins.any(
        (p) => p.manifest.id == networkModuleId && p.enabled,
      );

  /// Mirrors the Network Module switch onto the gateway. Called after load and
  /// after any plugin toggle so the gateway can never drift from the UI state.
  void _syncNetworkGateway() {
    _httpGateway.enabled = networkModuleEnabled;
    _httpGateway.allowedHosts = _httpAllowedHosts;
  }

  /// Replaces the allow-list. Each host is normalized (lowercase, wildcard
  /// prefix stripped, URL reduced to its host) and deduplicated; invalid
  /// entries are dropped. Empty means no host restriction. Persisted and
  /// mirrored onto the gateway immediately.
  Future<void> setHttpAllowedHosts(List<String> hosts) async {
    final normalized = <String>{};
    for (final host in hosts) {
      final value = normalizeHttpHost(host);
      if (value != null) normalized.add(value);
    }
    _httpAllowedHosts = List<String>.unmodifiable(normalized.toList()..sort());
    _httpGateway.allowedHosts = _httpAllowedHosts;
    notifyListeners();
    await persist();
  }

  Future<void> togglePlugin(String id) async {
    final index = _plugins.indexWhere((p) => p.manifest.id == id);
    if (index < 0) return;
    final record = _plugins[index];
    final enabled = !record.enabled;
    _plugins[index] = record.copyWith(enabled: enabled);
    if (id == networkModuleId) _syncNetworkGateway();
    // A disabled plugin can never be invoked again, so its QuickJS context is
    // freed here rather than sitting idle until the LRU evicts it.
    if (!enabled) _pluginRuntime?.forget(id);
    notifyListeners();
    await persist();
  }

  Future<void> installPlugin(PluginRecord record) async {
    _plugins.removeWhere((p) => p.manifest.id == record.manifest.id);
    _plugins.add(record);
    // Reinstall/update: start the new code from a clean context.
    _pluginRuntime?.forget(record.manifest.id);
    notifyListeners();
    await persist();
  }

  Future<void> uninstallPlugin(PluginRecord record) async {
    // Built-ins can be toggled off but never removed from the app.
    if (record.builtin) return;
    await _pluginManager.remove(record);
    _plugins.removeWhere((p) => p.manifest.id == record.manifest.id && p.source == 'installed');
    _pluginRuntime?.forget(record.manifest.id);
    notifyListeners();
    await persist();
  }

  PluginManager get pluginManager => _pluginManager;

  /// Invokes a handler on an enabled plugin through the host bridge.
  ///
  /// Returns an empty result when the plugin is missing, disabled or fails.
  /// Identical concurrent invokes are folded into a single run: one plugin owns
  /// one QuickJS context and runs its handlers one at a time, so a rebuild burst
  /// would otherwise queue dozens of the same call.
  final Map<String, Future<PluginInvokeResult>> _invokesInFlight =
      <String, Future<PluginInvokeResult>>{};

  Future<PluginInvokeResult> invokePlugin(
    String pluginId,
    String handler, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) {
    PluginRecord? record;
    for (final candidate in _plugins) {
      if (candidate.manifest.id == pluginId && candidate.enabled) {
        record = candidate;
        break;
      }
    }
    if (record == null) {
      return Future<PluginInvokeResult>.value(const PluginInvokeResult());
    }
    // The load-time describe() handshake is not a user action; real
    // handler calls feed the "last used" sort in the Storage UI.
    if (handler != 'describe') _touchPlugin(pluginId);

    final key = '$pluginId\u0000$handler\u0000${_payloadKey(payload)}';
    final running = _invokesInFlight[key];
    if (running != null) return running;
    final future = pluginRuntime.invoke(record, handler, payload);
    _invokesInFlight[key] = future;
    unawaited(future.whenComplete(() => _invokesInFlight.remove(key)));
    return future;
  }

  static String _payloadKey(Map<String, dynamic> payload) {
    try {
      return jsonEncode(payload);
    } on JsonUnsupportedObjectError {
      return payload.toString();
    }
  }

  // ---------------------------------------------------------------------------
  // Data import / export
  // ---------------------------------------------------------------------------

  Future<String?> exportData() => _storage.exportData();

  Future<Map<String, dynamic>?> importData() => _storage.importData();

  Future<void> replaceData(Map<String, dynamic> data) async {
    _todos = (data['todos'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Todo.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    _lists = (data['lists'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => TodoList.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    // Import restores lists verbatim. Inbox is not force-injected: it may have
    // been legitimately deleted. Ensure at least the core lists exist.
    final language = data['language'] as String? ?? 'zh';
    _locale = Locale(language);
    // Restore plugin storage too, otherwise a subsequent persist() would wipe
    // the imported documents with the current in-memory (empty) store. Runtime
    // contribution overrides travel with the data for the same reason.
    _pluginStorage = _decodePluginMap(data['pluginStorage']);
    _pluginCache = _decodePluginMap(data['pluginCache']);
    _pluginQuotaOverrides = _decodeQuotaMap(data['pluginQuotaOverrides']);
    _pluginLastUsed = _decodeLastUsed(data['pluginLastUsed']);
    _pluginContributions = _decodePluginMap(data['pluginContributions']);
    await persist();
    notifyListeners();
  }

  Future<void> clearAll() async {
    _todos.clear();
    _sessions.clear();
    await persist();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Plugin host bridge
  // ---------------------------------------------------------------------------

  /// A JSON-serializable snapshot of everything a plugin is allowed to read.
  ///
  /// Injected into the JS runtime before a plugin handler runs so plugins can
  /// reason about tasks, lists, smart lists, settings and stats synchronously.
  /// Smart lists are exposed as ready-made task arrays keyed by [SmartList].
  Map<String, dynamic> pluginSnapshot() => <String, dynamic>{
        'tasks': _todos.map((t) => t.toJson()).toList(),
        'lists': sortedLists.map((l) => l.toJson()).toList(),
        'smartLists': <String, dynamic>{
          'myDay': todosForSmartList(SmartList.myDay).map((t) => t.toJson()).toList(),
          'important': todosForSmartList(SmartList.important).map((t) => t.toJson()).toList(),
          'planned': todosForSmartList(SmartList.planned).map((t) => t.toJson()).toList(),
          'tasks': todosForSmartList(SmartList.tasks).map((t) => t.toJson()).toList(),
        },
        'unassignedListId': unassignedListId,
        'inboxListId': inboxListId,
        'settings': <String, dynamic>{
          'themeMode': switch (_themeMode) {
            ThemeMode.light => 'light',
            ThemeMode.dark => 'dark',
            ThemeMode.system => 'system',
          },
          'language': _locale.languageCode,
          'confirmBeforeDelete': _confirmBeforeDelete,
          'weekStartsOnMonday': _weekStartsOnMonday,
          'showEmptySmartLists': _showEmptySmartLists,
          'notificationsEnabled': _notificationsEnabled,
        },
        'stats': <String, dynamic>{
          'streakDays': streakDays,
          'totalTasks': _todos.length,
          'openTasks': _todos.where((t) => !t.done).length,
          'doneTasks': _todos.where((t) => t.done).length,
        },
        // Logged minutes keyed by '<date>|<category>'; lets plugins compute
        // weekly progress without scanning task history.
        'sessions': Map<String, dynamic>.from(_sessions),
        // Time-span entries (what was done between which hours), newest last.
        'sessionLog': [for (final e in _sessionLog) Map<String, dynamic>.from(e)],
        // Installed + built-in plugins and their state (incl. togglable built-ins).
        'plugins': _plugins
            .map((p) => <String, dynamic>{
                  'id': p.manifest.id,
                  'name': p.manifest.name.toJson(),
                  'enabled': p.enabled,
                  'builtin': p.builtin,
                  'source': p.source,
                })
            .toList(),
        // Home cards from enabled plugins, with their owner id for handlers.
        'homeCards': enabledHomeCards
            .map((entry) => <String, dynamic>{
                  ...entry.$2.toJson(),
                  'pluginId': entry.$1.manifest.id,
                })
            .toList(),
        // Quick actions from enabled plugins (the pull-down tray). Each carries
        // its pluginId so the host can invoke the owning handler.
        'quickActions': enabledQuickActions
            .map((entry) => <String, dynamic>{
                  ...entry.$2.toJson(),
                  'pluginId': entry.$1.manifest.id,
                })
            .toList(),
        // Today's tasks (due today or created today), for dashboard plugins.
        'todayTasks': _todos.where((t) => t.isToday).map((t) => t.toJson()).toList(),
        // OAuth results keyed by request id. A plugin reads back the code
        // echoed by the identity provider after the native deep-link callback.
        'oauthResults': <String, dynamic>{
          for (final entry in _oauthFlow.latest.entries)
            entry.key: entry.value.toJson(),
        },
        // Completed plugin HTTP results keyed by request id. A plugin reads a
        // response back on a later handler call via net.result(requestId).
        'httpResults': <String, dynamic>{
          for (final entry in _httpGateway.latest.entries)
            entry.value.requestId: entry.value.toJson(),
        },
        // Owner-scoped views of the two result tables above. PluginRuntime
        // strips `oauthResults`/`httpResults` and injects only the caller's
        // bucket from these maps, so a response body or an authorization code
        // can never be read by another plugin.
        'oauthResultsByPlugin': _oauthResultsByPlugin(),
        'httpResultsByPlugin': _httpResultsByPlugin(),
        // Full per-plugin storage. PluginRuntime strips this map and injects
        // only the calling plugin's own document, so no plugin sees another's.
        'pluginStorage': <String, dynamic>{
          for (final entry in _pluginStorage.entries)
            entry.key: Map<String, dynamic>.from(entry.value),
        },
        'pluginCache': <String, dynamic>{
          for (final entry in _pluginCache.entries)
            entry.key: Map<String, dynamic>.from(entry.value),
        },
        // Storage Module management snapshot (read-only through the bridge).
        // PluginRuntime strips the full map and injects only limits + the
        // caller-scoped overview (privileged callers see every plugin).
        'storage': <String, dynamic>{
          'totalLimitBytes': storageTotalLimitBytes,
          'minQuotaBytes': storageMinQuotaBytes,
          'defaultQuotaBytes': defaultQuotaBytes,
          'totalUsageBytes': totalUsageBytes,
          'totalQuotaBytes': totalQuotaBytes,
          'overview': storageOverview(),
        },
        // Per-plugin runtime state. PluginRuntime strips these maps and injects
        // only the caller's slice. Secret *names* only — values never appear
        // here, and the secure store is not part of this map at all.
        'jobs': <String, dynamic>{
          for (final p in _plugins)
            p.manifest.id: _jobService.list(p.manifest.id),
        },
        'files': <String, dynamic>{
          for (final p in _plugins)
            p.manifest.id: _fileService.snapshot(p.manifest.id),
        },
        'secretNames': <String, dynamic>{
          for (final entry in _secretNames.entries)
            entry.key: List<String>.from(entry.value),
        },
        // Host capabilities: what actually works on this platform right now.
        'capabilities': capabilities(),
      };

  /// Gateway results grouped by owning plugin id and keyed by the request id
  /// the plugin used. This is the map PluginRuntime slices per caller.
  Map<String, dynamic> _httpResultsByPlugin() {
    final out = <String, Map<String, dynamic>>{};
    for (final result in _httpGateway.latest.values) {
      out.putIfAbsent(result.namespace, () => <String, dynamic>{})[result.requestId] =
          result.toJson();
    }
    return out;
  }

  /// OAuth results grouped by owning plugin id (host-initiated flows land in
  /// the empty bucket, which no plugin can see).
  Map<String, dynamic> _oauthResultsByPlugin() {
    final out = <String, Map<String, dynamic>>{};
    for (final result in _oauthFlow.latest.values) {
      out.putIfAbsent(result.pluginId ?? '', () => <String, dynamic>{})[result.requestId] =
          result.toJson();
    }
    return out;
  }

  /// Executes a plugin intent against the real state.
  ///
  /// Intents are declarative `{op, args}` commands produced by a plugin
  /// handler. Only known operations run; unknown or malformed intents are
  /// ignored so one bad plugin can never corrupt state or crash the host.
  /// Returns true when a known operation was applied.
  Future<bool> applyIntent(String op, Map<String, dynamic> args) async {
    if (op == 'storagePut' || op == 'storageRemove' ||
        op == 'storageCachePut' || op == 'storageCacheRemove') {
      return _applyStorageIntent(op, args);
    }
    if (op == 'storageSetQuota' || op == 'storageClearCache') {
      return _applyStorageAdminIntent(op, args);
    }
    // Secrets, notifications and jobs are host capabilities, not storage. The
    // secrets namespace is deliberately separate from `storage`: set/remove
    // write to the keystore and never touch the persisted plugin documents.
    if (op == 'secretsSet' || op == 'secretsRemove') {
      return _applySecretsIntent(op, args);
    }
    if (op == 'notifyShow' || op == 'notifyClear') {
      return _applyNotifyIntent(op, args);
    }
    if (op == 'jobCancel') {
      final pluginId = args['__pluginId'] as String? ?? '';
      final id = args['id'] as String? ?? '';
      return _jobService.cancel(pluginId, id);
    }
    if (op == 'setContributions') {
      return _applyContributionsIntent(args);
    }
    if (op == 'startOAuth' || op == 'consumeOAuth') {
      return _applyOAuthIntent(op, args);
    }
    if (op == 'httpRequest' || op == 'consumeHttp' ||
        op == 'netCancel' || op == 'netCancelAll') {
      return _applyHttpIntent(op, args);
    }
    if (op == 'logSession' || op == 'deleteSessionLog') {
      return _applySessionIntent(op, args);
    }
    if (op.startsWith('set') || op == 'logMinutes') {
      return _applySettingsIntent(op, args);
    }
    if (op == 'addList' || op == 'renameList' || op == 'deleteList') {
      return _applyListIntent(op, args);
    }
    if (op == 'togglePlugin' ||
        op == 'openSmartList' ||
        op == 'openList' ||
        op == 'openTask' ||
        op == 'openCompose' ||
        op == 'openStorage' ||
        op == 'clearList') {
      return _applyCapabilityIntent(op, args);
    }
    return _applyTaskIntent(op, args);
  }

  /// Per-plugin storage writes. The caller id is stamped by PluginRuntime
  /// (host-owned, never plugin-supplied), so a handler cannot write into
  /// another plugin's document. A document is an entire JSON object.
  ///
  /// External plugins are capped by their quota (data + cache combined); the
  /// built-ins are host functionality and keep the legacy 64KB fallback cap.
  Future<bool> _applyStorageIntent(String op, Map<String, dynamic> args) async {
    final pluginId = args['__pluginId'] as String?;
    if (pluginId == null || pluginId.isEmpty) return false;

    final record = _plugins.where((p) => p.manifest.id == pluginId).cast<PluginRecord?>().firstWhere(
          (p) => p != null,
          orElse: () => null,
        );
    final isExternal = record != null && !record.builtin;
    final cap = isExternal ? quotaFor(pluginId) : _pluginStorageLimit;

    int bytesOf(Map<String, dynamic> doc) => utf8.encode(jsonEncode(doc)).length;

    switch (op) {
      case 'storagePut':
        final document = args['document'] is Map
            ? Map<String, dynamic>.from(args['document'] as Map)
            : null;
        if (document == null) return false;
        if (bytesOf(document) > cap) return false;
        if (isExternal && bytesOf(document) + cacheBytesFor(pluginId) > cap) return false;
        _pluginStorage = Map<String, Map<String, dynamic>>.of(_pluginStorage)
          ..[pluginId] = document;
        notifyListeners();
        await persist();
        return true;
      case 'storageCachePut':
        final document = args['document'] is Map
            ? Map<String, dynamic>.from(args['document'] as Map)
            : null;
        if (document == null) return false;
        if (bytesOf(document) > cap) return false;
        if (isExternal && bytesOf(document) + dataBytesFor(pluginId) > cap) return false;
        _pluginCache = Map<String, Map<String, dynamic>>.of(_pluginCache)
          ..[pluginId] = document;
        notifyListeners();
        await persist();
        return true;
      case 'storageRemove':
        if (!_pluginStorage.containsKey(pluginId)) return false;
        _pluginStorage = Map<String, Map<String, dynamic>>.of(_pluginStorage)
          ..remove(pluginId);
        notifyListeners();
        await persist();
        return true;
      case 'storageCacheRemove':
        if (!_pluginCache.containsKey(pluginId)) return false;
        _pluginCache = Map<String, Map<String, dynamic>>.of(_pluginCache)
          ..remove(pluginId);
        notifyListeners();
        await persist();
        return true;
    }
    return false;
  }

  /// Privileged storage-management intents. Only [storageModuleId] may run
  /// these; the caller id is host-stamped in PluginRuntime, so a plugin cannot
  /// forge its way into another plugin's quota or cache. All mutations are
  /// re-checked against the same invariants as the host-side UI methods.
  Future<bool> _applyStorageAdminIntent(String op, Map<String, dynamic> args) async {
    final pluginId = args['__pluginId'] as String?;
    if (pluginId != storageModuleId) return false;
    final target = args['pluginId'] as String?;
    if (target == null || target.isEmpty) return false;
    switch (op) {
      case 'storageSetQuota':
        final bytes = (args['bytes'] as num?)?.toInt();
        if (bytes == null) return false;
        return setPluginQuota(target, bytes);
      case 'storageClearCache':
        return clearPluginCache(target);
    }
    return false;
  }

  /// Write-only secret intents. Values go straight to the platform keystore;
  /// they are never written to the persisted app-state document, never added
  /// to the snapshot and never returned to a plugin. Only the *names* are
  /// cached (for `secrets.list()`).
  ///
  /// A keystore that is unavailable on this platform is a normal outcome: the
  /// intent reports failure and the host tells the user once, instead of the
  /// write silently disappearing.
  Future<bool> _applySecretsIntent(String op, Map<String, dynamic> args) async {
    final pluginId = args['__pluginId'] as String?;
    final name = args['name'] as String?;
    if (pluginId == null || pluginId.isEmpty || name == null || name.isEmpty) {
      return false;
    }
    bool ok;
    if (op == 'secretsSet') {
      final value = args['value'];
      if (value is! String) return false;
      ok = await _secureStore.set(pluginId, name, value);
    } else {
      ok = await _secureStore.remove(pluginId, name);
    }
    if (!ok) {
      _notifySecretStoreUnavailable();
      return false;
    }
    final names = (await _secureStore.names(pluginId)).toList()..sort();
    _secretNames = Map<String, List<String>>.of(_secretNames);
    if (names.isEmpty) {
      _secretNames.remove(pluginId);
    } else {
      _secretNames[pluginId] = names;
    }
    notifyListeners();
    // Intentionally NOT persisted: secrets live only in the keystore.
    return true;
  }

  /// Writes one secret on behalf of the host-rendered form (the `secret` field
  /// type). The plaintext never enters the plugin's storage document; the form
  /// drops it from the returned values and the plugin only sees the name.
  Future<void> setPluginSecret(String pluginId, String name, String value) async {
    if (pluginId.isEmpty || name.isEmpty) return;
    final ok = await _secureStore.set(pluginId, name, value);
    if (!ok) {
      _notifySecretStoreUnavailable();
      return;
    }
    final names = (await _secureStore.names(pluginId)).toList()..sort();
    _secretNames = Map<String, List<String>>.of(_secretNames);
    if (names.isEmpty) {
      _secretNames.remove(pluginId);
    } else {
      _secretNames[pluginId] = names;
    }
    notifyListeners();
  }

  /// Host-originated capability failure. Always shown: the user asked for a
  /// credential to be stored and it could not be, which is not a plugin
  /// notification the Notifications switch governs.
  void _notifySecretStoreUnavailable() {
    final l10n = _l10n;
    _notifyController.add(PluginNotification(
      id: 'host:secrets-unavailable',
      title: l10n.secretStoreUnavailableTitle,
      body: l10n.secretStoreUnavailableBody,
    ));
  }

  /// Host notifications. Nothing is persisted; the shell listens on the stream
  /// and presents a non-modal surface, dismissing on `clear`. `notify.show`
  /// honours the user's Notifications switch; `notify.clear` always works so a
  /// previously shown surface can still be dismissed.
  Future<bool> _applyNotifyIntent(String op, Map<String, dynamic> args) async {
    final pluginId = args['__pluginId'] as String? ?? '';
    final id = args['id'] as String? ?? 'n_${DateTime.now().microsecondsSinceEpoch}';
    final scopedId = pluginId.isEmpty ? id : '$pluginId:$id';
    if (op == 'notifyClear') {
      _notifyController.add(PluginNotification(id: scopedId, title: '', body: '', clear: true));
      return true;
    }
    if (!_notificationsEnabled) return false;
    _notifyController.add(PluginNotification(
      id: scopedId,
      title: args['title'] as String? ?? '',
      body: args['body'] as String? ?? '',
      progress: args['progress'] is Map
          ? Map<String, dynamic>.from(args['progress'] as Map)
          : null,
    ));
    return true;
  }

  /// Runtime contribution overrides written by `plugins.setContributions`.
  /// Caller identity is stamped by PluginRuntime (host-owned), so a plugin can
  /// only replace its own contributions. Only the four known contribution keys
  /// are accepted; each must be a list of objects. An empty list withdraws that
  /// type. The partial map is stored as-is and persisted, so overrides survive
  /// reloads; the host keeps them across uninstall for reinstall symmetry.
  static const List<String> _contributionKeys = <String>[
    'quickActions', 'homeCards', 'cards', 'goals', 'tabs', 'settingsEntries',
  ];
  static const int _contributionsLimit = 64 * 1024;

  Future<bool> _applyContributionsIntent(Map<String, dynamic> args) async {
    final pluginId = args['__pluginId'] as String?;
    if (pluginId == null || pluginId.isEmpty) return false;
    final partial = args['contributions'] is Map
        ? Map<String, dynamic>.from(args['contributions'] as Map)
        : null;
    if (partial == null || partial.isEmpty) return false;

    final clean = <String, dynamic>{};
    for (final entry in partial.entries) {
      if (!_contributionKeys.contains(entry.key)) continue;
      if (entry.value is! List) return false;
      clean[entry.key] = (entry.value as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (clean.isEmpty) return false;
    if (jsonEncode(clean).length > _contributionsLimit) return false;

    _pluginContributions = Map<String, Map<String, dynamic>>.of(_pluginContributions)
      ..[pluginId] = clean;
    notifyListeners();
    await persist();
    return true;
  }

  /// OAuth / deep-link capability. `startOAuth` opens the system browser;
  /// `consumeOAuth` removes a stored result after a plugin read it so a code
  /// cannot be replayed. The owner is the host-stamped caller id, so an
  /// authorization code can never be read or consumed by another plugin.
  Future<bool> _applyOAuthIntent(String op, Map<String, dynamic> args) async {
    final pluginId = args['__pluginId'] as String? ?? '';
    if (op == 'consumeOAuth') {
      final id = args['requestId'] as String?;
      if (id == null) return false;
      return _oauthFlow.consume(id, pluginId: pluginId);
    }
    final clientId = args['clientId'] as String?;
    final authUrl = args['authUrl'] as String?;
    final redirectScheme = args['redirectScheme'] as String?;
    if (clientId == null || authUrl == null || redirectScheme == null) return false;
    final requestId = await _oauthFlow.start(
      clientId: clientId,
      authUrl: authUrl,
      redirectScheme: redirectScheme,
      redirectPath: args['redirectPath'] as String?,
      state: args['state'] as String?,
      scope: args['scope'] as String?,
      pluginId: pluginId.isEmpty ? null : pluginId,
      extraParams: (args['extraParams'] as Map?)?.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          ) ??
          const <String, String>{},
    );
    return requestId != null;
  }

  /// Controlled network gateway. `httpRequest` fires an asynchronous request
  /// (never awaited inside the synchronous JS handler); its result lands in the
  /// caller's own bucket for a later handler call. `consumeHttp` removes a
  /// stored result so it cannot be replayed.
  ///
  /// Every operation is scoped to the host-stamped caller id: a plugin can only
  /// read, cancel and consume its own requests, and two plugins may reuse the
  /// same request id without colliding.
  Future<bool> _applyHttpIntent(String op, Map<String, dynamic> args) async {
    final pluginId = args['__pluginId'] as String? ?? '';
    if (op == 'consumeHttp') {
      final id = args['requestId'] as String?;
      if (id == null) return false;
      return _httpGateway.consume(id, namespace: pluginId);
    }
    if (op == 'netCancelAll') {
      _httpGateway.cancelNamespace(pluginId);
      return true;
    }
    if (op == 'netCancel') {
      final id = args['requestId'] as String?;
      if (id == null) return false;
      _httpGateway.cancel(id, namespace: pluginId);
      return true;
    }
    final requestId = args['requestId'] as String?;
    final url = args['url'] as String?;
    if (requestId == null || requestId.isEmpty || url == null || url.isEmpty) {
      return false;
    }
    // Reject before dispatch when the Network Module is off — belt and
    // braces; the gateway itself also enforces its enabled flag.
    if (!networkModuleEnabled) return false;
    // Fire-and-forget: the completion is delivered via the results stream and
    // mirrored into the snapshot. Awaiting here would block the JS handler.
    unawaited(_httpGateway.request(
      requestId: requestId,
      namespace: pluginId,
      url: url,
      method: args['method'] as String? ?? 'GET',
      headers: (args['headers'] as Map?)?.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          ) ??
          const <String, String>{},
      body: args['body'] as String?,
    ));
    return true;
  }

  /// Plugin/task navigation and plugin toggling. These expose host
  /// capabilities introduced after the bridge was first designed.
  Future<bool> _applyCapabilityIntent(String op, Map<String, dynamic> args) async {
    switch (op) {
      case 'togglePlugin':
        final id = args['id'] as String?;
        if (id == null) return false;
        final index = _plugins.indexWhere((p) => p.manifest.id == id);
        if (index < 0) return false;
        final desired = args['enabled'] as bool? ?? !_plugins[index].enabled;
        _plugins[index] = _plugins[index].copyWith(enabled: desired);
        if (id == networkModuleId) _syncNetworkGateway();
        notifyListeners();
        await persist();
        return true;
      case 'openSmartList':
        final key = args['key'] as String?;
        if (key == null || SmartList.values.every((s) => s.name != key)) return false;
        requestNavigation(NavTarget('smart', key));
        return true;
      case 'openList':
        final listId = args['listId'] as String?;
        if (listId == null) return false;
        requestNavigation(NavTarget('list', listId));
        return true;
      case 'openTask':
        final taskId = args['taskId'] as String?;
        if (taskId == null) return false;
        requestNavigation(NavTarget('task', taskId));
        return true;
      case 'openCompose':
        // v2 capability: open the new-task composer. Payload may carry a
        // listId; smart presets are encoded into value as `key:value`.
        final listId = args['listId'] as String? ?? unassignedListId;
        final preset = args['preset'] as String? ?? '';
        requestNavigation(NavTarget('compose', '$listId|$preset'));
        return true;
      case 'openStorage':
        requestNavigation(const NavTarget('storage', ''));
        return true;
      case 'clearList':
        final taskId = args['taskId'] as String?;
        if (taskId == null) return false;
        final index = _todos.indexWhere((t) => t.id == taskId);
        if (index < 0) return false;
        _todos[index] = _todos[index].copyWith(listId: unassignedListId);
        notifyListeners();
        await persist();
        return true;
      default:
        return false;
    }
  }

  Future<bool> _applyTaskIntent(String op, Map<String, dynamic> args) async {
    switch (op) {
      case 'addTodo':
        final title = args['title'] as String?;
        if (title == null || title.trim().isEmpty) return false;
        await addTodo(
          title: title,
          note: args['note'] as String? ?? '',
          priority: _priorityFromKey(args['priority'] as String?),
          isImportant: args['isImportant'] as bool? ?? false,
          myDay: args['myDay'] as bool? ?? false,
          dueAt: _dateFrom(args['dueAt']),
          reminderAt: _dateFrom(args['reminderAt']),
          repeat: RepeatRule.fromJson(
            args['repeat'] is Map ? Map<String, dynamic>.from(args['repeat'] as Map) : null,
          ),
          listId: args['listId'] as String? ?? unassignedListId,
          estimatedMinutes: _intFrom(args['estimatedMinutes']) ?? 0,
          pluginId: args['pluginId'] as String?,
          meta: args['meta'] is Map
              ? Map<String, dynamic>.from(args['meta'] as Map)
              : const <String, dynamic>{},
        );
        return true;
      case 'updateTodo':
        return _updateTodoFromIntent(args);
      case 'deleteTodo':
      case 'toggleTodo':
      case 'toggleImportant':
      case 'toggleMyDay':
        final id = args['id'] as String?;
        if (id == null) return false;
        switch (op) {
          case 'deleteTodo':
            await deleteTodo(id);
          case 'toggleTodo':
            await toggleTodo(id);
          case 'toggleImportant':
            await toggleImportant(id);
          case 'toggleMyDay':
            await toggleMyDay(id);
        }
        return true;
      case 'addStep':
      case 'toggleStep':
      case 'deleteStep':
        return _applyStepIntent(op, args);
      default:
        return false;
    }
  }

  Future<bool> _updateTodoFromIntent(Map<String, dynamic> args) async {
    final id = args['id'] as String?;
    if (id == null) return false;
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return false;
    final current = _todos[index];
    _todos[index] = current.copyWith(
      title: args['title'] as String?,
      note: args['note'] as String?,
      priority: args['priority'] == null ? null : _priorityFromKey(args['priority'] as String?),
      isImportant: args['isImportant'] as bool?,
      myDay: args['myDay'] as bool?,
      dueAt: args.containsKey('dueAt') ? _dateFrom(args['dueAt']) : null,
      clearDueAt: args.containsKey('dueAt') && args['dueAt'] == null,
      reminderAt: args.containsKey('reminderAt') ? _dateFrom(args['reminderAt']) : null,
      clearReminderAt: args.containsKey('reminderAt') && args['reminderAt'] == null,
      repeat: args['repeat'] is Map
          ? RepeatRule.fromJson(Map<String, dynamic>.from(args['repeat'] as Map))
          : null,
      listId: args['listId'] as String?,
      estimatedMinutes: _intFrom(args['estimatedMinutes']),
    );
    notifyListeners();
    await persist();
    return true;
  }

  Future<bool> _applyStepIntent(String op, Map<String, dynamic> args) async {
    final todoId = args['todoId'] as String?;
    final stepId = args['stepId'] as String?;
    final title = args['title'] as String?;
    if (todoId == null) return false;
    switch (op) {
      case 'addStep':
        if (title == null) return false;
        await addStep(todoId, title);
      case 'toggleStep':
        if (stepId == null) return false;
        await toggleStep(todoId, stepId);
      case 'deleteStep':
        if (stepId == null) return false;
        await deleteStep(todoId, stepId);
      default:
        return false;
    }
    return true;
  }

  /// Session-log intents (API 2.1): record a time span / remove one.
  Future<bool> _applySessionIntent(String op, Map<String, dynamic> args) async {
    switch (op) {
      case 'logSession':
        final category = args['category'] as String?;
        final startAt = args['startAt'] as String?;
        final endAt = args['endAt'] as String?;
        if (category == null || category.trim().isEmpty) return false;
        if (startAt == null || endAt == null) return false;
        final date = args['date'] as String? ?? '';
        if (date.isNotEmpty && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) return false;
        final entry = await logSession(
          category: category.trim(),
          startAt: startAt,
          endAt: endAt,
          date: date,
          note: args['note'] as String? ?? '',
          todoId: args['todoId'] as String?,
        );
        return entry != null;
      case 'deleteSessionLog':
        final id = args['id'] as String?;
        if (id == null) return false;
        return deleteSessionLog(id);
      default:
        return false;
    }
  }

  Future<bool> _applyListIntent(String op, Map<String, dynamic> args) async {
    final name = args['name'] as String?;
    final id = args['id'] as String?;
    switch (op) {
      case 'addList':
        if (name == null || name.trim().isEmpty) return false;
        await addList(name, icon: args['icon'] as String? ?? 'list');
      case 'renameList':
        if (id == null || name == null) return false;
        await renameList(id, name);
      case 'deleteList':
        if (id == null) return false;
        await deleteList(id);
      default:
        return false;
    }
    return true;
  }

  Future<bool> _applySettingsIntent(String op, Map<String, dynamic> args) async {
    if (op == 'logMinutes') {
      final category = args['category'] as String?;
      final minutes = _intFrom(args['minutes']);
      if (category == null || minutes == null) return false;
      await logMinutes(category, minutes, todoId: args['todoId'] as String?);
      return true;
    }
    final value = args['value'];
    switch (op) {
      case 'setThemeMode':
        if (value is! String) return false;
        await setThemeMode(_decodeTheme(value));
      case 'setLocale':
        if (value is! String) return false;
        await setLocale(Locale(value));
      case 'setConfirmBeforeDelete':
        if (value is! bool) return false;
        await setConfirmBeforeDelete(value);
      case 'setWeekStartsOnMonday':
        if (value is! bool) return false;
        await setWeekStartsOnMonday(value);
      case 'setShowEmptySmartLists':
        if (value is! bool) return false;
        await setShowEmptySmartLists(value);
      case 'setNotificationsEnabled':
        if (value is! bool) return false;
        await setNotificationsEnabled(value);
      default:
        return false;
    }
    return true;
  }

  TodoPriority _priorityFromKey(String? key) => switch (key) {
        'high' => TodoPriority.high,
        'low' => TodoPriority.low,
        _ => TodoPriority.normal,
      };

  DateTime? _dateFrom(dynamic value) {
    if (value == null) return null;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  int? _intFrom(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  @override
  void dispose() {
    _notifyTimer?.cancel();
    _notifyTimer = null;
    _oauthSub?.cancel();
    _httpSub?.cancel();
    _httpGateway.dispose();
    _pluginRuntime?.dispose();
    _navController.close();
    _notifyController.close();
    super.dispose();
  }
}
