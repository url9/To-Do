---
description: Plugin manifest schema, Node-compatible runtime and install rules. Apply when editing plugins/ or plugin services.
alwaysApply: false
paths: plugins/**,lib/services/plugin_*.dart,docs/PLUGIN_PROTOCOL.md
---

# Plugin protocol rules

## Package layout

A plugin is a directory containing:

- `package.json` — a standard npm manifest with an extra `todoPlugin` section.
- `index.js` — a CommonJS module exporting `describe()` and optional handlers.
- `README.md` — short usage notes (English).

The core app bundles no plugins. Plugins are distributed separately and
installed by the user. Never `npm publish` custom functionality.

## Manifest contract

`todoPlugin.id` is the stable identifier. `todoPlugin.displayName` and
`description` are `LocalizedText` maps with `en` and `zh`. Contributions are:

- `tabs[]` — `{id, title, icon}`; adds a navigation tab rendering the plugin's goals.
- `goals[]` — `{id, category, weeklyMinutes, title, hint}`.
- `quickActions[]` — `{id, title, category, estimatedMinutes, presetTitle}`.

Categories are free-form strings chosen by the plugin. Do not hard-code any
domain-specific category in the core app.

## Runtime contract

- `assets/js/node-shim.js` defines `module`, `exports`, `process`, `require`
  and timer stubs. It is prepended to every plugin script.
- Handlers receive one JSON object and return JSON. No Dart↔JS callback bridge.
- `PluginRuntime.invoke` must never throw to callers; failures return null.
- A malformed installed plugin must be skipped, not crash the app.

## Install paths

- File import: `.js`, `.zip`, `.tgz` files are read into local preferences.
- npm-style: registry metadata → tarball → extracted into local preferences.
- No filesystem path provider and no JNI plugin may be used for plugin storage;
  keep everything in SharedPreferences so startup cannot crash.
- No Node binary is required on device; the shim supplies Node-like globals.
