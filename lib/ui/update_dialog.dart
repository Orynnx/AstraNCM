import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_updates.dart';
import '../services/audio_engine.dart';
import '../services/library_controller.dart';

class UpdateDialog extends StatefulWidget {
  final LibraryController controller;
  const UpdateDialog({super.key, required this.controller});
  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  late final feed = TextEditingController(
    text: widget.controller.settings.updateFeed,
  );
  final updates = AppUpdates();
  AppRelease? release;
  File? package;
  bool busy = false, advanced = false;
  double progress = 0;
  String? message;
  String? errorDetails;
  void reportFailure(String summary, Object error) {
    if (!mounted) return;
    setState(() {
      message = error is FormatException ? error.message : summary;
      errorDetails = error.toString();
    });
  }

  @override
  void dispose() {
    feed.dispose();
    updates.close();
    super.dispose();
  }

  Future<void> check() async {
    setState(() {
      busy = true;
      message = null;
      errorDetails = null;
      release = null;
      package = null;
    });
    try {
      final result = await updates.check(
        feed.text,
        Platform.isAndroid ? 'android' : 'windows',
      );
      widget.controller.settings.updateFeed = feed.text.trim();
      widget.controller.changed();
      if (mounted) {
        setState(() {
          release = result;
          message = compareVersions(result.version, appVersion) > 0
              ? '有新版本 ${result.version}'
              : '已是最新版本';
        });
      }
    } catch (e) {
      reportFailure('检查更新失败', e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> download() async {
    setState(() {
      busy = true;
      message = null;
      errorDetails = null;
    });
    try {
      final file = await updates.download(
        release!,
        widget.controller.workspace,
        Platform.isAndroid ? 'apk' : 'exe',
        (v) {
          if (mounted) setState(() => progress = v);
        },
      );
      if (mounted) {
        setState(() {
          package = file;
          message = '下载完成，校验通过';
        });
      }
    } catch (e) {
      reportFailure('下载失败', e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> install() async {
    if (widget.controller.activeRun) return;
    try {
      if (Platform.isAndroid) {
        await AudioEngine.storage.invokeMethod('installUpdate', {
          'path': package!.path,
        });
      } else {
        await Process.start(package!.path, [], mode: ProcessStartMode.detached);
      }
    } catch (e) {
      reportFailure(
        e is PlatformException && e.code == 'permission'
            ? '请允许 AstraNCM 安装更新，再次点击安装'
            : '无法打开安装程序',
        e,
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('版本与更新'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('当前版本 $appVersion'),
            const SizedBox(height: 12),
            ...releaseNotes
                .split('；')
                .map(
                  (line) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $line'),
                  ),
                ),
            const SizedBox(height: 20),
            const Text('暂无在线更新，新版本覆盖安装即可'),
            if (Platform.isWindows)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('安装包未签名，系统可能提示"未知发布者"'),
              ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() => advanced = !advanced),
              child: const Text('自定义更新源'),
            ),
            const SizedBox(height: 12),
            if (advanced)
              TextField(
                controller: feed,
                enabled: !busy,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: '更新源地址（https://）'),
              ),
            if (release != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(release!.notes),
              ),
            if (busy)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(
                  value: progress > 0 ? progress : null,
                ),
              ),
            if (errorDetails != null)
              TextButton(
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: errorDetails!)),
                child: const Text('复制错误信息'),
              ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(message!),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
      if (package != null)
        FilledButton(
          onPressed: busy || widget.controller.activeRun ? null : install,
          child: const Text('安装'),
        )
      else if (release != null &&
          compareVersions(release!.version, appVersion) > 0)
        FilledButton(onPressed: busy ? null : download, child: const Text('下载'))
      else if (advanced)
        FilledButton(
          onPressed: busy || feed.text.trim().isEmpty ? null : check,
          child: const Text('检查更新'),
        ),
    ],
  );
}
