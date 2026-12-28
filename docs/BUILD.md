# 构建与维护

本次环境：Windows 11、Flutter 3.44.9 / Dart 3.12.2、Visual Studio 18 Community C++ 工具链、Android SDK 36、NDK 28.2.13676358。依赖版本锁定在 pubspec.lock。

```powershell
flutter pub get
flutter analyze
flutter test test
flutter test integration_test/audio_pipeline_test.dart -d windows
flutter devices
flutter test integration_test/audio_pipeline_test.dart -d <当前模拟器编号>
flutter build windows --release
flutter build apk --release --target-platform android-arm64,android-x64
```

Android 使用项目私有 `.local/release.jks` 签名。`.local/signing.properties` 包含 storeFile/storePassword/keyAlias/keyPassword，已从版本控制、交付源码压缩包排除。务必安全备份这两个文件，后续覆盖升级必须使用同一证书。源码包接收者需创建自己的签名；自己的新证书不能覆盖已安装的本次版本。

Gradle 依赖下载需要可达 Google Maven/Maven Central。本次构建仅给进程设置了已有本机代理；应用与仓库没有硬编码本机代理。没有更改系统网络配置。

音频依赖：`ffmpeg_kit_flutter_new_audio 3.0.0`；Windows CMake 下载 `8.1.3-audio` 发布的原生库。Android 由同一插件的 Maven 依赖提供。无需原 FFmpegKit 已下架的旧二进制。

Windows 交付目录需包含 Release 中全部 runtime DLL/data，以及 Visual C++ x64 CRT 运行库。`tools/package_release.ps1` 完成复制、打包和 SHA-256 清单。目录分发允许替换 LGPL 动态库；原生库源码与构建入口见 THIRD_PARTY_NOTICES.md。

v1.2 的安装器使用官方 Inno Setup 6.7.3。先运行 `tools/package_release.ps1` 生成版本目录，再运行 `ISCC.exe tools/installer.iss`；可用 `/DAppVersion=1.2.0` 指定版本。源代码用 `python tools/package_source.py` 打包，最后重新生成 SHA-256 清单以包含 Setup 和源码。首次安装或升级过程中只改当前用户安装目录，不需要管理员权限。

新增定向验收：`flutter test integration_test/v12_acceptance_test.dart -d windows` 或指定 Android 模拟器；检查实际暂停恢复和标签保存的音频包哈希。后台验证入口为 `integration_test/background_pipeline_test.dart`，需要测试宿主在 `ready.json` 出现后隐藏活动/锁屏，在 `done.json` 出现后唤醒并创建 `resume.ok`。所有 Android CLI 操作必须指定模拟器编号，不能因为其他设备在线而默认使用实体手机。

`tools/ncm_ref.py` 是 Claude 独立提供的参考实现，只用于测试。`tools/prepare_fixtures.py` 利用已有本机 FFmpeg DLL 生成合成双声道样本，生成过程中不下载音乐。Python 开发测试依赖 cryptography、Pillow，独立标签验收额外使用 mutagen。


第三方组件的发布义务、源码包与替换库方法见 [第三方源码说明](THIRD_PARTY_SOURCE.md)。发布二进制时应同时提供对应源码包。
