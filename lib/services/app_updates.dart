import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

const appVersion = '1.2.2';
const releaseNotes =
    '精简全界面文案；修复空选择编辑器；修复标签模式下单首 NCM 转换';
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(v)) {
      throw const FormatException('版本号格式应为 x.y.z');
    }
    return v.split('.').map(int.parse).toList();
  }

  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = x[i].compareTo(y[i]);
    if (d != 0) return d;
  }
  return 0;
}

class AppRelease {
  final String version, notes, sha256sum;
  final Uri url;
  AppRelease(this.version, this.notes, this.url, this.sha256sum);
  factory AppRelease.fromJson(Map<String, dynamic> json, String platform) {
    final asset = Map<String, dynamic>.from(json['assets'][platform]);
    final url = Uri.parse(asset['url']);
    final hash = asset['sha256'].toString().toLowerCase();
    if (url.scheme != 'https' ||
        url.host.isEmpty ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException('更新包需要 HTTPS 地址和 SHA-256');
    }
    final version = json['version'].toString();
    compareVersions(version, appVersion);
    return AppRelease(version, json['notes']?.toString() ?? '', url, hash);
  }
}

class AppUpdates {
  final http.Client client;
  AppUpdates({http.Client? client}) : client = client ?? http.Client();
  void close() => client.close();
  Future<AppRelease> check(String feed, String platform) async {
    final uri = Uri.parse(feed.trim());
    if (uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('请输入 HTTPS 更新源地址');
    }
    final response = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw HttpException('更新源返回 ${response.statusCode}');
    }
    final data = <int>[];
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 20),
    )) {
      data.addAll(chunk);
      if (data.length > 128 * 1024) throw const FormatException('更新清单过大');
    }
    return AppRelease.fromJson(jsonDecode(utf8.decode(data)), platform);
  }

  Future<File> download(
    AppRelease release,
    Directory workspace,
    String extension,
    void Function(double) progress,
  ) async {
    final response = await client
        .send(http.Request('GET', release.url))
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw HttpException('下载返回 ${response.statusCode}');
    }
    const limit = 512 * 1024 * 1024;
    if ((response.contentLength ?? 0) > limit) {
      throw const FormatException('更新包超过 512 MB');
    }
    final file = File(
      p.join(
        workspace.path,
        'updates',
        'AstraNCM-${release.version}.$extension.part',
      ),
    );
    await file.parent.create(recursive: true);
    final sink = file.openWrite();
    var bytes = 0;
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        bytes += chunk.length;
        if (bytes > limit) throw const FormatException('更新包过大');
        sink.add(chunk);
        progress(
          response.contentLength == null ? 0 : bytes / response.contentLength!,
        );
      }
      await sink.flush();
      await sink.close();
      if (bytes == 0 ||
          (response.contentLength != null && bytes != response.contentLength)) {
        throw const FormatException('下载不完整');
      }
      if ((await sha256.bind(file.openRead()).first).toString() !=
          release.sha256sum) {
        throw const FormatException('更新包校验失败，未启用安装');
      }
      return file.rename(file.path.replaceFirst(RegExp(r'\.part$'), ''));
    } catch (_) {
      await sink.close();
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }
}
