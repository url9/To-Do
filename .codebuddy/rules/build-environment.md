---
description: CPF Flutter SDK, HarmonyOS placeholder and Gradle mirror rules. Apply to android/** and build scripts.
alwaysApply: false
paths: android/**,scripts/**,pubspec.yaml
---

# Build environment rules

## HarmonyOS SDK check

The CPF Flutter toolchain validates a HarmonyOS SDK whenever `ohos/` exists.
Configure it before `pub get` or `build`:

```bash
flutter config --ohos-sdk <path>
# or: export HOS_SDK_HOME=<path>
```

A placeholder directory containing `hmscore/` and `openharmony/` is enough for
the presence check. HarmonyOS NEXT remains a placeholder; no OHOS artifacts
are built or released.

## Never use --no-pub

`flutter build apk --no-pub` skips `GeneratedPluginRegistrant.java`, and the
installed APK crashes at startup with
`PlatformException(channel-error, ... SharedPreferencesApi.getAll ...)`.
Always run `flutter pub get` and `flutter build apk --release` normally.

## Gradle mirrors

- Gradle distribution: `mirrors.cloud.tencent.com/gradle/gradle-8.12-all.zip`.
- Plugin management: Tencent `gradle-plugins` then `maven-public`.
- Project repositories: Tencent `maven-public`.
- `flutter_tools/gradle/settings.gradle.kts` uses `FAIL_ON_PROJECT_REPOS` with
  both Tencent repositories; see `scripts/patch_flutter_gradle.sh`.
- The Flutter engine AAR (`io.flutter:flutter_embedding_release`) is NOT on
  the Tencent mirror. Leave it untouched; it is injected by `FlutterPlugin.kt`
  from `FLUTTER_STORAGE_BASE_URL`.
