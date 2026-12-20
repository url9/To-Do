# To Do — Project Memory

To Do is a monochrome, plugin-powered todo application built with the CPF
Flutter fork (`gitcode.com/CPF-Flutter/flutter_flutter`). Android is the active
target; the `ohos/` directory is a placeholder for HarmonyOS NEXT. This file is
the root instruction loaded into every session. Scoped rules live in
[`rules/`](./rules/) and are discovered recursively.

## Non-negotiable invariants

1. **Never modify the original `Initial commit` of the remote repository.** All
   new work adds commits on top of it.
2. **Every commit message follows Conventional Commits** (`feat:`, `fix:`,
   `docs:`, `refactor:`, `test:`, `chore:`, `build:`, `ci:`, `perf:`, `style:`,
   `revert:`). No exceptions.
3. **Repository language is English.** Docs, comments, commit messages,
   identifiers and TSDoc-style documentation are English. Chat replies may
   follow the user's language. Localization ARB files are data, not prose.
4. **Strict Dart.** No implicit `dynamic` in new code. Prefer sealed classes or
   enums over stringly typed state. Analyzer warnings are treated as errors.
5. **Comments explain WHY, not WHAT.** Never narrate the code line by line.
6. **Single responsibility.** A function longer than 50 lines must be split.
7. **Monochrome only.** UI colors must come from `AppTheme`; never introduce a
   chromatic color. Both light and dark themes must stay black/white/grey.
8. **i18n is mandatory.** Every user-facing string lives in `lib/l10n/*.arb`
   for both `en` and `zh`. Never hard-code UI text in widgets.
9. **Plugins are files, not published packages.** Custom functionality ships as
   `package.json` + `index.js` in the [To-Do-plugins](https://github.com/url9/To-Do-plugins) repository.
   Do not run `npm publish`.
10. **Semantic versioning.** Tags are `vX.Y.Z`, release titles equal the tag,
    and the APK attachment is named `To-Do-vX.Y.Z.apk`.
11. **Commit version suffix — bump commit only.** Only the dedicated *bump*
    commit carries a version suffix: `(API X.Y, vA.B.C)` when the Bridge API
    changed, otherwise `(vA.B.C)`. Feature, fix, refactor, test and docs
    commits carry **no** suffix, even when shipping in the same release. The
    API number is major.minor with no `v`; the app version is three-part with
    `v`. Standardized from `v0.9.0` (API 2.3) — do not rewrite earlier
    commits. See `rules/release-and-ci.md`.
11a. **API version follows SemVer strictly — never bump reflexively.** The
    Bridge API version is NOT updated just because a release happens. Only a
    change to the public API contract (`require('todo')` surface plus the
    documented payload contract) bumps it: breaking → major, additive → minor,
    compatible fix → patch, **no API change → do not touch it at all**. New
    optional payload fields are additive (minor at most), never major. Never
    invent a reason to bump, and never advance the major version to signal a
    "restructuring" when the namespace/method/option/field surface is intact.
    See `rules/release-and-ci.md`.
12. **Breaking-change marker.** A commit that breaks the public Bridge API
    (major API bump) uses `<type>!:` (e.g. `feat!:`), in addition to the version
    suffix. Applies from Bridge API 3.0.0 (`v0.12.0`) onward; do not rewrite
    earlier commits to add `!`. See `rules/release-and-ci.md`.
13. **Host is generic, plugins own the domain.** Never add business-specific
    cards or sections (vocab, trend, habits, ...) to the host. Add/extend a
    generic capability and let plugins express their domain with it. See
    `rules/generality-and-permissions.md`.
14. **Minimise privilege, maximise API.** Grant permissions sparingly via
    explicit allowlists with host-stamped identity; expose host abilities
    through the documented public Bridge API as widely as safely possible.
    See `rules/generality-and-permissions.md`.
15. **Do not hardcode — reserve extension points.** Use named host constants
    and per-card overrides with defaults; keep new fields optional and
    backward compatible. See `rules/generality-and-permissions.md`.
16. **Release order; commit+push automatic, release asks first.** A release
    runs in this order: feature/fix commits (no suffix) → bump commit (the only
    version change + only suffix) → docs commit if any (no suffix) → `git push`
    → `git tag vX.Y.Z` → GitHub release with APK. Once work is implemented and
    verified (analyze/test/build), **commit + push are done directly without
    asking**. **Release** (tag + GitHub release with APK) is a separate gate:
    ask the user for confirmation before doing it, even when a bump commit is
    already in place. An explicit "release/publish" request is itself the
    confirmation. See `rules/release-and-ci.md`.
17. **Render ownership + tab-only UI extensions.** Generic cards render in the
    plugin tab by default; a card opts into the home screen with
    `mirrorToHome: true` (homeCards are home-only by definition). Tab-local UI
    such as the tab sidebar uses `tab`-prefixed names (`tabSidebar`,
    `PluginTabSidebar`) and is never confused with host navigation surfaces.
    Its items are generic data (`id`/`label`/`icon`/`target`) with no business
    meaning in the host. See `rules/generality-and-permissions.md`.

## Build environment invariants (CPF SDK)

The CPF Flutter toolchain checks for a HarmonyOS SDK whenever `ohos/` exists.
Never bypass it with `flutter build apk --no-pub`: that skips generation of
`GeneratedPluginRegistrant.java` and the APK crashes on launch with
`PlatformException(channel-error, ... SharedPreferencesApi.getAll ...)`.

Required setup before any build:

```bash
flutter config --ohos-sdk <DevEco/HarmonyOS SDK path>
# or: export HOS_SDK_HOME=<path>
flutter pub get            # generates GeneratedPluginRegistrant.java
flutter build apk --release # no --no-pub
```

In this repository the placeholder SDK path is `/opt/hos-sdk` (contains only
`hmscore/` and `openharmony/`). Gradle uses Tencent Cloud mirrors; see
`scripts/patch_flutter_gradle.sh`. The Flutter engine AAR must stay on the
upstream repository controlled by `FLUTTER_STORAGE_BASE_URL`.

## Required commands before declaring work done

```bash
flutter analyze
flutter test
flutter build apk --release
```

There is no CI. Releases are prepared manually with `scripts/release.sh`, which
builds and names the APK `To-Do-vX.Y.Z.apk` for attachment to a GitHub release.

## Rule index

- `rules/engineering-standards.md` — commits, Dart strictness, function size.
- `rules/theme-and-i18n.md` — monochrome theme and bilingual string rules.
- `rules/plugin-protocol.md` — manifest schema and Node-compatible runtime.
- `rules/build-environment.md` — CPF SDK, HOS_SDK_HOME, Gradle mirrors.
- `rules/release-and-ci.md` — semantic versioning, tags, APK artifacts, commit version suffix (bump commit only), and the release sequence / three distinct actions.
- `rules/generality-and-permissions.md` — generic host, plugin-owned domains, least privilege + open API, no hardcoding.
