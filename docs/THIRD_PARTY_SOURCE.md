# 第三方源码与重新构建

每个正式二进制版本都应与同一 Release 中的 `ThirdParty-Sources.zip` 一起分发。1.2.2 的对应源码包见 [v1.2.2 Release](https://github.com/Orynnx/AstraNCM/releases/tag/v1.2.2)。源码包包含上游源码归档、构建脚本、逐库清单和从原生库读取的 FFmpeg 配置。

## 来源

- Android 的 Maven 组件为 `com.antonkarpenko:ffmpeg-kit-audio:2.3.0`。其原生库与 [Android 源码提交](https://github.com/sk3llo/ffmpeg_kit_flutter_android/tree/3d15876f0ee4)中的文件逐一比对。上游 [Android NOTICE](../licenses/native-android/NOTICE.txt) 记录了 FFmpegKit 构建提交、各编解码库提交和补丁。Android 构建会在 FFmpeg 源码上应用 FFmpegKit 的 saf 协议补丁。
- Windows 使用 FFmpegKit 8.1.3 audio 动态库。随包 DLL 的逐项摘要与 [Windows NOTICE](../licenses/native-windows/NOTICE.txt) 一致。源码包含该清单列出的 MSYS2 源码包，内有上游源码、PKGBUILD 和补丁。
- FFmpeg 为 n8.1.3。两个平台的 FFmpegKit 构建脚本分别来自 `android-apple-8.1.3` 和 `windows-8.1.3`。Android 依赖的子模块源码单独提供。

## 修改库与重新构建

Windows 的原生 DLL 位于可执行文件旁。可使用相同 ABI 的修改版 DLL 替换，必要时同时替换其依赖。FFmpegKit Windows 插件支持通过 `FFMPEGKIT_LOCAL_DIR` 指向包含 `bin` 的本地构建目录。

Android 将共享库放在 APK 的 `lib/<ABI>/` 下。使用源码包的 FFmpegKit Android 构建脚本生成兼容 ABI 的修改版库，替换 Android Maven AAR 中对应的 `jni/<ABI>/` 文件。将修改后的 AAR 作为本地 Maven 依赖，并在构建中替换 `com.antonkarpenko:ffmpeg-kit-audio:2.3.0`，再运行 Flutter Android 构建。自行签名的 APK 可在允许安装的设备上安装。覆盖已有应用需要原签名，使用其他签名时应先备份数据并卸载原应用。

具体构建工具、许可证与各库版本以源码包中的上游清单和脚本为准。各库保留原许可证。不得限制许可证允许的库修改和为调试修改所需的逆向工程。
