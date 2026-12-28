# 版本、安装与更新

v1.2.0+3 使用与 v1.1 相同的 Android 私有发布证书。Android APK 可覆盖升级；密钥不包含在源码交付中。Windows 安装器使用固定 AppId、当前用户目录和卸载记录，覆盖安装保留应用工作区。Windows 安装包没有商业 Authenticode 签名。

默认使用手动升级：安装新的 APK 或 Windows Setup 即可。项目没有发布公开更新服务器，不会把一个不存在的地址展示成可用服务。高级更新源由维护者配置。

## 自建更新清单

将安装包和以下 JSON 部署到自己可管理的 HTTPS 地址。所有下载 URL 必须为 HTTPS，SHA-256 必须对应实际文件；可以使用 `dist/SHA256SUMS.txt`。以下域名是示例占位，不能直接填写使用。

```json
{
  "version": "1.2.1",
  "notes": "该版本的具体改动",
  "assets": {
    "android": {
      "url": "https://updates.example.com/AstraNCM-1.2.1-Android.apk",
      "sha256": "填写实际64位十六进制SHA256"
    },
    "windows": {
      "url": "https://updates.example.com/AstraNCM-1.2.1-Windows-Setup.exe",
      "sha256": "填写实际64位十六进制SHA256"
    }
  }
}
```

清单限制 128 KB，安装包限制 512 MB。下载先写临时文件，校验通过才提供安装入口，损坏包不会安装。Android 安装前还要求应用包名及签名与当前版本一致；系统安装许可由系统页面控制。Windows 打开常规安装器。暂停或转换期间不能安装更新。

HTTPS 清单维护者是信任来源，SHA-256 提供下载完整性，不能替代发布者签名。更新源地址保存在本机设置中。
