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
  built-in Statistics Module is exactly such a plugin. If the handler returns
  any generic section (see "Generic cards" below) instead of the legacy
  `{ done, total, streakDays }` shape, the host renders it with the generic
  card renderer.
- `contributes.cards` — generic, domain-free cards. Each entry has `id`,
  `handler`, `icon`, `title` and `subtitle`, plus an optional `mirrorToHome`.
  The host renders only the shell; the body comes entirely from the handler's
  returned generic payload. The host attaches no business meaning to any
  value — the plugin owns its domain. A generic card renders **in its plugin
  tab by default**; set `"mirrorToHome": true` to also show it on the home
  screen. The home list consumes only cards that explicitly opt in, so a plugin
  can keep its cards tab-only. `contributes.homeCards` are home-only by
  definition and do **not** carry this flag.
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
  receives `{ id }`. An optional **today-focus header** appears when any of
  `now`, `next`, `tasksDone` or `tasksOpen` is present: `now` (a highlighted
  `{ title, startAt, endAt }` block) and `next` (same shape) render with
  generic host labels, and `tasksDone`/`tasksOpen` render a `done/total` count.
  Each span may set `"deletable": false` to hide its delete button even when
  `deleteHandler` is set (for read-only rows); it defaults to `true`. All four
  header fields and `deletable` are optional — when absent the timeline renders
  exactly as before. `calendar.days` is one entry per day of the month the
  payload requested (`achieved` decides the fill, `future` dims the cell);
  the host renders the month grid with weekday headers honouring the user's
  week-start preference plus an `achievedSummary` line.

Categories are free-form strings chosen by the plugin; the core app adds no
domain-specific categories.

Supported `icon` values: `auto_graph`, `today`, `checklist`, `school`,
`fitness_center`, `code`, `bolt`, `book`, `translate`, `menu` (unknown values
fall back to `extension`; `menu` is the default tab-sidebar open button).

## Generic cards

The host is a generic runtime: it renders building blocks and never encodes a
business domain. A `contributes.cards` handler, a `homeCards` handler, or a
`cards` entry in the tab payload may return any of these optional sections. The
host draws each one with the monochrome theme and attaches no meaning to the
values. This is how a vocabulary/trend/calendar feature should be built — in
the plugin, using only generic primitives.

```json
{
  "title": "optional dynamic title",
  "subtitle": "optional dynamic subtitle",
  "anchor": "optional-section-id",
  "metrics": [ { "label": "Due today", "value": 12, "icon": "today" } ],
  "progress": { "value": 12, "total": 300, "label": "optional caption" },
  "chart": { "points": [1, 3, 2, 7], "labels": [], "label": "optional caption" },
  "calendar": {
    "layout": "month",
    "month": "2026-12",
    "days": [ { "date": "2026-12-04", "value": 214, "today": true, "future": false } ],
    "heatLevels": [30, 60, 120],
    "achieved": 3,
    "tracked": 4
  },
  "badges": {
    "title": "optional header (defaults to host l10n)",
    "unlockedCount": 2,
    "groups": [
      { "title": "optional group label", "badges": [
        { "id": "s7", "title": "Seven days", "desc": "optional caption",
          "image": "badges/s7.png", "icon": "bolt",
          "unlocked": true, "unlockedAt": "2026-12-19",
          "progress": { "value": 7, "total": 7, "label": "Done" } }
      ] }
    ]
  },
  "actions": [
    { "id": "start", "label": "Start", "icon": "bolt", "handler": "getForm",
      "payload": { "kind": "example" } }
  ],
  "openForm": { "getHandler": "getForm", "saveHandler": "saveForm",
                "basePayload": { "kind": "example" } }
}
```

- `anchor` is an optional navigation handle. A tab sidebar item whose `target`
  equals this value scrolls to the card. It carries no business meaning.
- `metrics` are labelled values; `icon` is optional.
- `progress` renders a monochrome ring; `value`/`total` are plugin numbers.
- `chart` draws a single-colour polyline over unitless `points`.
- `calendar.layout` selects the presentation: `"strip"` (default) draws a
  compact four-level heat strip; `"month"` draws a month grid with weekday
  headers, day numbers from each cell's `date`, heat tint, an outlined `today`
  and an `achieved`/`tracked` summary line. Both are domain-free and share the
  same payload. `heatLevels` (three ascending thresholds) is optional and
  defaults to `[30, 60, 120]`; a day's `value` maps to one of four bands and
  `future` dims a cell. In month layout, cells without a `date` fill the grid in
  order. Omitting `layout` keeps the historical strip exactly as before.
- `badges` renders a badge/gallery block. `groups` is a list of
  `{ title, badges: [...] }`; each badge has `id`, `title`, `desc`, `image`,
  `icon`, `unlocked`, `unlockedAt` and `progress: { value, total, label }`.
  Every field is optional: unlocked tiles show the image in colour with the
  `unlockedAt` caption; locked tiles reuse the same image with a grayscale +
  opacity treatment and show `progress.label` as the caption. The block header
  uses `title` when present, otherwise a host l10n default. `image` is a path
  relative to the plugin archive's `assets/` folder and is resolved by the host
  (see "Plugin image assets" below); a missing or malformed image falls back to
  a circular `icon` tile. The host attaches no meaning to ids or titles — all
  labels and state are plugin-supplied.
- `actions` are buttons. Each either carries an inline `openForm` or invokes
  `handler` with `payload`; a handler result may itself contain an `openForm`
  block (next section).
- All text is supplied by the plugin (already localized by the plugin's own
  logic). The only host-authored card label is the optional `badges` header
  fallback, which a plugin always overrides by setting `badges.title`.

### Plugin image assets

A plugin archive may bundle binary resources under `assets/`. On install the
host extracts every non-text `assets/` entry into a dedicated SharedPreferences
key (`todo_plugin_asset_<pluginId>_<path with '/' -> '_'>`) and leaves a `@asset`
marker in the plugin's `files` map. Bytes never enter the JS heap or the plugin
record JSON — plugins still cannot touch the filesystem. On reinstall the old
assets are cleared first; on uninstall they are removed with the plugin.

The host resolves an asset with `PluginManager.resolveAssetBytes(pluginId, path)`
where `path` is relative to `assets/` (e.g. `badges/s7.png`). Paths are
slash-separated segments matching `[A-Za-z0-9._-]+`: empty segments, `.`/`..`,
leading `/` and backslashes are rejected. A missing, malformed or corrupt asset
returns null so callers degrade to an icon instead of crashing. Each asset is
capped at 2 MiB. This is a generic mechanism (any binary resource, not just
badges) and is used by widget code only; it is not exposed through
`require('todo')`.

### openForm — any handler can be a form entry point

Any quick-action handler or card-action handler may return an `openForm`
block. The host detects it and opens the matching declarative form:

```js
return {
  openForm: {
    getHandler: 'getForm',
    saveHandler: 'saveForm',
    basePayload: { kind: 'myForm', id: 'x' }
  }
};
```

The host calls `getHandler` with `basePayload` to obtain the form definition,
shows the generic form sheet, then calls `saveHandler` with
`{ ...basePayload, values }`. Both handlers must be present; an empty or
partial block is ignored and never opens a form. The host never interprets
field semantics. A card action may also declare the same block inline under
`actions[].openForm`, skipping the extra handler call.

### Tab roles

Each contributed tab may declare `"role": "primary" | "secondary"` and
`"closable": true`. Both are declarations only: the host caps each plugin at
**one primary and two secondary tabs** (named host constants), and the host
policy layer alone decides whether a tab may actually be closed. A plugin
cannot close its own or another plugin's tab. Tabs without a `role` keep the
old behaviour (first tab is primary, the rest secondary).

### Tab sidebar — a plugin tab's own section navigation

A tabView handler may return a `tabSidebar` block to give **that one tab** its
own navigation drawer. This is entirely separate from the host app's bottom
`NavigationBar` or any app-level drawer: it lives inside the single plugin tab,
is opened by a button to the **left of the tab title**, and disappears with the
tab. The plugin declares every row; the host renders only the shell and scrolls
the tab body to the requested anchor — it interprets no business meaning.

```json
{
  "tabSidebar": {
    "menuIcon": "menu",
    "items": [
      { "id": "n-goals", "label": { "en": "Goals", "zh": "目标" }, "icon": "today", "target": "goals" },
      { "id": "n-progress", "label": "Progress", "icon": "auto_graph", "target": "progress-card" }
    ]
  }
}
```

- `menuIcon` names the icon for the open button (see the icon list below). It is
  optional and defaults to `menu` (the three-bar hamburger). If the block is
  absent or `items` is empty, no button and no drawer are shown at all.
- Each `items[]` row has `id`, `label` (a string or `{en, zh}`), optional `icon`,
  and `target`. `label`/`icon` come from the plugin (already localized by it).
- `target` is a **section/card anchor id**. Built-in section anchors are the
  payload keys `goals`, `board`, `timeline`, `calendar`, `habits`, `schedule`,
  `grid`; a generic card is anchored by its own `anchor` field (or `card-<index>`
  when omitted). Tapping a row closes the drawer and scrolls the tab body to
  that anchor. An unknown target is a no-op, never a crash.
- No method, option or field on `require('todo')` changed for this feature; it
  is payload-only. The contribution/payload schema changes landed in Bridge API
  3.8 (see `protocol.json`), but the `require('todo')` surface is untouched.

### Generic grid section (`grid`)

A tabView handler may return a `grid` block to render a **generic data grid**.
This is a domain-free table: the host draws the shell only and attaches no
meaning to the data, so the same primitive covers a timetable, a comparison
matrix, a scoreboard or any other row/column data. The plugin owns every label,
value and emphasis decision; the host never sorts, deduplicates or interprets
anything. Rendering is anchored at `grid` (or the optional `anchor` field), so
a `tabSidebar` row with `target: "grid"` scrolls to it. If the host does not
recognise the key it is ignored harmlessly.

```json
{
  "grid": {
    "title": "optional section title",
    "anchor": "grid",
    "columns": [
      { "label": "09:00-09:40" },
      { "label": { "en": "10:00", "zh": "10:00" } }
    ],
    "rows": [
      {
        "label": { "en": "Mon", "zh": "周一" },
        "cells": [
          { "text": "Alpha", "tone": 2 },
          null
        ]
      }
    ],
    "activeColumn": 1,
    "activeRow": 0,
    "activeCells": [ { "row": 0, "column": 1 } ],
    "actions": [
      { "id": "add", "label": "Add", "icon": "add",
        "openForm": { "getHandler": "getForm", "saveHandler": "saveForm",
                      "basePayload": { "kind": "cell" } } }
    ]
  }
}
```

- `columns[]` are the column headers; each `label` is a string or `{en, zh}`
  already localized by the plugin. `rows[]` each carry a `label` and a `cells`
  array aligned to the columns. A `null` cell is a light placeholder.
- `cells[]` entries are `{ "text", "tone" }` (or a plain string shorthand).
  `text` is plugin-supplied. `tone` is an **opaque non-negative band index** the
  host maps onto its single-hue palette (higher = stronger swatch); the host
  assigns no category meaning to the number. Ordering and counts are entirely
  plugin-controlled.
- `activeColumn` / `activeRow` are plain zero-based indices (`-1` = none) that
  the host emphasizes; it does not know *why* that column/row is active.
- `activeCells[]` emphasizes individual cells with a ring. Each entry is
  `{ "row", "column" }` (zero-based); malformed/negative entries are dropped.
  This is independent of `activeColumn` / `activeRow` and may be combined with
  them.
- `actions[]` reuse the exact generic action seam as cards (inline `openForm`
  or a `handler` whose result may contain `openForm`) — see above. The host
  never interprets an action's meaning.
- `title` and column/row/cell text are all plugin-supplied (already localized).
  The host hard-codes no user-facing data label.

Like the other tab payload keys this is additive and payload-only: no
`require('todo')` method, option or field changed. Recorded as Bridge API 3.9 in
`protocol.json`; the `require('todo')` surface is untouched.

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

## Host API — `require('todo')` (v3.11)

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
| `net` | `fetch`, `batch`, `remote` (API 3.4), `stream`, `result`, `results`, `consume`, `cancel`, `cancelAll` (every redirect hop is re-validated by the host in API 3.6) |
| `auth` | `authorize`, `result`, `results`, `consume` |
| `storage` | `get`, `put`, `remove` (API 3.1); `cacheGet`, `cachePut`, `cacheRemove`, `info`, `admin` (API 3.3) |
| `cache` | `get`, `put`, `remove` (API 3.4; alias of the cache document) |
| `secrets` | `set`, `remove`, `list`, `has` (API 3.4; write-only, keystore) |
| `crypto` | `hmac`, `digest` (API 3.4; SHA-1 / HMAC-SHA1) |
| `fs` | `pick`, `info`, `read`, `temp`, `remove` (API 3.4; file handles) |
| `job` | `start`, `status`, `list`, `cancel` (API 3.4); `resume` and envelope-aware success (API 3.5) |
| `capabilities` | `get`, `has` (API 3.5; what works on this platform) |
| `notify` | `show`, `clear` (API 3.4; gated by the Notifications switch in API 3.5) |

The top-level `version` string is the host API version (`3.11.0`), on its own
semantic-version track independent of the app version. 3.11 adds a generic card
`badges` block and host-resolved plugin image assets, both host-side only. The
`require('todo')` namespace surface itself is unchanged and no method, option or
field changed.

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
| `net.cancel(requestId)` | `{op,ok}` / `netCancel` | Abort one in-flight fetch/stream of **this plugin**: rejects its Promise and closes its stream. |
| `net.cancelAll()` | `{op,ok}` / `netCancelAll` | Abort all in-flight network work **owned by this plugin**. |
| `net.result(id)` / `net.results()` / `net.consume(id)` | read / `consumeHttp` | Inspect (and consume) this plugin's own completed two-phase results. |

**Permissions stay welded to the gateway.** There is no bypass:

- `XMLHttpRequest`, `WebSocket`, `EventSource` and `navigator.sendBeacon` are
  trapped — QuickJS has no DOM, so `Image.src` / `<script>` cannot exist either.
- JavaScript has no MethodChannel to reach the platform.
- Native fetch/XHR polyfills are disabled at construction (`xhr:false`).

**Results are per plugin (API 3.5).** Every request id is namespaced with the
host-stamped caller id, so `net.result` / `net.results` only ever return the
responses **this** plugin started, and `net.consume` / `net.cancel` /
`net.cancelAll` cannot reach, replay or abort another plugin's traffic. Two
plugins may use the same request id without colliding. The same isolation
applies to `auth.result` / `auth.results` / `auth.consume`: an authorization
code belongs to the plugin that started the flow.

**Turning the Network Module off rejects every in-flight Promise** with
`gateway disabled`, cancels all requests, and closes every stream: the sandbox
instantly becomes purely local. A handler awaiting `fetch()` simply throws
(catch it or let the host record the error). A 30s upper bound
(`kHandlerTimeout`) prevents a handler awaiting a never-settling Promise from
hanging the app. The gateway still enforces HTTPS + the user's host allow-list
(configured in Settings while the module is on), timeout and body cap — on every
redirect hop, not just on the URL the plugin named (API 3.6).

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

### Binary network, headers & budgets (namespace `net`, API 3.4)

`net.fetch(url, opts)` keeps going through the single `HttpGateway` (HTTPS +
host allow-list + Network Module switch) but now accepts:

| Option | Meaning |
| --- | --- |
| `body` + `bodyEncoding: 'utf8'\|'base64'` | Send a text body, or base64-decoded bytes |
| `bodyFile: handleId` | Stream a `fs` handle as the request body (no JS heap copy) |
| `responseType: 'text'\|'base64'\|'file'` | Text (default), raw base64, or write to a temp file and return `fileId` |
| `timeoutMs` | Per-request timeout (host caps it at 600s) |
| `maxResponseBytes` | Response cap (default 8 MiB; host caps at 64 MiB) |
| `followRedirects` | Default `true` |

The response object exposes `status`, `statusText`, `headers` (a plain map),
`text()`/`json()`, plus `base64()`, `fileId`, `size` and `truncated` when
applicable. Headers matter: a `get_media_info`-style call returns `url_info.
headers` that must be echoed on the follow-up request.

`net.remote(remoteId, path, body, opts)` calls an endpoint declared in
`package.json` (see below). The host builds the URL from the declared origin,
injects static and secret headers, and rejects absolute paths or origin
mismatches. It still passes through the same gateway policy. `opts` accepts
`bodyFile`, `method` and `headers` as well, so a large file can be uploaded to
a declared remote without ever passing through JavaScript.

#### File bodies are streamed (API 3.5)

A `bodyFile` upload is piped **straight from disk** by the host transport with
an exact `Content-Length`: the bytes are never base64-encoded into JS, never
decoded into a host-side `List<int>`, and the memory cost of a 200 MB upload is
a read buffer rather than a few hundred MB of heap. The same holds for a job
step (`{ kind: 'request', bodyFile: handleId }`, with or without `remote`).
An unknown or expired handle fails the request with
`file handle unavailable` instead of silently sending an empty body.

#### Every redirect hop is re-validated (API 3.6)

The gateway's policy (HTTPS + the user's host allow-list) used to apply only to
the URL a plugin passed in. That left one hole: an allowed host answers `302`
with a `Location` pointing somewhere else, and the client jumps there **without
being asked again** — while `net.remote` has already attached a credential to
the request. Now the host transport takes the automatic jump away from
`dart:io` (`followRedirects: false`) and walks the chain itself, so:

- Each hop's URL goes through the same check before the request leaves the
  device. A hop to a disallowed host, or to plain `http`, never happens at all;
  the result is the plain reason, e.g.
  `error: 'redirect not allowed: host not allowed'` (no `request failed:`
  wrapper), and `net.stream` ends without a chunk.
- The chain is capped at **5 hops**; beyond that the request fails with
  `too many redirects`.
- `Authorization`, `Proxy-Authorization` and `Cookie` are dropped as soon as a
  hop changes host, so a remote's API key or session cookie cannot be handed to
  a third party. Other headers travel on, because a `Location` on the same host
  is still the same service.
- `301/302/303` continue as a bodyless `GET`; `307/308` keep the method and
  re-send the body, as browsers do.
- `followRedirects: false` still returns the raw `3xx` (with its `Location`
  header) so a plugin can decide what to do next.

Nothing changes in JS: no method, option or field is added. A plugin that
already worked keeps working — it can simply no longer be redirected off the
allow-list.

#### How a host result reaches a Promise (API 3.6.1)

Every settle injection is a **JSON object literal**, the same shape the snapshot
result tables use:

```js
__todoSettle("net_1", true,  { ok: true, status: 200, body: "...", headers: {} });
__todoSettleValue("net_2", true, { ok: true, handleId: "h7", size: 42 });
__todoSettleAll(false, { error: "gateway disabled" });
```

`net.fetch` / `net.batch` resolve with a Response built from that object, so
`status`, `headers`, `text()` and `json()` are real; `net.remote`, `fs.*` and
`job.start` resolve with the raw map. A rejection takes its message from
`payload.error`, which is why a closed gateway says `gateway disabled` and an
abandoned handler says `handler timeout` instead of a generic `network request
failed`.

Before 3.6.1 the host escaped these payloads one extra time, so the sandbox
received a *string*: every Response came back as `{ok: false, status: 0, body:
''}` and error reasons were lost. The shim now normalizes a payload that arrives
as a JSON string (or as a bare reason) before it reads anything, so an older host
build degrades to the same working values instead of an empty response.

Note the one place that still uses double encoding: `__TODO_SNAPSHOT__`, which is
declared as a JSON string and parsed by the bridge (`typeof raw === 'string'`).

#### Every plugin runs on its own host isolate (API 3.7)

Since API 3.5 each plugin had its own QuickJS context; since 3.7 each of those
contexts also runs on **its own Dart isolate**. Nothing in the JS surface
changed — what changed is what the host can do about a handler that never
returns:

- A handler stuck in a *synchronous* loop (`while (true) {}`, a huge
  `for`, a regex the engine cannot finish) used to block the UI isolate,
  because `evaluate` is one synchronous call into QuickJS. It now burns CPU on
  its own thread: the app keeps painting, scrolling and serving other plugins.
- The host gives **one evaluation** ten seconds of JavaScript CPU time. Past
  that it kills the worker isolate and the run fails with
  `handler killed: exceeded 10000ms of JavaScript CPU time` — as the invoke
  error, and as the rejection reason for any Promise the handler had open.
- A killed sandbox is thrown away, not reused: the plugin's next handler call
  starts from a fresh context with fresh globals. No JS state survives the kill
  (it never survived a run either), so a well-behaved plugin cannot notice.
- The kill is a *supervisor* timeout, not a QuickJS interrupt: `timeout:` on
  flutter_js' runtime cannot help, because its interrupt callback is Dart code
  and the worker cannot run Dart while it is inside the native call that
  started the loop.
- Wall-clock time is still bounded separately: an `async` handler that awaits
  forever is abandoned by the existing 30 s handler timeout with
  `handler timeout`, which is a different escape hatch from this one.

Cost of the model: one thread per live plugin (bounded by eight LRU contexts),
and an isolate that is killed while inside a native call keeps its thread until
that call returns.

### Secrets & declarative remotes (API 3.4)

Credentials are stored in the **platform keystore** (Android
EncryptedSharedPreferences with the master key in Android Keystore; iOS
Keychain) — never in the plugin storage document, the snapshot or an export.

```js
todo.secrets.set('imaApiKey', value);   // write-only
todo.secrets.remove('imaApiKey');
todo.secrets.list();                    // [{ key: 'imaApiKey', set: true }]
todo.secrets.has('imaApiKey');          // true
```

There is **no `get`**: a plugin cannot read a value back, so a compromised
handler cannot exfiltrate a credential. `secrets` is a separate namespace from
`storage`; `storage.get()` never contains secrets.

Declare the destination in `package.json` so the credential never enters
JavaScript at all:

```json
"todoPlugin": {
  "remotes": [{
    "id": "ima",
    "origin": "https://ima.qq.com",
    "secrets": { "ima-openapi-apikey": "imaApiKey" },
    "staticHeaders": { "ima-openapi-ctx": "skill_version=1" }
  }]
}
```

```js
const res = await todo.net.remote('ima', 'openapi/note/v1/import_doc',
  { content_format: 1, content: markdown });
```

The host stamps the headers **only for the declared origin**; a secret can
never be sent anywhere else.

The host-rendered form also supports a `secret` field type: the input is a
password box, the value is written straight to the keystore, and it is dropped
from the values returned to the plugin.

### Crypto (API 3.4)

```js
todo.crypto.digest('sha1', data, { as: 'hex' })        // hex by default
todo.crypto.hmac('sha1', key, data, { as: 'base64' })
```

Strings in, strings out. SHA-1 and HMAC-SHA1 are implemented in the shipped
shim (QuickJS has no crypto module) and are enough for COS
`q-sign-algorithm=sha1` request signing. Signing happens in the plugin; the
host only provides the primitive.

### File handles (namespace `fs`, API 3.4)

Bytes never enter the JS heap. A plugin holds opaque ids:

```js
const { files } = await todo.fs.pick({ accept: ['.pdf', 'image/*'], multiple: false });
const id = files[0].id;
const head = await todo.fs.read(id, { as: 'base64', offset: 0, length: 16 });
const info = todo.fs.info(id);                 // { id, name, size, mime }
const tmp = await todo.fs.temp({ name: 'a.bin', data: base64 });
await todo.fs.remove(tmp.id);
```

Handles are per-plugin, expire after 5 minutes (refreshed on use), and the user
must pick a file each time — a plugin cannot enumerate the filesystem. Only
host-created temp files are deleted on expiry; user originals are never
touched.

`fs.read` reads **only the requested range** from disk (`offset`/`length`,
clamped to the file), so probing a header or a chunk of a large file no longer
loads the whole file first. To send a whole file, do not read it at all — pass
the handle as `bodyFile` and let the host stream it.

### Background jobs (namespace `job`, API 3.4)

Long work such as `create_media → upload → add_knowledge` outlives the 30s
handler budget:

```js
const { id } = await todo.job.start({
  id: 'kb-upload-1',
  steps: [
    {
      kind: 'request', remote: 'ima', path: 'openapi/wiki/v1/create_media', body: {...},
      okWhen: { path: 'code', equals: 0 }
    },
    { kind: 'request', remote: 'ima', path: 'openapi/wiki/v1/add_knowledge', body: {...} }
  ],
  retry: { max: 3, codes: [429, 503], bodyCodes: [110010, 110021], bodyPath: 'code', backoffMs: 2000 }
});
// later invocation:
todo.job.status(id);   // { status, step, total, results, error }
todo.job.list();
todo.job.cancel(id);
```

#### Jobs survive a restart (API 3.5)

Job metadata is persisted by the host in its own document, so `status()` and
`list()` still answer after the app is killed. What is **not** persisted: the
step specs (they may carry headers, bodies and file handles) and the result
bodies — only `ok`, `status`, `code` and `error` per step are kept.

A job that was still running when the app died comes back as `interrupted`.
Re-supply the steps to continue it after the ones that already **succeeded** —
the step that failed is re-run, and so is a step that was still in flight when
the app died (it left no result):

```js
await todo.job.resume(id, { steps: [...], retry: {...} });
// → { id, total, resumeFrom }
```

`resume` refuses a job that is `running` or `done`, and returns
`step count mismatch` when the spec does not offer more steps than were already
completed. Finished jobs are pruned an hour after they end.

#### Envelope-aware success (API 3.5)

An HTTP 2xx is not automatically a success. Many APIs answer `200 OK` with an
error envelope (`{"code":110021,"msg":"throttled"}`), so a step may judge the
decoded JSON body itself:

| Field | Where | Meaning |
| --- | --- | --- |
| `okWhen: { path, equals }` | step | The step only succeeds when the value at the dotted `path` inside the decoded body equals `equals`. Omit `equals` and the path must merely resolve to a non-null value. |
| `retry.bodyCodes` | job | Envelope codes that make a failed step retryable, in addition to `retry.codes` (HTTP statuses). |
| `retry.bodyPath` | job | Dotted path of the envelope code. Default `code`. |
| `code` | result | The resolved envelope code, exposed on every step result (omitted when the body has no numeric code there). |

Paths are dotted and support list indices (`data.list.0.id`). A step is
retried while the attempt budget (`retry.max`) allows and either its HTTP
`status` is in `retry.codes` or its envelope `code` is in `retry.bodyCodes`;
the exposed `code` lets the plugin report the real failure reason. A body that
is not JSON is simply never envelope-judged — `okWhen` then fails the step and
`retry.bodyCodes` has nothing to match.

### Notifications (API 3.4)

```js
todo.notify.show({ id: 'kb-1', title: 'Uploading', body: '2/5', progress: { done: 2, total: 5 } });
todo.notify.clear('kb-1');
```

The shell presents these non-modally (snackbar). Nothing is persisted.

Since API 3.5 `notify.show` honours the user's **Notifications** switch: with it
off the call is a no-op that returns `{ ok: false }`, and
`capabilities.has('notifications')` is `false` so a plugin can skip the call.
`notify.clear` always works, so a surface shown earlier can still be dismissed.
A job may also opt out of its own completion notification with
`job.start({ ..., notify: false })`.

### Host capabilities (namespace `capabilities`, API 3.5)

```js
todo.capabilities.get();          // { network, secrets, files, notifications, jobs, crypto, binary }
todo.capabilities.has('secrets'); // false on a platform with no keystore
```

| Name | Meaning |
| --- | --- |
| `network` | The Network Module is on |
| `secrets` | A platform keystore is reachable (probed at startup) |
| `files` | A file picker is registered on this platform |
| `notifications` | The user's Notifications switch is on |
| `jobs`, `crypto`, `binary` | Always provided by the host |

Probe before promising the user a credential or a file dialog: on a platform
where the keystore or the picker plugin is missing, a `secrets.set` intent
stores nothing (`secrets.has(name)` stays false and the host tells the user in
their own language) and `fs.pick` returns
`{ cancelled: true, error: 'file picker unavailable' }` instead of throwing.
Nothing crashes and no error is swallowed silently.

### Cache alias (API 3.4)

`todo.cache.get()/put(doc)/remove()` is an alias of
`storage.cacheGet/cachePut/cacheRemove` — the same isolated second document,
same quota accounting.

### Encoders (API 3.4)

The shim provides `TextEncoder`, `TextDecoder`, `atob` and `btoa`. Use
`new TextEncoder().encode(str)` before sending bytes and validate UTF-8 before
writing text that must round-trip. `setTimeout` remains a no-op: there is no
event loop; await bridge Promises instead.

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
   calls `todo.auth.consume(requestId)` so the code cannot be replayed. Since
   API 3.5 a result is owned by the plugin that started the flow: another
   plugin can neither read nor consume it.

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
