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
 * touch another plugin's data, quota or cache. API 3.4 adds host capabilities
 * for real integrations (all additive): write-only `secrets` with declarative
 * `remotes` (credentials never reach JS), `crypto` (SHA-1 / HMAC-SHA1),
 * `net.fetch` binary bodies / response headers / per-request timeouts,
 * `fs` file handles (bytes stay on the host), `job` background step chains,
 * `notify` host notifications, and a `cache` alias for the second document.
 * API 3.5 closes a cross-plugin leak: completed HTTP responses and OAuth
 * results are no longer part of the shared snapshot — the host injects only the
 * caller's own bucket (__TODO_HTTP_RESULTS__ / __TODO_OAUTH_RESULTS__), and
 * consume/cancel are scoped to the calling plugin. API 3.6 changes no JS
 * surface: the host now re-checks HTTPS and the allow-list on every redirect
 * hop, so an approved host cannot bounce a plugin into a forbidden one, hops
 * are capped, and Authorization / Cookie headers are dropped when a hop leaves
 * the original host. API 3.7 changes no JS surface either: the host runs each
 * plugin on its own isolate, so a synchronous loop can no longer freeze the app
 * and is preempted after ten seconds of JavaScript CPU time per evaluation, the
 * sandbox is discarded and the next run starts from a clean context. API 3.8
 * changes no JS surface: generic cards can opt into the home screen, carry an
 * anchor, and a tabView payload may declare a generic per-tab sidebar. API 3.9
 * changes no JS surface either: a tabView payload may declare a generic data
 * grid (plugin-supplied columns/rows/cells, opaque tone bands and row/column/
 * cell emphasis) reusing the openForm action seam. API 3.10 still changes no JS
 * surface: the generic card calendar gains a month layout and the timeline
 * section gains a today-focus header and per-span deletable flags — all payload
 * fields, all optional. API 3.11 changes no JS surface either: a generic card
 * `badges` block and host-resolved plugin image assets are added, both host-side
 * only. No require('todo') method, option or field changed.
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

  // Per-caller host state injected as plain objects/arrays by PluginRuntime.
  // The host strips every other plugin's data before injection, so these
  // helpers only ever see the calling plugin's own jobs/files/secret names.
  function ownJobs() {
    return (typeof __TODO_JOBS__ === 'object' && __TODO_JOBS__) ? __TODO_JOBS__ : {};
  }
  function ownFiles() {
    return (typeof __TODO_FILES__ === 'object' && __TODO_FILES__ instanceof Array) ? __TODO_FILES__ : [];
  }
  function ownSecretNames() {
    return (typeof __TODO_SECRETS__ === 'object' && __TODO_SECRETS__ instanceof Array) ? __TODO_SECRETS__ : [];
  }
  // Completed HTTP responses and OAuth results are injected per caller as well
  // (API 3.5). The shared tables are stripped from __TODO_SNAPSHOT__, so a
  // plugin can only ever read the requests and authorization codes it started.
  function ownHttpResults() {
    return (typeof __TODO_HTTP_RESULTS__ === 'object' && __TODO_HTTP_RESULTS__) ? __TODO_HTTP_RESULTS__ : {};
  }
  function ownOauthResults() {
    return (typeof __TODO_OAUTH_RESULTS__ === 'object' && __TODO_OAUTH_RESULTS__) ? __TODO_OAUTH_RESULTS__ : {};
  }
  function callHost(method, args) {
    if (typeof __todoCall !== 'function') {
      return Promise.reject(new Error('host call unavailable'));
    }
    return __todoCall(method, args || {});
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
    // info and a privileged storage.admin surface; 3.4 adds secrets/remotes,
    // crypto, binary net, fs handles, jobs, notifications and cache (all
    // non-breaking); 3.5 scopes HTTP results and OAuth results per plugin;
    // 3.6 re-validates every redirect host-side (no JS surface change); 3.6.1
    // fixes how host results are encoded into the sandbox (object, not string);
    // 3.7 runs each plugin on its own host isolate, so a synchronous loop is
    // preempted instead of freezing the app (no JS surface change); 3.8 adds
    // card mirrorToHome/anchor and a generic tabSidebar payload (no JS change);
    // 3.9 adds a generic data-grid section payload (no JS surface change);
    // 3.10 adds card calendar month layout + timeline today-focus/deletable —
    // all optional payload fields, still no JS surface change.
    // 3.11 adds a generic card badges block + host-resolved plugin image assets
    // — host-side only, still no JS surface change.
    version: '3.11.0',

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
      // Promise<Response> — call a remote declared in package.json
      // (todoPlugin.remotes). The host builds the URL from the declared origin,
      // injects the declared static headers and any header whose value is a
      // stored secret, and rejects any path that escapes the origin. The secret
      // values are read on the host from the keystore; JavaScript never sees
      // them.
      remote: function (remoteId, path, body, opts) {
        var args = Object.assign({ remoteId: remoteId, path: path, body: body }, opts || {});
        if (typeof __todoCall !== 'function') {
          return Promise.reject(new Error('remote calls unavailable'));
        }
        return __todoCall('remote.request', args).then(function (payload) {
          return __todoResponse(payload);
        });
      },
      // AsyncIterable<string> — chunked/SSE stream through the gateway
      stream: function (url, opts) {
        if (typeof __todoStream === 'function') return __todoStream(url, opts);
        return { next: function () { return Promise.resolve({ done: true }); } };
      },
      result: function (requestId) {
        return clone(ownHttpResults()[requestId] || null);
      },
      results: function () { return clone(ownHttpResults()); },
      consume: function (requestId) { return intent('consumeHttp', { requestId: requestId }); },
      // Abort in-flight work (also drives the gateway via netCancel intent).
      // Scoped to this plugin: another plugin's requests are never touched.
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
        return clone(ownOauthResults()[requestId] || null);
      },
      results: function () { return clone(ownOauthResults()); },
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
    },

    // ---- Cache alias (second storage document) --------------------------
    cache: {
      get: function () { return api.storage.cacheGet(); },
      put: function (document) { return intent('storageCachePut', { document: document || {} }); },
      remove: function () { return intent('storageCacheRemove', {}); }
    },

    // ---- Secrets (write-only, keystore-backed) ---------------------------
    // The host stores values in the platform keystore and never sends them
    // back. list()/has() expose names only. Declare a `remotes` entry in
    // package.json to have the host attach a secret as a request header
    // without the value ever entering JavaScript.
    secrets: {
      set: function (name, value) {
        return intent('secretsSet', { name: String(name), value: String(value) });
      },
      remove: function (name) { return intent('secretsRemove', { name: String(name) }); },
      list: function () {
        return ownSecretNames().map(function (n) { return { key: n, set: true }; });
      },
      has: function (name) {
        var names = ownSecretNames();
        for (var i = 0; i < names.length; i++) if (names[i] === name) return true;
        return false;
      }
    },

    // ---- Crypto (pure JS; strings in/out) --------------------------------
    // Only what a COS signature needs: SHA-1 and HMAC-SHA1 over strings.
    crypto: {
      hmac: function (algo, key, data, opts) {
        if (typeof __todoHmac !== 'function') throw new Error('crypto unavailable');
        return __todoHmac(algo, key, data, opts || {});
      },
      digest: function (algo, data, opts) {
        if (typeof __todoDigest !== 'function') throw new Error('crypto unavailable');
        return __todoDigest(algo, data, opts || {});
      }
    },

    // ---- File handles (bytes stay on the host) --------------------------
    // fs.pick returns handles; fs.info is a synchronous read of the injected
    // handle list; read/temp/remove are async host calls. A plugin only ever
    // holds opaque ids, never paths or bytes in the JS heap.
    fs: {
      pick: function (opts) { return callHost('fs.pick', opts || {}); },
      info: function (id) {
        var files = ownFiles();
        for (var i = 0; i < files.length; i++) {
          if (files[i] && files[i].id === id) return clone(files[i]);
        }
        return null;
      },
      read: function (id, opts) {
        return callHost('fs.read', Object.assign({ id: id }, opts || {}));
      },
      temp: function (opts) { return callHost('fs.temp', opts || {}); },
      remove: function (id) { return callHost('fs.remove', { id: id }); }
    },

    // ---- Background jobs -------------------------------------------------
    // A step chain runs on the host after the handler returns, so uploads and
    // batch imports never hit the 30s handler budget. State is mirrored into
    // the snapshot and readable with status()/list() on a later invocation.
    // Job metadata is persisted by the host; a job that was still running when
    // the app died comes back as `interrupted` and resume() continues it after
    // the steps that already produced a result (the plugin re-supplies the
    // step specs — the host never persists them).
    job: {
      start: function (spec) { return callHost('job.start', spec || {}); },
      resume: function (id, spec) {
        return callHost('job.resume', Object.assign({ id: id }, spec || {}));
      },
      status: function (id) {
        var jobs = ownJobs();
        return clone(jobs[id] || null);
      },
      list: function () { return clone(ownJobs()); },
      cancel: function (id) { return intent('jobCancel', { id: id }); }
    },

    // ---- Host capabilities (API 3.5) -------------------------------------
    // What actually works on this platform right now. `secrets` and `files`
    // are false when the keystore/picker plugin is not registered here;
    // `network` and `notifications` follow the user's switches. Probe before
    // promising a credential or a file dialog.
    capabilities: {
      get: function () { return clone(snapshot().capabilities || {}); },
      has: function (name) {
        var caps = snapshot().capabilities || {};
        return caps[name] === true;
      }
    },

    // ---- Host notifications ---------------------------------------------
    notify: {
      show: function (spec) { return intent('notifyShow', spec || {}); },
      clear: function (id) { return intent('notifyClear', { id: id }); }
    }
  };

  global.TodoBridge = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
