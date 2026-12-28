# AstraNCM Dump · NCM 音频解密与转换工具

**AstraNCM Dump 是一款开源的网易云音乐 NCM 音频解密工具**，支持在 Windows 和 Android 上将本地 `.ncm` 文件解密转换为 MP3、FLAC 等常见音频格式。还可批量编辑音乐标签、匹配歌词和制作专辑封面。

音频在本机处理，原文件保持不变。项目基于 Flutter 和 Dart 开发，支持桌面与移动端界面。

AstraNCM Dump is an open-source NCM audio decryptor and converter for Windows and Android, with music tag editing and cover art tools.

## 界面预览

![转换工作台](docs/screenshots/workspace.png)

| 深色界面 | 封面制作 |
| --- | --- |
| ![深色界面](docs/screenshots/dark-mode.png) | ![封面制作](docs/screenshots/cover-studio.png) |

<img src="docs/screenshots/mobile-editor.png" alt="手机歌曲信息编辑" width="260">

以上为使用示例数据渲染的界面截图。

## NCM 解密与音频转换

- **NCM 解密** — 批量解密本地网易云音乐 `.ncm` 文件，支持导出 MP3、FLAC、AAC/M4A 和 WAV。
- **音频格式转换** — 导入 MP3、FLAC、M4A 和 WAV。Windows 支持拖放文件。
- 转换为 MP3、FLAC、AAC/M4A 或 WAV。普通音频也可只保存标签，保留原编码。
- 编辑标题、歌手、专辑、曲号、流派、封面和歌词，支持批量编辑、预览与撤销。
- 从文件名提取标签，按需查询 Apple 目录和 LRCLIB 补全信息。联网查询由用户发起，不上传音频。
- 在本机制作封面，支持图片裁切、文字与配色调整、共用或逐首生成。
- Android 支持后台转换、暂停、继续与任务恢复。已完成的导出会保留。

原文件保持不变，重名导出自动编号。WAV 不内嵌封面和歌词，可另存 LRC。有损音频转为 FLAC 不会恢复已丢失的音质。

## 安装

在本仓库的 **Releases** 页面下载发布包。

| 平台 | 文件 |
| --- | --- |
| Windows 10/11 x64 | `Windows-Setup.exe` 安装版或 `Windows-x64.zip` 便携版 |
| Android 7.0+ | `Android.apk`，支持 ARM64 和 x86-64 |

便携版需完整解压后运行 `astra_ncm.exe`。Windows 安装器未使用商业代码签名，系统可能提示未知发布者。Android 覆盖升级需要相同签名。当前没有公开在线更新服务。

## 从源码运行

需要 Flutter 3.44.9 / Dart 3.12.2 对应的开发环境。Windows 构建需要 Visual Studio 的 C++ 桌面开发工具；Android 构建需要 Android SDK 和 NDK。

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

发布构建

```powershell
flutter build windows --release
flutter build apk --release --target-platform android-arm64,android-x64
```

Android 发布签名需在本机配置，私钥不随源码提供。配置方法、打包工具与集成测试见 [构建说明](docs/BUILD.md)。

## 项目结构

| 目录 | 内容 |
| --- | --- |
| `lib/core` | NCM 解析、标签与文件发布 |
| `lib/services` | 音频处理、批量任务、匹配与更新 |
| `lib/ui` | 工作台、标签编辑和封面界面 |
| `android`、`windows` | 平台集成 |
| `test`、`integration_test` | 单元、界面和平台集成测试 |
| `tools` | 测试辅助与发布打包 |

## 兼容性与限制

NCM 测试使用合成样本，尚需真实客户端文件验证不同版本的兼容性。Android 实体设备、Windows ARM64 和干净 Windows 系统的完整验收尚未完成。部分罕见私有标签与章节不保证完整保留。详见 [验收记录](docs/VERIFICATION.md)。

## 许可

项目自有代码采用 [MIT](LICENSE) 许可证。第三方组件各自适用其许可证，FFmpegKit / FFmpeg 的许可和源码入口见 [第三方声明](THIRD_PARTY_NOTICES.md)。应用不附带商业歌曲。请仅处理有权使用的音频、封面和歌词。

每个正式 Release 同时提供第三方对应源码包。组件版本、构建配置与修改库的方法见 [第三方源码说明](docs/THIRD_PARTY_SOURCE.md)。

版本变更见 [更新记录](docs/CHANGELOG.md)。
