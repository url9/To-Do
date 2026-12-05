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

## Manual release

- Releases are prepared and published manually; this repository has no CI.
- Build with `bash scripts/release.sh` (runs `flutter analyze`, `flutter test`,
  `flutter build apk --release`, then copies the APK to `To-Do-vX.Y.Z.apk`).
- Create a git tag `vX.Y.Z` and a GitHub release with the same title, then attach
  `To-Do-vX.Y.Z.apk`.
- Never commit credentials, signing keys or PAT tokens.
