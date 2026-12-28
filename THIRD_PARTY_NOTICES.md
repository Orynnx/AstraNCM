# 第三方软件

本应用的 Flutter/Dart 界面与本地 NCM/标签实现采用根目录 LICENSE。第三方组件继续适用各自许可证。应用「偏好设置 → 关于 → 查看许可」提供 Flutter 包的许可文本。

FFmpegKit Audio / FFmpeg 原生媒体组件采用 LGPL-3.0 或其兼容组件许可证。许可证正文位于 `licenses/FFmpegKit-LGPL-3.0.txt`。本项目允许为调试 LGPL 组件修改而进行必要的逆向工程，不限制用户替换动态库。

- FFmpegKit Flutter fork 与对应构建脚本：https://github.com/sk3llo/ffmpeg_kit_flutter
- 本次 Windows 二进制发布：https://github.com/sk3llo/ffmpeg_kit_flutter/releases/tag/8.1.2-audio
- Flutter 插件固定版本及源码：https://pub.dev/packages/ffmpeg_kit_flutter_new_audio/versions/2.5.2
- FFmpeg 源码和许可证：https://ffmpeg.org/download.html / https://ffmpeg.org/legal.html
- LAME（LGPL）、Opus、Ogg/Vorbis、FLAC、Speex、SoXR、Shine、TwoLAME、AMR 等随音频发行版提供；来源和构建选项见上述 fork。应用没有链接 GPL 视频编码器。
- Flutter（BSD-3-Clause）：https://github.com/flutter/flutter
- PointyCastle（MIT）：https://pub.dev/packages/pointycastle
- file_picker / desktop_drop / path / path_provider / http / crypto：许可证通过 Flutter NOTICE 与源码包内 pubspec.lock 对应。
- Windows 随包 Microsoft Visual C++ Runtime 为 Microsoft 可再分发组件，适用 Microsoft Visual Studio 的分发许可。

联网数据源：Apple iTunes Search API 与 LRCLIB。查询服务、封面和歌词内容各自受提供者及权利人约束；本软件不附带其商业音乐资源。
