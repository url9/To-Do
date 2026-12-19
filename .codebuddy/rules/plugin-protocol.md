---
description: Plugin manifest schema, Node-compatible runtime and install rules. Apply when editing plugin services.
alwaysApply: false
paths: lib/services/plugin_*.dart,assets/bridge/README.md
---

# Plugin protocol rules

## Package layout

A plugin is a directory containing:

- `package.json` — a standard npm manifest with an extra `todoPlugin` section.
- `index.js` — a CommonJS module exporting `describe()` and optional handlers.
- `README.md` — short usage notes (English).

Most plugins are distributed separately and installed by the user. The app may
bundle a small set of **built-in plugins** under `assets/plugins/<id>/` (each a
normal `package.json` + `index.js`, e.g. `builtin.stats` or
`builtin.quickActions`). Built-ins use the same manifest/runtime/API path as
installed plugins but are pre-bundled; their initial state comes from
`todoPlugin.defaultEnabled` (default `false`), they are togglable and can never
be uninstalled. Never `npm publish` custom functionality.

## Manifest contract

`todoPlugin.id` is the stable identifier. `todoPlugin.displayName` and
`description` are `LocalizedText` maps with `en` and `zh`. Contributions are:

- `tabs[]` — `{id, title, icon}`; adds a navigation tab rendering the plugin's goals.
- `goals[]` — `{id, category, weeklyMinutes, title, hint}`.
- `quickActions[]` — `{id, title, icon, handler, args}` (v2, invokes the plugin
  handler through the public API) or the legacy
  `{id, title, category, estimatedMinutes, presetTitle}` add-todo shortcut.
- `homeCards[]` — `{id, handler, icon, title, subtitle}`; a card on the home
  screen while the plugin is enabled, numbers supplied by `handler`.

Categories are free-form strings chosen by the plugin. Do not hard-code any
domain-specific category in the core app.

## Runtime contract

- `assets/bridge/node-shim.js` defines `module`, `exports`, `process`, `require`
  and timer stubs. It is prepended to every plugin script.
- `assets/bridge/todo-bridge.js` defines the host API exposed via `require('todo')`.
  It is injected before the shim. Both assets must be declared in `pubspec.yaml`.
- Handlers receive one JSON object and return JSON. The Dart↔JS boundary is
  synchronous and crash-safe: plugins never call Dart directly.
- Reads are served from a snapshot injected as `__TODO_SNAPSHOT__`; writes are
  recorded as intents in `__TODO_INTENTS__` and applied by the host afterwards.
- `PluginRuntime` receives a `snapshotProvider` and an `intentApplier` callback
  (from `AppState`) so it stays decoupled from the state model.
- Only whitelisted intent ops may run. Unknown ops, bad args and throwing
  plugins are ignored; one failure must not stop the rest or crash the host.
- `PluginRuntime.invoke` must never throw to callers; failures return an empty
  `PluginInvokeResult`.
- A malformed installed plugin must be skipped, not crash the app.

## Host API surface (`require('todo')`)

Keep the bridge and `AppState.applyIntent` in sync. The bridge version follows
its own semantic-version track, independent of the app version, and is updated
**only** when the public API contract actually changes: breaking → major,
additive → minor, compatible fix → patch, no API change → leave it untouched.
Never bump it reflexively just because the app is released. Read methods: `version`,
`unassignedListId()`, `inboxListId()`, `allTasks()`, `task(id)`, `allLists()`,
`list(id)`, `smart(key)`, `myDay()`, `important()`, `planned()`, `tasks()`,
`tasksInList(id)`, `settings()`, `stats()`, `sessions()`, `plugins()`,
`homeCards()`, `quickActions()` (v2), `todayTasks()`. Write methods (enqueue
intents): `addTodo`, `updateTodo`, `deleteTodo`, `toggleTodo`, `toggleImportant`,
`toggleMyDay`, `addStep`, `toggleStep`, `deleteStep`, `addList`, `renameList`,
`deleteList`, `logMinutes`, `setThemeMode`, `setLocale`,
`setConfirmBeforeDelete`, `setWeekStartsOnMonday`, `setShowEmptySmartLists`,
`setNotificationsEnabled`, `togglePlugin`, `openSmartList`, `openList`,
`openTask`, `openCompose()` (v2), `clearList`. When adding a host capability to
the app, expose a matching bridge read/write so plugins can use it too. See
`assets/bridge/README.md` for the full contract.

## Install paths

- File import: `.js`, `.zip`, `.tgz` files are read into local preferences.
- npm-style: registry metadata → tarball → extracted into local preferences.
- No filesystem path provider and no JNI plugin may be used for plugin storage;
  keep everything in SharedPreferences so startup cannot crash.
- No Node binary is required on device; the shim supplies Node-like globals.
