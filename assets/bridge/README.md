# Plugin protocol

A plugin is a plain directory with a standard `package.json`. Plugins are
either installed by the user or **built-in**: the app ships two built-in
plugins — the **Statistics Module** (`assets/plugins/stats/`, off by default)
and **Quick Actions** (`assets/plugins/quick-actions/`, on by default). Both
drive the home screen; the Quick Actions plugin owns the pull-down tray.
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

## Host API — `require('todo')`

`require('todo')` always returns the bridge object (in a plain script it is an
empty stub; the host injects the real bridge before every handler call).

### Version & identifiers

| Member | Returns | Description |
| --- | --- | --- |
| `version` | string | Host API version (`2.4.0`). The API follows its own semantic-version track, independent of the app version; 2.1 added the time-span session log, 2.2 added native OAuth / deep-link, 2.3 added the controlled HTTP gateway, 2.4 adds controlled true-async (`fetch()`/namespaces). All backwards compatible. |
| `unassignedListId()` | string | Sentinel list id for unassigned tasks (usually `''`). |
| `inboxListId()` | string | Id of the pre-seeded, deletable Inbox list. |

### Read API (synchronous, from snapshot)

Every read returns a plain value cloned from the state snapshot taken at the
start of the handler call. Within one handler the view is consistent.

| Method | Returns | Description |
| --- | --- | --- |
| `allTasks()` | Todo[] | All tasks, including done and unassigned. |
| `task(id)` | Todo? | Single task by id, or `null`. |
| `allLists()` | TodoList[] | All user lists, sorted. |
| `list(id)` | TodoList? | Single list by id, or `null`. |
| `smart(key)` | Todo[] | Tasks of a smart list: `'myDay'`, `'important'`, `'planned'`, `'tasks'`. |
| `myDay()` | Todo[] | Shortcut for `smart('myDay')`. |
| `important()` | Todo[] | Shortcut for `smart('important')`. |
| `planned()` | Todo[] | Shortcut for `smart('planned')`. |
| `tasks()` | Todo[] | Shortcut for `smart('tasks')` (unassigned tasks). |
| `tasksInList(listId)` | Todo[] | Tasks belonging to a specific list. |
| `settings()` | object | Theme, language and toggles (see below). |
| `stats()` | object | `streakDays`, `totalTasks`, `openTasks`, `doneTasks`. |
| `sessions()` | object | Logged minutes keyed by `'<date>|<category>'`. |
| `plugins()` | array | Installed + built-in plugins: `{ id, name, enabled, builtin, source }`. |
| `homeCards()` | array | Home cards from enabled plugins, each with its `pluginId`. |
| `quickActions()` (v2) | array | Quick actions from enabled plugins that populate the home pull-down tray. Each has `id`, `title`, `icon`, `handler`, `args` and `pluginId`. |
| `sessionLog()` (2.1) | array | Recorded time spans: `{ id, date, category, startAt, endAt, minutes, note, todoId? }`, oldest first. |
| `todayTasks()` | Todo[] | Tasks due today or created today. |
| `oauthResult(requestId)` (2.2) | object? | Completed OAuth result for a request: `{ requestId, state, code?, error?, ok }`, or `null` while pending. |
| `oauthResults()` (2.2) | object | All completed OAuth results keyed by request id. |
| `httpResult(requestId)` (2.3) | object? | Completed HTTP result: `{ requestId, ok, status?, body?, error? }`, or `null` while pending/blocked. |
| `httpResults()` (2.3) | object | All completed HTTP results keyed by request id. |

Smart lists are views, not storage: a task created from `myDay()` is still
unassigned and appears in both "My Day" and "Tasks" until tomorrow.

A `Todo` object has: `id`, `title`, `note`, `category`, `priority` (`low`/`normal`/`high` weight), `done`, `isImportant`, `myDay`, `createdAt`, `dueAt`, `reminderAt`, `repeat`, `steps`, `listId`, `completedAt`, `estimatedMinutes`, `loggedMinutes`, `pluginId`, `meta`.

### Write API (declarative intents)

Write methods do not mutate state immediately. They enqueue an intent that the
host applies after the handler returns. Each returns `{ op, ok: true }`.

| Method | Intent op | Effect |
| --- | --- | --- |
| `addTodo(spec)` | `addTodo` | Create a task. `spec`: `title` (required), `note`, `priority`, `isImportant`, `myDay`, `dueAt`, `reminderAt`, `repeat`, `listId`, `estimatedMinutes`, `pluginId`, `meta`. |
| `updateTodo(id, patch)` | `updateTodo` | Patch a task. Same keys as `addTodo`; `dueAt`/`reminderAt: null` clears them. |
| `deleteTodo(id)` | `deleteTodo` | Delete a task. |
| `toggleTodo(id)` | `toggleTodo` | Toggle completion (recurring tasks spawn the next occurrence). |
| `toggleImportant(id)` | `toggleImportant` | Toggle the star flag. |
| `toggleMyDay(id)` | `toggleMyDay` | Toggle "My Day". |
| `addStep(todoId, title)` | `addStep` | Add a subtask step. |
| `toggleStep(todoId, stepId)` | `toggleStep` | Toggle a step. |
| `deleteStep(todoId, stepId)` | `deleteStep` | Remove a step. |
| `addList(name, opts?)` | `addList` | Create a list. `opts`: `icon`. |
| `renameList(id, name)` | `renameList` | Rename a list. |
| `deleteList(id)` | `deleteList` | Delete a list; its tasks become unassigned (land in "Tasks"). |
| `logMinutes(category, minutes, opts?)` | `logMinutes` | Log focus time. `opts`: `todoId`. |
| `logSession(entry)` (2.1) | `logSession` | Record a time span: `{ category, startAt 'HH:MM', endAt 'HH:MM', date? 'YYYY-MM-DD' (default today), note?, todoId? }`. Same-day spans only; minutes are derived from the range and also added to the weekly aggregates (and the task's `loggedMinutes` when `todoId` is set). |
| `deleteSessionLog(id)` (2.1) | `deleteSessionLog` | Remove a time-span entry and reverse its minute contributions. |
| `setThemeMode(value)` | `setThemeMode` | `value`: `light`/`dark`/`system`. |
| `setLocale(value)` | `setLocale` | `value`: language code, e.g. `zh`/`en`. |
| `setConfirmBeforeDelete(bool)` | `setConfirmBeforeDelete` | Toggle delete confirmation. |
| `setWeekStartsOnMonday(bool)` | `setWeekStartsOnMonday` | Set week start. |
| `setShowEmptySmartLists(bool)` | `setShowEmptySmartLists` | Show/hide empty smart lists. |
| `setNotificationsEnabled(bool)` | `setNotificationsEnabled` | Toggle task reminders preference. |
| `togglePlugin(id, enabled?)` | `togglePlugin` | Enable/disable any plugin — including built-ins. `enabled` omitted flips the current state. |
| `openSmartList(key)` | `openSmartList` | Navigate to a smart list (`myDay`/`important`/`planned`/`tasks`). |
| `openList(listId)` | `openList` | Navigate to a custom list. |
| `openTask(taskId)` | `openTask` | Open a task editor. |
| `openCompose(opts?)` (v2) | `openCompose` | Open the new-task composer. `opts`: `listId`, `preset` (`myDay`/`important`). |
| `clearList(taskId)` | `clearList` | Move a task back to unassigned ("Tasks"). |
| `startOAuth(spec)` (2.2) | `startOAuth` | Open the system browser for an authorization flow. `spec`: `clientId`, `authUrl`, `redirectScheme` (e.g. `todobridge`), `redirectPath?` (default `oauth`), `state?`, `scope?`, `pluginId?`, `extraParams?`. |
| `consumeOAuth(requestId)` (2.2) | `consumeOAuth` | Remove a stored result after reading it, so the code cannot be replayed. |
| `httpRequest(spec)` (2.3) | `httpRequest` | Perform an HTTPS request through the controlled gateway. `spec`: `requestId`, `url`, `method?` (default `GET`), `headers?`, `body?`. Returns `{ op, ok: true }` immediately; read the outcome later via `httpResult(requestId)`. Requires the Network Module to be enabled. |
| `consumeHttp(requestId)` (2.3) | `consumeHttp` | Remove a stored HTTP result after reading it. |

### Native OAuth / Deep Link (2.2)

Plugins that need authorization (Microsoft To Do migration, AI, Git, ...) can
drive a native browser flow entirely through the bridge — no direct Dart or
platform-channel access:

1. The plugin calls `todo.startOAuth({ clientId, authUrl, redirectScheme,
   state?, scope?, ... })`. The host builds the authorization URL
   (`response_type=code`, `client_id`, `redirect_uri`, `state`, `scope`) and
   opens the **system browser** (never an in-app WebView — the auth page is
   untrusted plugin input).
2. The identity provider redirects to `todobridge://oauth?code=...&state=...`.
   Android's `MainActivity` intercepts that custom scheme via `onNewIntent`
   and forwards the full URI to Dart over an EventChannel.
3. The host parses `code`/`state`, matches `state` against the pending request
   (forged callbacks with a mismatched state are discarded), and stores the
   result in the snapshot.
4. A later plugin handler reads `todo.oauthResult(requestId)` (or
   `todo.oauthResults()`) to obtain the code, then calls
   `todo.consumeOAuth(requestId)` so it cannot be replayed.

The request id is the supplied `state` or a host-generated one; `startOAuth`
returns `{ op, ok: true }` — the actual code arrives asynchronously through
the snapshot, consistent with the bridge's synchronous-declarative model.

### Controlled HTTP gateway (2.3)

Plugins have **no raw network access**. All plugin traffic must go through a
single host-side gateway via `httpRequest`:

```js
todo.httpRequest({ requestId: 'req-1', url: 'https://api.example.com/me',
                   method: 'GET', headers: { Authorization: 'Bearer ...' } });
// ... later, on another handler invocation:
var res = todo.httpResult('req-1');
if (res && res.ok) { /* res.status, res.body */ }
todo.consumeHttp('req-1');
```

The gateway enforces, in Dart (never in the sandbox, so it cannot be bypassed):

- **Off by default.** It is bound to the built-in **Network Module**
  (`builtin.network`) switch. With the module off, every `httpRequest` is
  rejected with `{ ok: false, error: 'network gateway disabled' }`.
- **Turning the module off cancels all in-flight requests immediately** and
  records a `cancelled` result — a disable is total and takes effect at once.
- **HTTPS only**, with an optional host allow-list; plain HTTP and non-listed
  hosts are rejected before any byte leaves the device.
- A per-request **timeout** and a response **body cap** bound what an
  untrusted plugin can consume.

Installing plugins from npm is a host action initiated by the user in the
Plugins screen — it is not plugin traffic and is intentionally out of scope
of this gateway.

### Controlled true-async (2.4)

Since 2.4 a handler **may be `async`**, and `await` / `Promise` work. The
runtime is created with `xhr: false`, so flutter_js's native fetch/XHR
polyfills are never loaded — Promise comes from QuickJS itself. The network
primitive is a **gateway-backed `fetch`** (global `fetch`, or `todo.net.fetch`),
whose implementation never opens a socket:

```js
var todo = require('todo');
module.exports.load = async function () {
  var res = await todo.net.fetch('https://api.example.com/me',
                                 { headers: { Authorization: 'Bearer ...' } });
  if (!res.ok) return { error: res.status };
  var data = await res.json();
  return { name: data.name };
};
```

`fetch(url, opts)` returns a real `Promise<Response>` with `ok`, `status`,
`body`, `text()` and `json()`. Internally it enqueues a `netFetch` intent; the
host performs it through the **single** `HttpGateway` and settles the Promise.
Everything the gateway enforces still applies (module switch, HTTPS +
allow-list, timeout, body cap). `Promise.all([fetch(a), fetch(b)])` runs
requests in parallel through the same gateway.

**Permissions stay welded to the gateway.** There is no bypass:

- `XMLHttpRequest`, `WebSocket`, `EventSource` and `navigator.sendBeacon` are
  replaced with traps — QuickJS has no DOM, so `Image.src` / `<script>` cannot
  exist either.
- JavaScript has no MethodChannel to reach the platform.
- The runtime disables native fetch/XHR polyfills at construction (`xhr:false`).

Turning the **Network Module off rejects every in-flight Promise** with
`gateway disabled` and cancels all requests: the sandbox instantly becomes
purely local. A handler awaiting `fetch()` simply throws (catch it or let the
host record the error). An upper bound (`kHandlerTimeout`, 30s) prevents a
handler awaiting a never-settling Promise from hanging the app.

The legacy two-phase API (`httpRequest` / `httpResult` / `startOAuth` /
`oauthResult`) remains supported for older plugins. Unknown ops, missing
required args and failing plugins are ignored by the host; a handler's JSON
return value is passed back untouched.

### Namespaced API (2.4)

A consistent namespace surface is layered on top of the flat methods; the old
flat names remain as aliases. Names that collide with a flat function (e.g.
`tasks`, `smart`, `stats`, `plugins`) are themselves callable, so both
`tasks('tasks')` and `tasks.all()` work:

| Namespace | Members |
|---|---|
| `tasks` | `all`, `get`, `inList`, `add`, `update`, `remove`, `toggle` |
| `lists` | `all`, `get`, `add`, `rename`, `remove` |
| `smart` | `myDay`, `important`, `planned`, `tasks`, `get` |
| `stats` | `get`, `sessions`, `logSpan` |
| `settings` | `get` |
| `plugins` | `all`, `toggle` |
| `nav` | `openList`, `openTask`, `openCompose`, `openSmartList` |
| `net` | `fetch`, `request`, `result`, `results`, `consume` |
| `auth` | `authorize`, `result`, `results`, `consume` |

### Example

```js
var todo = require('todo');

module.exports = {
  describe: function () {
    return { contributes: {} };
  },
  // Add a task to both My Day and Tasks, then mark it important.
  planFocus: function (input) {
    var title = input.title || 'Focus session';
    todo.addTodo({
      title: title,
      myDay: true,
      isImportant: true,
      dueAt: input.dueAt || null,
      listId: todo.unassignedListId(),
      meta: { pluginCategory: 'focus' }
    });
    var before = todo.myDay().length;
    return { planned: title, myDayBefore: before };
  },
  // Report progress from a snapshot read.
  progress: function () {
    var s = todo.stats();
    return { done: s.doneTasks, open: s.openTasks };
  },
  // Sum today's logged minutes from the sessions map.
  todayMinutes: function () {
    var key = new Date().toISOString().slice(0, 10);
    var total = 0;
    var sessions = todo.sessions();
    for (var k in sessions) {
      // Session keys look like '2026-12-04|focus'.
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
