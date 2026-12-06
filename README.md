# To Do

English | [简体中文](README.zh.md)

A monochrome, plugin-powered general todo app built with the
[CPF Flutter fork](https://gitcode.com/CPF-Flutter/flutter_flutter). Android is
the active target; HarmonyOS NEXT (`ohos/`) is reserved as a placeholder.

The core app is a general todo list with no hard-coded goals or feature tabs.
A small set of optional built-in modules, built with the same public plugin
API, ships with the app; all of them can be turned off. Install plugins to add
more tabs, goals and quick actions.

## Features

- Strict black-and-white UI with system / light / dark modes.
- Bilingual interface: English and Simplified Chinese.
- General todo list with priorities, due dates, search and time logging.
- Local persistence with export / import.
- **Plugin market** with a Node-compatible in-app runtime:
  - import `.js`, `.zip` or `.tgz` plugin files,
  - npm-style install from a package name or tarball URL,
  - plugins may contribute their own navigation tabs, goals and quick actions,
  - custom plugins are never published to npm.

## Plugins

Plugins are distributed separately from the app, in
[https://github.com/url9/To-Do-plugins](https://github.com/url9/To-Do-plugins). See
[assets/bridge/README.md](assets/bridge/README.md) for the manifest contract and
how a plugin declares a tab via `contributes.tabs`.

## Build

The CPF SDK checks for a HarmonyOS SDK whenever `ohos/` exists. Never use
`--no-pub`: it skips `GeneratedPluginRegistrant.java` and the APK crashes at
startup. Use `flutter pub get` (no `--no-pub`) before building.

```bash
export HOS_SDK_HOME=/path/to/hos-sdk   # or: flutter config --ohos-sdk /path/to/hos-sdk
bash scripts/patch_flutter_gradle.sh /path/to/flutter
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Gradle uses Tencent Cloud mirrors. The Flutter engine AAR stays on the
upstream repository controlled by `FLUTTER_STORAGE_BASE_URL`.

## Releases

Semantic versioning only. Tags are `vX.Y.Z`, release titles equal the tag, and
the APK attachment is `To-Do-vX.Y.Z.apk`. See
[.codebuddy/CODEBUDDY.md](.codebuddy/CODEBUDDY.md) for contribution invariants.

## License

Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
