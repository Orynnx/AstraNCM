# 第三方软件与许可

AstraNCM 自有代码采用根目录 MIT 许可证。第三方组件保留各自的版权和许可条件。MIT 不覆盖 FFmpeg、FFmpegKit 或其依赖。

## 音频库

本应用使用 FFmpeg 和 FFmpegKit。随包 FFmpeg 为 LGPL-3.0-or-later，其他库的具体许可证见逐库清单。应用允许为调试 LGPL 库修改而进行必要的逆向工程。

- Android 原生组件清单、版本、源码地址及构建信息见 [Android NOTICE](licenses/native-android/NOTICE.txt)。
- Windows 原生组件清单、版本、源码地址及构建信息见 [Windows NOTICE](licenses/native-windows/NOTICE.txt)。
- 完整许可证文本位于相应的 `licenses/native-android` 和 `licenses/native-windows` 目录。应用内也可通过「查看许可」阅读。
- 对应源码、构建脚本和重新链接说明见 [第三方源码说明](docs/THIRD_PARTY_SOURCE.md)。

Flutter、Dart 包和其他依赖的许可证随应用许可清单提供。Windows 的 Microsoft Visual C++ 运行库适用 Microsoft 的可再分发许可。

联网匹配使用 Apple 目录与 LRCLIB。查询服务、封面和歌词内容受其各自条款及权利人权利约束。应用不附带商业歌曲。
