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

## Manual release

- Releases are prepared and published manually; this repository has no CI.
- Build with `bash scripts/release.sh` (runs `flutter analyze`, `flutter test`,
  `flutter build apk --release`, then copies the APK to `To-Do-vX.Y.Z.apk`).
- Create a git tag `vX.Y.Z` and a GitHub release with the same title, then attach
  `To-Do-vX.Y.Z.apk`.
- Never commit credentials, signing keys or PAT tokens.
