# Contributing

Thanks for helping improve To Do.

## Before you start

Read [`.codebuddy/CODEBUDDY.md`](.codebuddy/CODEBUDDY.md) and the scoped rules
under `.codebuddy/rules/`. They are part of the project contract.

## Local setup

1. Clone the CPF Flutter fork and check out `oh-3.35.7-release`.
2. Configure a HarmonyOS SDK path (a placeholder directory is enough for
   Android-only work): `flutter config --ohos-sdk <path>`.
3. Run `bash scripts/patch_flutter_gradle.sh <flutter-sdk-root>`.
4. Run `flutter pub get`. Never use `--no-pub` for builds.
5. Run `flutter analyze`, `flutter test` and `flutter build apk --release`.

## Rules

- Conventional Commits only.
- English in all committed prose; localization strings go into both ARB files.
- Monochrome UI only; no chromatic colors.
- New functionality that is not core to the todo app should be a plugin under
  the [To-Do-plugins](https://github.com/url9/To-Do-plugins) repository, not hard-coded into the app.
- Do not publish custom plugins to npm.

## Pull requests

Keep PRs focused, include tests for behavior changes, and update the README or
docs when the plugin protocol or build setup changes.
