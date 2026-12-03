#!/usr/bin/env bash
# Patch the CPF Flutter SDK's Gradle settings to use Tencent Cloud mirrors.
# The Flutter engine AAR is intentionally left on the upstream repository: it
# is injected by FlutterPlugin.kt via FLUTTER_STORAGE_BASE_URL and is not
# present on the Maven mirror.
set -euo pipefail

SDK_ROOT="${1:-${FLUTTER_ROOT:-}}"
if [[ -z "$SDK_ROOT" ]]; then
  echo "usage: $0 <flutter-sdk-root>" >&2
  exit 1
fi

SETTINGS="$SDK_ROOT/packages/flutter_tools/gradle/settings.gradle.kts"
if [[ ! -f "$SETTINGS" ]]; then
  echo "settings.gradle.kts not found at $SETTINGS" >&2
  exit 1
fi

python3 - "$SETTINGS" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old = """dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}"""
new = """pluginManagement {
    repositories {
        // Plugin markers such as org.gradle.kotlin.kotlin-dsl:5.1.2 live here.
        maven("https://mirrors.cloud.tencent.com/nexus/repository/gradle-plugins/")
        maven("https://mirrors.cloud.tencent.com/nexus/repository/maven-public/")
        gradlePluginPortal()
        google()
        mavenCentral()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        // Tencent Cloud mirrors: plugin markers and Maven artifacts.
        maven("https://mirrors.cloud.tencent.com/nexus/repository/gradle-plugins/")
        maven("https://mirrors.cloud.tencent.com/nexus/repository/maven-public/")
        google()
        mavenCentral()
    }
}"""
if old in text:
    path.write_text(text.replace(old, new), encoding="utf-8")
    print("patched:", path)
elif "mirrors.cloud.tencent.com/nexus/repository/gradle-plugins/" in text and "pluginManagement" in text:
    print("already patched:", path)
else:
    print("warning: repositories block not replaced, check manually:", path, file=sys.stderr)
PY
