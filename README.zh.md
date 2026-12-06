# To Do

[English](README.md) | 简体中文

一款基于 [CPF Flutter 分支](https://gitcode.com/CPF-Flutter/flutter_flutter) 的黑白主题通用待办应用。当前以安卓为构建目标，鸿蒙 NEXT（`ohos/`）为预留占位。

核心是一个通用待办应用，不硬编码目标或功能页签。应用附带少量可选内置模块，它们用与第三方插件相同的公开 API 构建，且都可关闭。安装插件后可获得更多页签、目标和快捷操作。

## 功能

- 严格的黑白视觉，支持跟随系统 / 浅色 / 深色模式。
- 中英双语界面。
- 通用待办：优先级、截止日期、搜索、时长记录（长按任务）。
- 本地持久化，支持导出 / 导入。
- **插件市场**，内置 Node 兼容运行时：
  - 导入 `.js`、`.zip`、`.tgz` 插件文件；
  - npm 风格安装（包名或 tarball 地址）；
  - 插件可贡献自己的导航页签、目标与快捷操作；
  - 定制插件不发布到 npm。

## 插件

插件与应用分开分发，插件仓库为
[https://github.com/url9/To-Do-plugins](https://github.com/url9/To-Do-plugins)。清单契约以及插件如何通过 `contributes.tabs` 声明页签，见
[assets/bridge/README.md](assets/bridge/README.md)。

## 构建

CPF SDK 只要项目里存在 `ohos/` 就会检查鸿蒙 SDK。不要用 `--no-pub`：会跳过 `GeneratedPluginRegistrant.java`，APK 启动即崩溃。构建前用 `flutter pub get`（不要加 `--no-pub`）。

```bash
export HOS_SDK_HOME=/path/to/hos-sdk   # 或：flutter config --ohos-sdk /path/to/hos-sdk
bash scripts/patch_flutter_gradle.sh /path/to/flutter
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Gradle 使用腾讯云镜像；Flutter 引擎 AAR 保持上游源，由 `FLUTTER_STORAGE_BASE_URL` 控制。

## 发布

仅使用语义化版本。tag 为 `vX.Y.Z`，release 标题与 tag 一致，APK 附件名为 `To-Do-vX.Y.Z.apk`。贡献约束见 [.codebuddy/CODEBUDDY.md](.codebuddy/CODEBUDDY.md)。

## 许可

Apache-2.0。见 [LICENSE](LICENSE) 与 [NOTICE](NOTICE)。
