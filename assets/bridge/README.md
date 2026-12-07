# Plugin protocol

A plugin is a plain directory with a standard `package.json`. Plugins are
either installed by the user or **built-in**: the app bundles a small set of
built-in plugins under `assets/plugins/`. That set can grow over time, so see
the manifest files in that folder (or `PluginManager.builtinFolders`) for the
current list rather than relying on prose. Built-ins may contribute home
cards, the pull-down quick-action tray, or act as switch-only capability
plugins that gate traffic.
Built-ins follow the exact same manifest, runtime and API path as installed
plugins — they are only different in policy: they are pre-bundled, their
initial state comes from `todoPlugin.defaultEnabled`, they can be toggled
on/off, and cannot be uninstalled (the uninstall button is disabled). This
means the app's own features are built with the same public API available to
any third-party plugin. `defaultEnabled` defaults to `false` when omitted.
Ready-made plugins live in
[To-Do-plugins](https://github.com/url9/To-Do-plugins). Installed plugin files
are stored in the app's local preferences, so the runtime never touches the
filesystem path provider.

## Layout

```
plugins/<id>/
├── package.json
├── index.js
└── README.md
```

For import, pack the directory as `.zip` or `.tgz`, or import a single `.js`
file (which becomes a minimal plugin with an auto-generated manifest).

## package.json

Standard npm fields plus a `todoPlugin` section:

```json
{
  "name": "todo-example",
  "version": "0.1.0",
  "main": "index.js",
  "todoPlugin": {
    "id": "example",
    "displayName": { "en": "Example", "zh": "示例" },
    "contributes": {
      "tabs": [
        {
          "id": "example",
          "title": { "en": "Example", "zh": "示例" },
          "icon": "extension"
        }
      ],
      "goals": [
        {
          "id": "focus",
          "category": "focus",
          "weeklyMinutes": 600,
          "title": { "en": "Deep work", "zh": "深度专注" },
          "hint": { "en": "Build, read, refactor.", "zh": "动手、阅读、重构。" }
        }
      ],
      "quickActions": [
        {
          "id": "focus-action",
          "title": { "en": "Focus 90m", "zh": "专注 90 分钟" },
          "category": "focus",
          "estimatedMinutes": 90,
          "presetTitle": "Focus session"
        }
      ]
    }
  }
}
```

- `contributes.tabs` — adds a navigation tab. Its `id` and `icon` are plugin
  defined; the tab renders the plugin's `goals`.
- `contributes.goals` — weekly goals shown in the plugin's tab. `category` is
  a free-form key used to match logged minutes.
- `contributes.quickActions` — shortcuts in the home pull-down tray. Each has
  `id`, a localized `title`, an `icon`, and either a `handler` (v2: the host
  invokes that JS function on the plugin with `args`, giving it the full public
  API) or the legacy `category` / `estimatedMinutes` / `presetTitle` fields
  (the host creates a task). The built-in Quick Actions plugin uses handlers.
- `contributes.homeCards` — a card shown on the home screen while the plugin
  is enabled. Each entry has `id`, `handler`, `icon`, `title` and `subtitle`
  (both localized). The host renders the shell and calls `handler` through the
  bridge for the live numbers `{ done, total, progress, streakDays }`; `title`
  may contain `{date}`, replaced by the host with the current `M/d`. The
  built-in Statistics Module is exactly such a plugin.
- `contributes.tab` — `{ "handler": "tabView" }` upgrades the plugin's tab
  from plain goal cards to live content. The host calls `handler` (no payload)
  and expects:

  ```json
  {
    "goals": [
      {
        "id": "exercise",
        "category": "exercise",
        "minutes": { "value": 45, "target": 180, "week": [0, 30, 0, 15, 0, 0, 0] },
        "tasks": { "done": 2, "total": 5 },
        "streakDays": 3
      }
    ],
    "board": {
      "columns": [
        { "id": "today", "tasks": [ { "id": "t1", "title": "Stretch", "done": false, "isImportant": false, "myDay": true, "estimatedMinutes": 15, "loggedMinutes": 0, "dueAt": null, "category": "exercise", "listId": "" } ] },
        { "id": "upcoming", "tasks": [] },
        { "id": "done", "tasks": [] }
      ]
    }
  }
  ```

  `minutes.week` holds the last seven days of logged minutes, oldest first.
  The host renders one compact card per goal (value/target, progress bar,
  activity strip, streak badge, `tasks` completion line) and a kanban board
  from `board.columns`; column `id`s `today`/`upcoming`/`done` are localized
  by the host, task items are full task JSON so tapping one opens the editor.
  When the handler fails or returns nothing, the tab falls back to the
  manifest goal cards.

  The host invokes the handler with a `{ month: 'YYYY-MM' }` payload (current
  month by default; the tab has month-switching arrows). Two optional
  sections extend the tab:

  ```json
  {
    "timeline": {
      "spans": [ { "id": "s1", "startAt": "09:00", "endAt": "10:30", "minutes": 90, "category": "programming", "note": "refactor", "todoId": null } ],
      "categories": [ { "id": "programming", "title": "深度编程" } ],
      "addHandler": "logSpan",
      "deleteHandler": "deleteSpan"
    },
    "calendar": {
      "month": "2026-12",
      "days": [ { "date": "2026-12-04", "minutes": 214, "achieved": true, "today": true, "future": false } ],
      "achieved": 3,
      "tracked": 4
    }
  }
  ```

  `timeline.spans` renders today's time-line rows; when `addHandler` is set
  the host shows a "log a time span" form (category chips from
  `timeline.categories`, start/end time pickers, optional note) that invokes
  the handler with `{ category, startAt, endAt, note }`; `deleteHandler`
  receives `{ id }`. `calendar.days` is one entry per day of the month the
  payload requested (`achieved` decides the fill, `future` dims the cell);
  the host renders the month grid with weekday headers honouring the user's
  week-start preference plus an `achievedSummary` line.

Categories are free-form strings chosen by the plugin; the core app adds no
domain-specific categories.

Supported `icon` values: `auto_graph`, `today`, `checklist`, `school`,
`fitness_center`, `code`, `bolt`, `book`, `translate` (unknown values fall back
to `extension`).

## index.js

A CommonJS module. `assets/bridge/node-shim.js` supplies `module`, `exports`,
`process`, `require` and timer stubs before the script runs.

```js
module.exports = {
  describe: function () {
    return { contributes: {} };
  },
  onEvent: function (event) {
    var todo = require('todo');
    // ... use the host API ...
    return { received: event.type };
  }
};
```

Handlers take one JSON object and return JSON. The Dart↔JS boundary is
synchronous and crash-safe: a plugin never calls Dart directly. It reads a
snapshot and records **intents** that the host validates and applies after the
handler returns. A throwing or malformed plugin cannot corrupt host state.

## Host API — `require('todo')` (v3.3)

`require('todo')` always returns the bridge object (in a plain script it is an
empty stub; the host injects the real bridge before every handler call).

**API 3.0 is a breaking release.** The flat method surface (`todo.allTasks()`,
`todo.addTodo()`, `todo.httpRequest()`, ...) is **gone**. Everything lives under
a namespace. Read methods return plain values cloned from the snapshot at the
start of the handler call (consistent within one handler). Write methods enqueue
a declarative intent that the host validates and applies after the handler
returns; each returns `{ op, ok: true }`.

### Namespaces at a glance

| Namespace | Members |
| --- | --- |
| `tasks` | `all`, `get`, `inList`, `today`, `add`, `update`, `remove`, `toggle`, `toggleImportant`, `toggleMyDay`, `addStep`, `toggleStep`, `removeStep` |
| `lists` | `unassignedId`, `inboxId`, `all`, `get`, `add`, `rename`, `remove` |
| `smart` | `myDay`, `important`, `planned`, `tasks`, `get` |
| `stats` | `get`, `sessions`, `sessionLog`, `logSpan`, `logMinutes`, `removeSpan` |
| `settings` | `get`, `setThemeMode`, `setLocale`, `setConfirmBeforeDelete`, `setWeekStartsOnMonday`, `setShowEmptySmartLists`, `setNotificationsEnabled` |
| `plugins` | `all`, `homeCards`, `quickActions`, `toggle`, `setContributions` (API 3.2) |
| `nav` | `openList`, `openTask`, `openCompose`, `openSmartList`, `clearList`, `openStorage` (API 3.3) |
| `net` | `fetch`, `batch`, `stream`, `result`, `results`, `consume`, `cancel`, `cancelAll` |
| `auth` | `authorize`, `result`, `results`, `consume` |
| `storage` | `get`, `put`, `remove` (API 3.1); `cacheGet`, `cachePut`, `cacheRemove`, `info`, `admin` (API 3.3) |

The top-level `version` string is the host API version (`3.3.0`), on its own
semantic-version track independent of the app version.

### Tasks & lists (namespace `tasks` / `lists`)

| Method | Intent op | Returns / effect |
| --- | --- | --- |
| `tasks.all()` | — | `Todo[]` — all tasks, including done and unassigned. |
| `tasks.get(id)` | — | `Todo?` by id. |
| `tasks.inList(listId)` | — | Tasks in a specific list. |
| `tasks.today()` | — | Tasks due today or created today. |
| `tasks.add(spec)` | `addTodo` | Create a task. `spec`: `title` (required), `note`, `priority`, `isImportant`, `myDay`, `dueAt`, `reminderAt`, `repeat`, `listId`, `estimatedMinutes`, `pluginId`, `meta`. |
| `tasks.update(id, patch)` | `updateTodo` | Patch a task (`dueAt`/`reminderAt: null` clears). |
| `tasks.remove(id)` | `deleteTodo` | Delete a task. |
| `tasks.toggle(id)` | `toggleTodo` | Toggle completion (recurring tasks spawn the next occurrence). |
| `tasks.toggleImportant(id)` | `toggleImportant` | Toggle the star flag. |
| `tasks.toggleMyDay(id)` | `toggleMyDay` | Toggle "My Day". |
| `tasks.addStep(todoId, title)` | `addStep` | Add a subtask step. |
| `tasks.toggleStep(todoId, stepId)` | `toggleStep` | Toggle a step. |
| `tasks.removeStep(todoId, stepId)` | `deleteStep` | Remove a step. |
| `lists.unassignedId()` / `lists.inboxId()` | — | Sentinel id for unassigned tasks / the Inbox list id. |
| `lists.all()` / `lists.get(id)` | — | All lists / one list by id. |
| `lists.add(name, opts?)` | `addList` | Create a list. `opts`: `icon`. |
| `lists.rename(id, name)` | `renameList` | Rename a list. |
| `lists.remove(id)` | `deleteList` | Delete a list; its tasks become unassigned ("Tasks"). |

A `Todo` object has: `id`, `title`, `note`, `category`, `priority`, `done`,
`isImportant`, `myDay`, `createdAt`, `dueAt`, `reminderAt`, `repeat`, `steps`,
`listId`, `completedAt`, `estimatedMinutes`, `loggedMinutes`, `pluginId`, `meta`.
Smart lists (`smart.*`) are views, not storage: a task created from
`smart.myDay()` is still unassigned and appears in both "My Day" and "Tasks".

### Stats & settings

| Method | Intent op | Effect |
| --- | --- | --- |
| `stats.get()` / `stats.sessions()` / `stats.sessionLog()` | — | `streakDays`/counts, logged minutes keyed by `'<date>|<category>'`, time spans. |
| `stats.logSpan(entry)` | `logSession` | Record a span: `{ category, startAt 'HH:MM', endAt 'HH:MM', date?, note?, todoId? }`. |
| `stats.logMinutes(category, minutes, opts?)` | `logMinutes` | Log focus time (`opts.todoId`). |
| `stats.removeSpan(id)` | `deleteSessionLog` | Remove a span and reverse its minutes. |
| `settings.get()` | — | Theme, language and toggles. |
| `settings.setThemeMode(v)` / `setLocale(v)` / `setConfirmBeforeDelete(b)` / `setWeekStartsOnMonday(b)` / `setShowEmptySmartLists(b)` / `setNotificationsEnabled(b)` | matching `set*` | Persist a preference. |

### Plugins & navigation

| Method | Intent op | Effect |
| --- | --- | --- |
| `plugins.all()` / `plugins.homeCards()` / `plugins.quickActions()` | — | Installed + built-in plugins / contributions from enabled plugins. |
| `plugins.toggle(id, enabled?)` | `togglePlugin` | Enable/disable any plugin, including built-ins. Omitted `enabled` flips it. |
| `nav.openSmartList(key)` / `openList(id)` / `openTask(id)` / `openCompose(opts?)` / `clearList(taskId)` | matching | Navigate or move a task back to unassigned. |

### Controlled true-async network (namespace `net`)

A handler **may be `async`**; `await` and `Promise` work. The runtime is created
with `xhr: false`, so flutter_js's native fetch/XHR polyfills never load —
Promise and async generators come from QuickJS itself. Every network primitive
below **never opens a socket itself**: it enqueues an intent and the Dart host
performs it through the **single** `HttpGateway`, then drives the result back
into JS.

```js
var todo = require('todo');
module.exports.load = async function () {
  // Single request -> Promise<Response>
  var res = await todo.net.fetch('https://api.example.com/me',
                                 { headers: { Authorization: 'Bearer ...' } });
  if (!res.ok) return { error: res.status };
  var me = await res.json();

  // Parallel fan-out -> Promise<Response[]> (same gateway, ordered result)
  var pages = await todo.net.batch([
    { url: 'https://api.example.com/a' },
    { url: 'https://api.example.com/b' }
  ]);

  // Chunked / SSE stream -> AsyncIterable<string>
  var text = '';
  for await (var chunk of todo.net.stream('https://api.example.com/events')) {
    text += chunk;
  }
  return { name: me.name, pages: pages.length, text: text };
};
```

| Method | Returns / intent | Description |
| --- | --- | --- |
| `net.fetch(url, opts?)` | `Promise<Response>` / `netFetch` | One request. `opts`: `method`, `headers`, `body`. `Response`: `ok`, `status`, `body`, `text()`, `json()`. |
| `net.batch(requests)` | `Promise<Response[]>` / many `netFetch` | Parallel requests, result in input order. Items are URL strings or `{ url, method?, headers?, body? }`. Capped by `kHandlerTimeout`. |
| `net.stream(url, opts?)` | `AsyncIterable<string>` / `netStream` | Chunked/SSE stream; each `for await` step yields a decoded text chunk until done. |
| `net.cancel(requestId)` | `{op,ok}` / `netCancel` | Abort one in-flight fetch/stream: rejects its Promise and closes its stream. |
| `net.cancelAll()` | `{op,ok}` / `netCancelAll` | Abort all in-flight network work in this handler. |
| `net.result(id)` / `net.results()` / `net.consume(id)` | read / `consumeHttp` | Inspect (and consume) completed two-phase results in the snapshot. |

**Permissions stay welded to the gateway.** There is no bypass:

- `XMLHttpRequest`, `WebSocket`, `EventSource` and `navigator.sendBeacon` are
  trapped — QuickJS has no DOM, so `Image.src` / `<script>` cannot exist either.
- JavaScript has no MethodChannel to reach the platform.
- Native fetch/XHR polyfills are disabled at construction (`xhr:false`).

**Turning the Network Module off rejects every in-flight Promise** with
`gateway disabled`, cancels all requests, and closes every stream: the sandbox
instantly becomes purely local. A handler awaiting `fetch()` simply throws
(catch it or let the host record the error). A 30s upper bound
(`kHandlerTimeout`) prevents a handler awaiting a never-settling Promise from
hanging the app. The gateway still enforces HTTPS + the user's host allow-list
(configured in Settings while the module is on), timeout and body cap.

Installing plugins from npm is a host action initiated by the user — not
plugin traffic — and is intentionally out of scope of this gateway.

### Dynamic contributions (API 3.2)

Contributions are no longer limited to the static `package.json` manifest. A
plugin can declare its contributions in JS from the `describe()` handler
(`return { contributes: { quickActions: [...], homeCards: [...], goals: [...], tabs: [...], settingsEntries: [...] } }`),
which the host calls at load as a baseline; it can also replace them at runtime:

```js
var todo = require('todo');
// Replace only the listed types; an empty array withdraws that type.
todo.plugins.setContributions({
  quickActions: [{ id: 'x', title: { en: 'X', zh: 'X' }, icon: 'bolt', handler: 'run' }],
  homeCards: []
});
```

- `plugins.setContributions(partial)` applies a `setContributions` intent. Only
  `quickActions` / `homeCards` / `goals` / `tabs` / `settingsEntries` (API 3.3)
  are accepted; each must be an array of objects. The host stamps the calling
  plugin id, so a plugin can only change its own contributions.
- `settingsEntries` are list items at the top of the Settings page. Each entry
  is `{ id, title: {en,zh}, icon, handler }`; tapping it invokes `handler` on
  the owning plugin through the bridge. The built-in Storage Module uses this
  to contribute the "Storage" entry, which calls `nav.openStorage()`.
- The tray, home cards, tabs, Settings entries and the plugin screen's
  contribution counts all read the live value (override, else `describe()`
  baseline, else manifest).
- Overrides persist across reloads, app-data import/export and uninstall; the
  `describe()` baseline is refreshed each launch so a plugin shipping with a
  new app version picks up its new declaration. A persisted
  `setContributions()` override takes priority over that baseline.
- The built-in Quick Actions plugin (v1.1.0) uses this to add a shortcut while
  the Statistics module is on and refresh the tray immediately on toggle.

### Per-plugin storage & cache (namespace `storage`, API 3.1/3.3)

A plugin can persist one isolated **data** document and one isolated **cache**
document across handler calls and app restarts. This is the storage primitive
behind editable goals/habits/schedules; the host stays generic and knows
nothing about the data's meaning.

- `todo.storage.get()` / `put(document)` / `remove()` — read / replace / clear
  the data document (`storagePut` / `storageRemove` intents).
- `todo.storage.cacheGet()` / `cachePut(document)` / `cacheRemove()` — the same
  operations on the cache document (`storageCachePut` / `storageCacheRemove`).
  Cache counts as part of "data" in the Storage UI but can be cleared on its
  own.
- `todo.storage.info()` — a **clone** of caller-scoped management info: global
  `totalLimitBytes` / `minQuotaBytes` / `defaultQuotaBytes` / `totalUsageBytes`
  / `totalQuotaBytes`, plus this plugin's own row in `overview`.
- `todo.storage.admin.overview()` / `setQuota(pluginId, bytes)` /
  `clearCache(pluginId)` — privileged management surface; the host accepts
  these intents **only** from `builtin.storage` (the Storage Module). Every
  other caller is rejected host-side, never trusted by a JS check.

**Quota model.** The 500 MB (`500 × 1024 × 1024` bytes) budget is shared by
installed, non-built-in plugins and split equally by default. Built-ins are
host functionality: they neither take a share nor appear in the Storage UI.
A plugin's data + cache may not exceed its quota; changing a quota is rejected
if the sum across all external plugins would exceed 500 MB. Sizes are shown
with insignificant trailing zeros removed (`475.10 → 475.1`,
`475.00 → 475`).

Isolation is host-enforced: before each handler the runtime strips the global
`pluginStorage` / `pluginCache` maps and the management `storage` subtree from
the snapshot, injecting **only the calling plugin's** documents as
`__TODO_STORAGE__` / `__TODO_STORAGE_CACHE__` and a caller-scoped
`__TODO_STORAGE_INFO__` (the full overview only for `builtin.storage`). The
caller id is stamped by the host when an intent is applied, so a plugin cannot
forge `__pluginId` to write another plugin's slot, quota or cache. Documents
and quotas survive reload, app-data import/export and plugin uninstall. Storage
is local — it uses no network and is unaffected by the Network Module switch.

### Native OAuth / deep-link (namespace `auth`)

Plugins that need authorization drive a native browser flow entirely through
the bridge — no direct Dart or platform-channel access:

1. `todo.auth.authorize({ clientId, authUrl, redirectScheme, state?, scope?, ... })`
   makes the host build the URL (`response_type=code`, `client_id`,
   `redirect_uri`, `state`, `scope`) and open the **system browser** (never an
   in-app WebView — the auth page is untrusted plugin input).
2. The provider redirects to `todobridge://oauth?code=...&state=...`;
   Android's `MainActivity` intercepts the custom scheme via `onNewIntent`
   and forwards the URI to Dart over an EventChannel.
3. The host parses `code`/`state`, matches `state` against the pending request
   (forged callbacks are discarded), stores the result in the snapshot.
4. A later handler reads `todo.auth.result(requestId)` / `auth.results()` and
   calls `todo.auth.consume(requestId)` so the code cannot be replayed.

OAuth uses the system browser and is not part of the HTTP gateway; disabling
the Network Module does not cancel a browser flow already in progress, but
callbacks with an unknown/mismatched state are still discarded.

The legacy flat API and two-phase helpers (`todo.httpRequest`, `todo.startOAuth`,
`todo.allTasks`, ...) were **removed in 3.0**. Unknown ops, missing args and
failing plugins are ignored by the host; a handler's JSON return value is
passed back untouched.

### Example

```js
var todo = require('todo');

module.exports = {
  describe: function () { return { contributes: {} }; },
  planFocus: function (input) {
    var title = input.title || 'Focus session';
    todo.tasks.add({
      title: title, myDay: true, isImportant: true,
      listId: todo.lists.unassignedId(),
      meta: { pluginCategory: 'focus' }
    });
    return { planned: title, myDayBefore: todo.smart.myDay().length };
  },
  progress: function () {
    var s = todo.stats.get();
    return { done: s.doneTasks, open: s.openTasks };
  },
  todayMinutes: function () {
    var key = new Date().toISOString().slice(0, 10);
    var total = 0;
    var sessions = todo.stats.sessions();
    for (var k in sessions) {
      if (k.indexOf(key) === 0 && k.slice(key.length + 1) === 'focus') total += sessions[k];
    }
    return { minutes: total };
  }
};
```

The host invokes handlers through `AppState.invokePlugin(pluginId, handler,
payload)`, which applies all queued intents and returns
`PluginInvokeResult { data, applied, results }`.

## Install methods

| Method | Input | Result |
| --- | --- | --- |
| File import | `.js`, `.zip`, `.tgz` | Files read into local preferences |
| npm-style | package name or tarball URL | Registry metadata → tarball → extracted |

`npm install` compatibility means standard `package.json` metadata and tarball
layout are understood. A full Node binary is not shipped; the shim provides
the Node-like globals declarative plugins need.
