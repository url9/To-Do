#!/usr/bin/env bash
# Build the release APK and name it To-Do-vX.Y.Z.apk.
# Requires HOS_SDK_HOME (or flutter config --ohos-sdk) and a configured Flutter.
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION=$(grep -m1 '^version:' pubspec.yaml | sed -E 's/^version:[[:space:]]*([0-9]+\.[0-9]+\.[0-9]+).*/\1/')
TAG="v${VERSION}"

flutter pub get
flutter analyze
flutter test
flutter build apk --release

cp build/app/outputs/flutter-apk/app-release.apk "To-Do-${TAG}.apk"
echo "Created To-Do-${TAG}.apk"
