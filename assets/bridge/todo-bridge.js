/*
 * TodoBridge — the host API exposed to plugins via require('todo').
 *
 * Injected into the QuickJS runtime by PluginRuntime before a plugin handler
 * runs. It reads from a snapshot the host injects as __TODO_SNAPSHOT__ and
 * records writes as declarative intents in __TODO_INTENTS__, which the host
 * applies to the real AppState after the handler returns. This keeps the
 * Dart<->JS boundary synchronous and crash-safe: a plugin never calls Dart
 * directly, it only produces JSON intents the host validates and executes.
 *
 * Read API is synchronous and returns plain values cloned from the snapshot.
 * Write API returns {op, ok:true} and always pushes an intent.
 */
(function (global) {
  if (typeof global.__TODO_INTENTS__ === 'undefined') global.__TODO_INTENTS__ = [];

  function snapshot() {
    try {
      if (typeof __TODO_SNAPSHOT__ === 'undefined') return {};
      var raw = __TODO_SNAPSHOT__;
      // The host injects the snapshot as a double-encoded JSON string; plain
      // script callers may instead see an object. Normalise both to a value.
      if (typeof raw === 'string') return JSON.parse(raw);
      return clone(raw);
    } catch (e) { return {}; }
  }

  function clone(value) {
    return value == null ? value : JSON.parse(JSON.stringify(value));
  }

  function byId(rows, id) {
    if (!(rows instanceof Array)) return null;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].id === id) return rows[i];
    }
    return null;
  }

  function where(rows, predicate) {
    if (!(rows instanceof Array)) return [];
    return rows.filter(function (row) { return !!predicate(row); });
  }

  function intent(op, args) {
    var payload = args || {};
    global.__TODO_INTENTS__.push({ op: op, args: payload });
    return { op: op, ok: true };
  }

  var api = {
    // Version of this host API surface. v2 is a breaking release: the read
    // surface is consolidated and new host-capability intents are added.
    // 2.1 adds the time-span session log (read + intents), backwards compatible.
    // 2.2 adds native OAuth / deep-link: startOAuth intent + oauthResult reads.
    // 2.3 adds the controlled HTTP gateway: httpRequest intent + httpResult
    // reads, gated by the built-in Network Module switch.
    // 2.4 adds controlled true-async: net.* namespace with a Promise-returning
    // fetch backed by the gateway, plus namespace aliases for the flat API.
    version: '2.4.0',
    unassignedListId: function () { return snapshot().unassignedListId != null ? snapshot().unassignedListId : ''; },
    inboxListId: function () { return snapshot().inboxListId || 'inbox'; },

    // ---- Read API ---------------------------------------------------------
    allTasks: function () { return clone(snapshot().tasks || []); },
    task: function (id) { return clone(byId(snapshot().tasks || [], id)); },
    allLists: function () { return clone(snapshot().lists || []); },
    list: function (id) { return clone(byId(snapshot().lists || [], id)); },
    smart: function (key) {
      var map = snapshot().smartLists || {};
      return clone(map[key] || []);
    },
    myDay: function () { return api.smart('myDay'); },
    important: function () { return api.smart('important'); },
    planned: function () { return api.smart('planned'); },
    tasks: function () { return api.smart('tasks'); },
    tasksInList: function (listId) {
      return where(snapshot().tasks || [], function (t) { return t.listId === listId; }).map(clone);
    },
    settings: function () { return clone(snapshot().settings || {}); },
    stats: function () { return clone(snapshot().stats || {}); },
    sessions: function () { return clone(snapshot().sessions || {}); },
    plugins: function () { return clone(snapshot().plugins || []); },
    homeCards: function () { return clone(snapshot().homeCards || []); },
    // v2: quick actions that populate the home pull-down tray.
    quickActions: function () { return clone(snapshot().quickActions || []); },
    // 2.1: recorded time spans ({ id, date, category, startAt, endAt, minutes, note, todoId? }).
    sessionLog: function () { return clone(snapshot().sessionLog || []); },
    todayTasks: function () { return clone(snapshot().todayTasks || []); },
    // 2.2: completed OAuth results keyed by request id, read back after the
    // native deep-link callback delivers the authorization code.
    oauthResult: function (requestId) {
      var all = snapshot().oauthResults || {};
      return clone(all[requestId] || null);
    },
    oauthResults: function () { return clone(snapshot().oauthResults || {}); },
    // 2.3: completed HTTP results keyed by request id, read back on a later
    // handler call after an httpRequest intent. null when not yet available.
    httpResult: function (requestId) {
      var all = snapshot().httpResults || {};
      return clone(all[requestId] || null);
    },
    httpResults: function () { return clone(snapshot().httpResults || {}); },

    // ---- Write API (record intents) --------------------------------------
    addTodo: function (spec) { return intent('addTodo', spec); },
    updateTodo: function (id, patch) {
      var args = Object.assign({}, patch || {}, { id: id });
      return intent('updateTodo', args);
    },
    deleteTodo: function (id) { return intent('deleteTodo', { id: id }); },
    toggleTodo: function (id) { return intent('toggleTodo', { id: id }); },
    toggleImportant: function (id) { return intent('toggleImportant', { id: id }); },
    toggleMyDay: function (id) { return intent('toggleMyDay', { id: id }); },
    addStep: function (todoId, title) { return intent('addStep', { todoId: todoId, title: title }); },
    toggleStep: function (todoId, stepId) { return intent('toggleStep', { todoId: todoId, stepId: stepId }); },
    deleteStep: function (todoId, stepId) { return intent('deleteStep', { todoId: todoId, stepId: stepId }); },

    addList: function (name, opts) {
      return intent('addList', Object.assign({ name: name }, opts || {}));
    },
    renameList: function (id, name) { return intent('renameList', { id: id, name: name }); },
    deleteList: function (id) { return intent('deleteList', { id: id }); },

    logMinutes: function (category, minutes, opts) {
      return intent('logMinutes', Object.assign({ category: category, minutes: minutes }, opts || {}));
    },
    // 2.1: record a time span (what was done between which hours).
    // args: { category, startAt 'HH:MM', endAt 'HH:MM', date?, note?, todoId? }.
    logSession: function (entry) { return intent('logSession', entry || {}); },
    deleteSessionLog: function (id) { return intent('deleteSessionLog', { id: id }); },
    setThemeMode: function (value) { return intent('setThemeMode', { value: value }); },
    setLocale: function (value) { return intent('setLocale', { value: value }); },
    setConfirmBeforeDelete: function (value) { return intent('setConfirmBeforeDelete', { value: value }); },
    setWeekStartsOnMonday: function (value) { return intent('setWeekStartsOnMonday', { value: value }); },
    setShowEmptySmartLists: function (value) { return intent('setShowEmptySmartLists', { value: value }); },
    setNotificationsEnabled: function (value) { return intent('setNotificationsEnabled', { value: value }); },

    // ---- Host capability intents -----------------------------------------
    // Toggle any plugin (including built-ins such as the statistics module).
    togglePlugin: function (id, enabled) {
      return intent('togglePlugin', { id: id, enabled: enabled });
    },
    // Navigation: open a smart list, a custom list or a task editor.
    openSmartList: function (key) { return intent('openSmartList', { key: key }); },
    openList: function (listId) { return intent('openList', { listId: listId }); },
    openTask: function (taskId) { return intent('openTask', { taskId: taskId }); },
    // v2: open the new-task composer sheet (optionally pre-filled).
    openCompose: function (opts) {
      return intent('openCompose', opts || {});
    },
    // Clear an "unassigned" task back to the Tasks smart list.
    clearList: function (taskId) { return intent('clearList', { taskId: taskId }); },

    // ---- Native OAuth / deep-link (2.2) -----------------------------------
    // Ask the host to open the system browser for an authorization flow.
    // spec: { clientId, authUrl, redirectScheme, redirectPath?, state?,
    //         scope?, pluginId?, extraParams? }. Returns {op, ok:true}; the
    // request id (the supplied state or a generated one) can be used with
    // oauthResult(id) once the redirect callback arrives.
    startOAuth: function (spec) { return intent('startOAuth', spec || {}); },
    // Consume a stored OAuth result so its code cannot be replayed.
    consumeOAuth: function (requestId) { return intent('consumeOAuth', { requestId: requestId }); },

    // ---- Controlled HTTP gateway (2.3, legacy) ---------------------------
    // Ask the host to perform an HTTPS request through the controlled gateway.
    // spec: { requestId, url, method?, headers?, body? }. Returns {op, ok:true}
    // immediately; the response is delivered later via httpResult(requestId).
    // The request is rejected unless the built-in Network Module is enabled.
    httpRequest: function (spec) { return intent('httpRequest', spec || {}); },
    // Consume a stored HTTP result so it cannot be replayed.
    consumeHttp: function (requestId) { return intent('consumeHttp', { requestId: requestId }); }
  };

  // ---- Namespaced API (2.4) ------------------------------------------------
  // A cleaner, consistent surface layered on top of the flat methods. To stay
  // backward compatible, a namespace whose name collides with an existing flat
  // method is itself a callable function (JS functions are objects): e.g.
  // `smart(key)` still works AND `smart.tasks()` is available. Reads are
  // synchronous clones; writes are intents; net.fetch returns a real Promise
  // driven by the host gateway.
  function attach(target, name, fn) { target[name] = fn; return fn; }

  // tasks: legacy `tasks(key)` = smart list "tasks"; namespace adds .all/.get/...
  attach(api.tasks, 'all', function () { return clone(snapshot().tasks || []); });
  attach(api.tasks, 'get', function (id) { return clone(byId(snapshot().tasks || [], id)); });
  attach(api.tasks, 'inList', function (listId) { return api.tasksInList(listId); });
  attach(api.tasks, 'add', function (spec) { return api.addTodo(spec); });
  attach(api.tasks, 'update', function (id, patch) { return api.updateTodo(id, patch); });
  attach(api.tasks, 'remove', function (id) { return api.deleteTodo(id); });
  attach(api.tasks, 'toggle', function (id) { return api.toggleTodo(id); });

  // lists: new namespace object (no flat `lists` method existed).
  api.lists = {
    all: function () { return api.allLists(); },
    get: function (id) { return api.list(id); },
    add: function (name, opts) { return api.addList(name, opts); },
    rename: function (id, name) { return api.renameList(id, name); },
    remove: function (id) { return api.deleteList(id); }
  };
  // smart: legacy `smart(key)` preserved; namespace adds named helpers.
  attach(api.smart, 'myDay', function () { return api.smart('myDay'); });
  attach(api.smart, 'important', function () { return api.smart('important'); });
  attach(api.smart, 'planned', function () { return api.smart('planned'); });
  attach(api.smart, 'tasks', function () { return api.smart('tasks'); });
  attach(api.smart, 'get', function (key) { return api.smart(key); });
  // stats: legacy `stats()` preserved; namespace adds get/sessions/logSpan.
  attach(api.stats, 'get', function () { return api.stats(); });
  attach(api.stats, 'sessions', function () { return api.sessions(); });
  attach(api.stats, 'logSpan', function (entry) { return api.logSession(entry); });
  // settings: legacy `settings()` preserved.
  attach(api.settings, 'get', function () { return api.settings(); });
  // plugins: legacy `plugins()` preserved.
  attach(api.plugins, 'all', function () { return api.plugins(); });
  attach(api.plugins, 'toggle', function (id, enabled) { return api.togglePlugin(id, enabled); });

  api.nav = {
    openList: function (id) { return api.openList(id); },
    openTask: function (id) { return api.openTask(id); },
    openCompose: function (opts) { return api.openCompose(opts); },
    openSmartList: function (key) { return api.openSmartList(key); }
  };
  // Network: net.fetch delegates to the shim's gateway-backed global fetch,
  // so there is exactly one proxy to the host gateway.
  api.net = {
    fetch: function (url, opts) {
      if (typeof fetch === 'function') return fetch(url, opts);
      return intent('netFetch', Object.assign({ url: url }, opts || {}));
    },
    request: function (spec) { return api.httpRequest(spec); },
    result: function (requestId) { return api.httpResult(requestId); },
    results: function () { return api.httpResults(); },
    consume: function (requestId) { return api.consumeHttp(requestId); }
  };
  api.auth = {
    authorize: function (spec) { return api.startOAuth(spec); },
    result: function (requestId) { return api.oauthResult(requestId); },
    results: function () { return api.oauthResults(); },
    consume: function (requestId) { return api.consumeOAuth(requestId); }
  };

  global.TodoBridge = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
