/*
 * TodoBridge — the host API exposed to plugins via require('todo').
 *
 * Injected into the QuickJS runtime by PluginRuntime before a plugin handler
 * runs. It reads from a snapshot the host injects as __TODO_SNAPSHOT__ and
 * records writes as declarative intents in __TODO_INTENTS__, which the host
 * applies to the real AppState after the handler returns.
 *
 * API 3.0 is a BREAKING release: the flat method surface is gone. Everything
 * lives under a namespace (tasks/lists/smart/stats/settings/plugins/nav/net/
 * auth/storage). Reads are synchronous clones; writes are intents; net.* async
 * methods return real Promises / AsyncIterables driven by the single host
 * gateway. API 3.1 adds the storage namespace: one isolated JSON document per
 * plugin, injected as __TODO_STORAGE__ and written through intents. API 3.2
 * makes contributions dynamic: plugins can replace their own quickActions /
 * homeCards / goals / tabs / settingsEntries at runtime via
 * plugins.setContributions(). API 3.3 adds cache documents, quota/usage info
 * (storage.info) and a privileged storage.admin surface for the Storage Module:
 * every capability the host uses to manage storage is exposed through the
 * same public API, with the host stamping caller identity so no plugin can
 * touch another plugin's data, quota or cache.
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

  // net.fetch / net.batch delegate to the shim's gateway-backed global fetch,
  // so there is exactly one proxy to the host gateway.
  function netFetch(url, opts) {
    if (typeof fetch === 'function') return fetch(url, opts);
    return intent('netFetch', Object.assign({ url: url }, opts || {}));
  }
  function netBatch(requests) {
    var list = requests instanceof Array ? requests : [];
    return Promise.all(list.map(function (spec) {
      if (typeof spec === 'string') return netFetch(spec);
      return netFetch(spec && spec.url, spec);
    }));
  }

  var api = {
    // Host API version. 3.0 removed the flat surface; 3.1 adds per-plugin
    // storage; 3.2 makes contributions dynamic; 3.3 adds cache docs, quota
    // info and a privileged storage.admin surface (all non-breaking).
    version: '3.3.0',

    // ---- Tasks ------------------------------------------------------------
    tasks: {
      all: function () { return clone(snapshot().tasks || []); },
      get: function (id) { return clone(byId(snapshot().tasks || [], id)); },
      inList: function (listId) {
        return where(snapshot().tasks || [], function (t) { return t.listId === listId; }).map(clone);
      },
      today: function () { return clone(snapshot().todayTasks || []); },
      add: function (spec) { return intent('addTodo', spec); },
      update: function (id, patch) {
        return intent('updateTodo', Object.assign({}, patch || {}, { id: id }));
      },
      remove: function (id) { return intent('deleteTodo', { id: id }); },
      toggle: function (id) { return intent('toggleTodo', { id: id }); },
      toggleImportant: function (id) { return intent('toggleImportant', { id: id }); },
      toggleMyDay: function (id) { return intent('toggleMyDay', { id: id }); },
      addStep: function (todoId, title) { return intent('addStep', { todoId: todoId, title: title }); },
      toggleStep: function (todoId, stepId) { return intent('toggleStep', { todoId: todoId, stepId: stepId }); },
      removeStep: function (todoId, stepId) { return intent('deleteStep', { todoId: todoId, stepId: stepId }); }
    },

    // ---- Lists ------------------------------------------------------------
    lists: {
      unassignedId: function () {
        return snapshot().unassignedListId != null ? snapshot().unassignedListId : '';
      },
      inboxId: function () { return snapshot().inboxListId || 'inbox'; },
      all: function () { return clone(snapshot().lists || []); },
      get: function (id) { return clone(byId(snapshot().lists || [], id)); },
      add: function (name, opts) { return intent('addList', Object.assign({ name: name }, opts || {})); },
      rename: function (id, name) { return intent('renameList', { id: id, name: name }); },
      remove: function (id) { return intent('deleteList', { id: id }); }
    },

    // ---- Smart lists ------------------------------------------------------
    smart: {
      myDay: function () { return api.smart.get('myDay'); },
      important: function () { return api.smart.get('important'); },
      planned: function () { return api.smart.get('planned'); },
      tasks: function () { return api.smart.get('tasks'); },
      get: function (key) {
        var map = snapshot().smartLists || {};
        return clone(map[key] || []);
      }
    },

    // ---- Statistics -------------------------------------------------------
    stats: {
      get: function () { return clone(snapshot().stats || {}); },
      sessions: function () { return clone(snapshot().sessions || {}); },
      sessionLog: function () { return clone(snapshot().sessionLog || []); },
      logSpan: function (entry) { return intent('logSession', entry || {}); },
      logMinutes: function (category, minutes, opts) {
        return intent('logMinutes', Object.assign({ category: category, minutes: minutes }, opts || {}));
      },
      removeSpan: function (id) { return intent('deleteSessionLog', { id: id }); }
    },

    // ---- Settings ---------------------------------------------------------
    settings: {
      get: function () { return clone(snapshot().settings || {}); },
      setThemeMode: function (value) { return intent('setThemeMode', { value: value }); },
      setLocale: function (value) { return intent('setLocale', { value: value }); },
      setConfirmBeforeDelete: function (value) { return intent('setConfirmBeforeDelete', { value: value }); },
      setWeekStartsOnMonday: function (value) { return intent('setWeekStartsOnMonday', { value: value }); },
      setShowEmptySmartLists: function (value) { return intent('setShowEmptySmartLists', { value: value }); },
      setNotificationsEnabled: function (value) { return intent('setNotificationsEnabled', { value: value }); }
    },

    // ---- Plugins ----------------------------------------------------------
    plugins: {
      all: function () { return clone(snapshot().plugins || []); },
      homeCards: function () { return clone(snapshot().homeCards || []); },
      quickActions: function () { return clone(snapshot().quickActions || []); },
      toggle: function (id, enabled) { return intent('togglePlugin', { id: id, enabled: enabled }); },
      // Replace this plugin's own runtime contributions. The partial object may
      // contain quickActions / homeCards / goals / tabs arrays; only the keys
      // present are replaced, others keep their manifest or prior values. Pass
      // an empty array to withdraw a contribution type. The host stamps the
      // calling plugin id, so a plugin can never edit another's contributions.
      setContributions: function (partial) {
        return intent('setContributions', { contributions: partial || {} });
      }
    },

    // ---- Navigation -------------------------------------------------------
    nav: {
      openList: function (id) { return intent('openList', { listId: id }); },
      openTask: function (id) { return intent('openTask', { taskId: id }); },
      openCompose: function (opts) { return intent('openCompose', opts || {}); },
      openSmartList: function (key) { return intent('openSmartList', { key: key }); },
      clearList: function (taskId) { return intent('clearList', { taskId: taskId }); },
      // Opens the Storage Module management page. The host routes it to the
      // Settings tab; available to any plugin through the public API.
      openStorage: function () { return intent('openStorage', {}); }
    },

    // ---- Controlled network (gateway-backed, async) ----------------------
    net: {
      // Promise<Response>
      fetch: function (url, opts) { return netFetch(url, opts); },
      // Promise<Response[]> — parallel, all through the same gateway
      batch: function (requests) { return netBatch(requests); },
      // AsyncIterable<string> — chunked/SSE stream through the gateway
      stream: function (url, opts) {
        if (typeof __todoStream === 'function') return __todoStream(url, opts);
        return { next: function () { return Promise.resolve({ done: true }); } };
      },
      result: function (requestId) {
        var all = snapshot().httpResults || {};
        return clone(all[requestId] || null);
      },
      results: function () { return clone(snapshot().httpResults || {}); },
      consume: function (requestId) { return intent('consumeHttp', { requestId: requestId }); },
      // Abort in-flight work (also drives the gateway via netCancel intent).
      cancel: function (requestId) {
        if (typeof __todoCancel === 'function') __todoCancel(requestId);
        return intent('netCancel', { requestId: requestId });
      },
      cancelAll: function () {
        if (typeof __todoCancelAll === 'function') __todoCancelAll();
        return intent('netCancelAll', {});
      }
    },

    // ---- Native OAuth / deep-link ----------------------------------------
    auth: {
      authorize: function (spec) { return intent('startOAuth', spec || {}); },
      result: function (requestId) {
        var all = snapshot().oauthResults || {};
        return clone(all[requestId] || null);
      },
      results: function () { return clone(snapshot().oauthResults || {}); },
      consume: function (requestId) { return intent('consumeOAuth', { requestId: requestId }); }
    },

    // ---- Per-plugin persistent storage (API 3.1+) ------------------------
    storage: {
      // The host injects ONLY this plugin's document as __TODO_STORAGE__ (a
      // plain object literal). Reads return a clone so a plugin cannot mutate
      // the injected object in place and bypass the intent-based write path.
      get: function () {
        var doc = (typeof __TODO_STORAGE__ === 'object' && __TODO_STORAGE__)
          ? __TODO_STORAGE__ : {};
        return clone(doc);
      },
      // Whole-document replacement. The host enforces the quota and stamps
      // the caller identity; a plugin cannot write into another plugin's slot.
      put: function (document) { return intent('storagePut', { document: document || {} }); },
      remove: function () { return intent('storageRemove', {}); },

      // Cache is a second isolated document per plugin. It counts as part of
      // "data" in the management UI but can be cleared independently. Same
      // caller isolation and quota accounting as the persistent document.
      cacheGet: function () {
        var doc = (typeof __TODO_STORAGE_CACHE__ === 'object' && __TODO_STORAGE_CACHE__)
          ? __TODO_STORAGE_CACHE__ : {};
        return clone(doc);
      },
      cachePut: function (document) { return intent('storageCachePut', { document: document || {} }); },
      cacheRemove: function () { return intent('storageCacheRemove', {}); },

      // Caller-scoped management info: global limits plus this plugin's own
      // quota/usage. The overview row list is included only for the Storage
      // Module (the host decides; see PluginRuntime).
      info: function () {
        var info = (typeof __TODO_STORAGE_INFO__ === 'object' && __TODO_STORAGE_INFO__)
          ? __TODO_STORAGE_INFO__ : {};
        return clone(info);
      },

      // Privileged surface. Every call is stamped by the host with the caller
      // id; the host rejects anything not coming from the Storage Module.
      admin: {
        overview: function () {
          var info = (typeof __TODO_STORAGE_INFO__ === 'object' && __TODO_STORAGE_INFO__)
            ? __TODO_STORAGE_INFO__ : {};
          return clone(info.overview || []);
        },
        setQuota: function (pluginId, bytes) {
          return intent('storageSetQuota', { pluginId: pluginId, bytes: bytes });
        },
        clearCache: function (pluginId) {
          return intent('storageClearCache', { pluginId: pluginId });
        }
      }
    }
  };

  global.TodoBridge = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
