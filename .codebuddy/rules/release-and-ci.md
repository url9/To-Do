---
description: Semantic versioning, tags, releases and APK artifact rules. Apply to pubspec.yaml and CHANGELOG.md.
alwaysApply: false
paths: pubspec.yaml,CHANGELOG.md
---

# Release rules

## Versioning

- Semantic versioning `MAJOR.MINOR.PATCH` in `pubspec.yaml` (`version:`).
- Git tag `vX.Y.Z` must equal the release title exactly.
- Release notes may use any Markdown heading style.
- APK attachment filename is `To-Do-vX.Y.Z.apk`.

## Commit message version suffix

Every versioned commit ends its subject with a version tag in parentheses.
The suffix depends on whether the commit **changed the Bridge API** (the API
version in `assets/bridge/protocol.json` and `todo-bridge.js`):

- **API changed** → `(API X.Y, vA.B.C)` — e.g. `(API 2.4, v0.11.0)`.
- **API unchanged** → `(vA.B.C)` only — e.g. `(v0.10.0)`.

Formatting rules (no exceptions):

- `X.Y` is the Bridge API **major.minor**, with **no** `v` prefix and no patch
  component (`2.4`, never `v2.4` or `2.4.0`).
- `vA.B.C` is the full app version **with** a `v` prefix and all three parts
  (`v0.11.0`, never `v0.11`).
- Do not mention the API version elsewhere in the subject; keep it solely in
  the suffix so `git log` scans consistently.

The app version and the Bridge API version are independent semantic tracks:
the app stays at `v0.x.x` while the API may bump its major/minor. Bump the API
version for any additive or breaking change to `protocol.json` / `todo-bridge.js`;
otherwise leave it alone and omit it from the suffix.

## Breaking-change marker

Conventional Commits marks a breaking change with `!` directly after the type,
e.g. `feat!:` or `fix!:`. A commit is breaking when it removes or incompatibly
changes the public Bridge API (i.e. a major API bump, such as API 2.x → 3.0).
Such a commit MUST use `<type>!:` in its subject **in addition to** the version
suffix; the `!` does not change the suffix format. Additive/compatible API
bumps stay plain `<type>:`.

## Historical applicability (do not rewrite history)

Each convention has an explicit starting point. Commits before that point were
never subject to the convention — never rewrite, reword, retag or "fix" them.
Future agents must leave existing history untouched and apply these rules only
to new commits.

- Version suffix `(API X.Y, vA.B.C)` / `(vA.B.C)` is standardized **from
  `v0.9.0` (API 2.3)** onward; commits before that point keep their original
  subjects. Historical anomaly: `v0.11.0` (`077d683`) mentions `API 2.4` in its
  subject body as well as in the suffix. It is retained unchanged under the
  no-rewrite policy and is not the model to follow.
- Breaking-change marker `<type>!:` applies **from Bridge API 3.0.0
  (`v0.12.0`, commit `b847ebd`)** onward. Earlier breaking commits (all API 2.x
  bumps) do not carry `!` and must not be edited to add it.

## Manual release

- Releases are prepared and published manually; this repository has no CI.
- Build with `bash scripts/release.sh` (runs `flutter analyze`, `flutter test`,
  `flutter build apk --release`, then copies the APK to `To-Do-vX.Y.Z.apk`).
- Create a git tag `vX.Y.Z` and a GitHub release with the same title, then attach
  `To-Do-vX.Y.Z.apk`.
- Never commit credentials, signing keys or PAT tokens.
