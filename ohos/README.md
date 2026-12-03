# HarmonyOS NEXT placeholder

This directory is reserved for HarmonyOS NEXT support. The current release
targets Android only; no OHOS artifacts are built or published.

The CPF Flutter toolchain checks for a HarmonyOS SDK whenever this directory
exists. Configure a path before `flutter pub get` / `flutter build apk`:

```bash
flutter config --ohos-sdk /path/to/hos-sdk
# or: export HOS_SDK_HOME=/path/to/hos-sdk
```

Never use `flutter build apk --no-pub`; it skips
`GeneratedPluginRegistrant.java` and the installed APK crashes at startup.
