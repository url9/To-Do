# Plugin protocol

A plugin is a plain directory with a standard `package.json`. The core app
ships with no plugins; every plugin is installed by the user. Ready-made
plugins live in [To-Do-plugins](https://github.com/url9/To-Do-plugins). Plugin files are
stored in the app's local preferences, so the runtime never touches the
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
- `contributes.quickActions` — chips on the Today screen that create tasks.

Categories are free-form strings chosen by the plugin; the core app adds no
domain-specific categories.

Supported `icon` values: `auto_graph`, `today`, `checklist`, `school`,
`fitness_center`, `code`, `bolt`, `book`, `translate` (unknown values fall back
to `extension`).

## index.js

A CommonJS module. `assets/js/node-shim.js` supplies `module`, `exports`,
`process`, `require` and timer stubs before the script runs.

```js
module.exports = {
  describe: function () {
    return { contributes: {} };
  },
  onEvent: function (event) {
    return { received: event.type };
  }
};
```

Handlers take one JSON object and return JSON. No Dart↔JS callback bridge is
used, so a failing plugin cannot crash the host.

## Install methods

| Method | Input | Result |
| --- | --- | --- |
| File import | `.js`, `.zip`, `.tgz` | Files read into local preferences |
| npm-style | package name or tarball URL | Registry metadata → tarball → extracted |

`npm install` compatibility means standard `package.json` metadata and tarball
layout are understood. A full Node binary is not shipped; the shim provides
the Node-like globals declarative plugins need.
