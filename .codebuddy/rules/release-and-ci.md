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

**Only the dedicated bump commit carries a version suffix.** Feature, fix,
refactor, test and docs commits carry **no** suffix, even when they ship in the
same release as the bump. A commit that does not itself change a version number
must not claim one in its subject — do not tag a commit `(vX.Y.Z)` just because
it is part of that release.

The bump commit's suffix depends on whether that release **changed the Bridge
API** (the API version in `assets/bridge/protocol.json` and `todo-bridge.js`):

- **API changed** → `(API X.Y, vA.B.C)` — e.g. `(API 2.4, v0.11.0)`.
- **API unchanged** → `(vA.B.C)` only — e.g. `(v0.10.0)`.

Formatting rules (no exceptions):

- `X.Y` is the Bridge API **major.minor**, with **no** `v` prefix and no patch
  component (`2.4`, never `v2.4` or `2.4.0`).
- `vA.B.C` is the full app version **with** a `v` prefix and all three parts
  (`v0.11.0`, never `v0.11`).
- Do not mention the API version elsewhere in the subject; keep it solely in
  the suffix so `git log` scans consistently.

The app version and the Bridge API version are independent semantic tracks.

**The Bridge API version follows SemVer strictly and is NEVER updated just
because a release happens.** Decide the API bump solely from what actually
changed in the public Bridge API contract — the `require('todo')` surface in
`protocol.json` / `todo-bridge.js` and the documented payload contract:

- **Breaking / incompatible change** → bump **major** (and use `<type>!:`).
- **Additive, backward-compatible change** (a new optional field, method or
  capability that old plugins can ignore) → bump **minor**. This is the common
  case for new payload fields; it is NOT a major bump.
- **Backward-compatible fix** → bump **patch**.
- **No change to the public API contract** (app-only UI, internal refactor,
  docs, tests) → **do not touch the API version at all**, and omit it from the
  suffix. A new optional payload field IS a contract change and takes the minor
  bump above — do not reclassify it as "no change" to avoid the bump.

A release with no API change is normal and expected. **Never invent a reason
to bump the API version, and never pick a major bump unless something is
genuinely incompatible.** In particular, do not relieve a "feels like a big
change" urge by advancing the major version — "restructuring" or rendering
changes that leave the namespace/method/option/field surface intact are
additive, so at most a minor bump. If the API version does not change, the bump
commit suffix is `(vA.B.C)` only.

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

## Release sequence and the three distinct actions

A full release is prepared as an ordered sequence of commits, then pushed,
tagged and published. The order is fixed:

1. **Feature/fix commits** — the actual code changes. **No version suffix.**
2. **Bump commit** — the *only* commit that changes version numbers
   (`pubspec.yaml`, `assets/bridge/protocol.json` version/description,
   `todo-bridge.js` version, `test/async_bridge_test.dart` assertion,
   `CHANGELOG.md`). This is the *only* commit that carries the version suffix.
3. **Docs commit** (if needed) — documentation-only changes. **No version suffix.**
4. `git push` — publish the commits to the remote.
5. `git tag vX.Y.Z` — tag the final release commit (HEAD after the docs commit).
6. GitHub release with title `vX.Y.Z` and `To-Do-vX.Y.Z.apk` attached.

The workflow has two gates, not three:

- **Commit + push (steps 1–4)** are performed together automatically once the
  work is implemented and verified (`flutter analyze` / `test` / `build apk`).
  Do **not** ask the user for permission to commit or push — just do it.
- **Release (steps 5–6)** — tagging and publishing the GitHub release with its
  APK — always requires an explicit user confirmation first. Even if a bump
  commit is already written and pushed, do **not** tag or publish until the
  user says so. An explicit "release" / "publish" / "提交推送发版" request is
  itself that confirmation, so execute the entire sequence in that case.

When the user only says "commit and push", do steps 1–4 and stop before the
release gate; report that the release is pending confirmation.

## Manual release

- Releases are prepared and published manually; this repository has no CI.
- Build with `bash scripts/release.sh` (runs `flutter analyze`, `flutter test`,
  `flutter build apk --release`, then copies the APK to `To-Do-vX.Y.Z.apk`).
- Create a git tag `vX.Y.Z` and a GitHub release with the same title, then attach
  `To-Do-vX.Y.Z.apk`.
- Never commit credentials, signing keys or PAT tokens.
