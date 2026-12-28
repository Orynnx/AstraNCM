import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models.dart';
import '../services/library_controller.dart';
import 'metadata_dialog.dart';
import '../services/tag_updates.dart';
import '../services/metadata_search.dart';
import 'failure_message.dart';
import 'theme.dart';
import 'error_feedback.dart';
import 'cover_studio.dart';
import 'tag_field.dart';
import 'cover_crop.dart';

class TagEditor extends StatefulWidget {
  final MusicJob job;
  final LibraryController controller;
  final bool modal;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onRemove;
  final int position;
  final int totalCount;
  const TagEditor({
    super.key,
    required this.job,
    required this.controller,
    this.modal = false,
    this.onPrevious,
    this.onNext,
    this.onRemove,
    this.position = 1,
    this.totalCount = 1,
  });
  @override
  State<TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<TagEditor> {
  late Map<String, TextEditingController> fields;
  bool busy = false;
  bool saved = false;
  Timer? savedTimer;
  Timer? highlightTimer;
  Set<String> highlighted = {};
  String? pendingCoverUrl;
  MusicJob get job => widget.job;
  @override
  void initState() {
    super.initState();
    fields = {
      for (final e in job.tags.toJson().entries)
        e.key: TextEditingController(text: e.value),
    };
  }

  @override
  void dispose() {
    savedTimer?.cancel();
    highlightTimer?.cancel();
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void commit([String? edited]) {
    if (widget.controller.activeRun) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (edited != null) {
      if (fields[edited]!.text.isEmpty) {
        job.clearedTags.add(edited);
      } else {
        job.clearedTags.remove(edited);
      }
    }
    job.tags = MusicTags.fromJson({
      for (final e in fields.entries) e.key: e.value.text,
    });
    widget.controller.markEdited(job);
    showSaved();
  }

  void showSaved() {
    if (!mounted) return;
    savedTimer?.cancel();
    setState(() => saved = false);
    savedTimer = Timer(const Duration(milliseconds: 400), () async {
      await widget.controller.persist();
      if (!mounted ||
          (widget.controller.notice?.startsWith('保存工作区失败') ?? false)) {
        return;
      }
      setState(() => saved = true);
      savedTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => saved = false);
      });
    });
  }

  void refreshFields() {
    for (final e in job.tags.toJson().entries) {
      fields[e.key]!.text = e.value;
      if (e.value.isNotEmpty) job.clearedTags.remove(e.key);
    }
    widget.controller.markEdited(job);
    showSaved();
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> chooseCover() async {
    if (disabled) return;
    final current = job;
    setState(() => busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png'],
      );
      final source = picked?.files.single.path;
      if (source == null || !mounted) return;
      final target = await cropCover(
        context,
        source,
        widget.controller.workspace,
      );
      if (target == null ||
          !mounted ||
          current != job ||
          widget.controller.activeRun) {
        return;
      }
      job.coverPath = target;
      job.coverRemoved = false;
      widget.controller.markEdited(job);
    } catch (e) {
      if (mounted) showErrorFeedback(context, '无法添加封面，请换一张图片', e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importLyrics() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['lrc', 'txt'],
      );
      final path = result?.files.single.path;
      if (path == null) return;
      if (await File(path).length() > 2 * 1024 * 1024) {
        throw const FormatException('歌词文件不能超过 2 MB');
      }
      final bytes = await File(path).readAsBytes();
      String value;
      if (bytes.length >= 2 &&
          ((bytes[0] == 255 && bytes[1] == 254) ||
              (bytes[0] == 254 && bytes[1] == 255))) {
        final little = bytes[0] == 255;
        value = String.fromCharCodes([
          for (var i = 2; i + 1 < bytes.length; i += 2)
            little
                ? bytes[i] | bytes[i + 1] << 8
                : bytes[i] << 8 | bytes[i + 1],
        ]);
      } else {
        value = utf8.decode(bytes).replaceFirst('\uFEFF', '');
      }
      fields['lyrics']!.text = value;
      commit('lyrics');
      message('歌词已导入');
    } catch (e) {
      if (mounted) showErrorFeedback(context, '无法读取歌词，请另存为 UTF-8 后重试', e);
    }
  }

  Future<void> generateCover() async {
    final result = await showCoverStudio(context, [
      job,
    ], widget.controller.workspace);
    if (!mounted || result == null || widget.controller.activeRun) return;
    job.coverPath = result[job.id];
    job.coverRemoved = false;
    widget.controller.markEdited(job);
  }

  bool get disabled => busy || job.reading || widget.controller.activeRun;

  Future<void> search(bool lyrics) async {
    final result = await showDialog<MetadataChoice>(
      context: context,
      builder: (context) => MetadataDialog(job: job, lyrics: lyrics),
    );
    if (result == null || !mounted) return;
    if (widget.controller.activeRun) {
      message('转换中，暂时不能修改');
      return;
    }
    final previous = _TagSnapshot(job);
    setState(() => busy = true);
    try {
      String? artwork;
      if (result.cover != null) {
        final bytes = result.cover!;
        final ext = bytes[0] == 137 ? 'png' : 'jpg';
        artwork = p.join(
          widget.controller.workspace.path,
          'artwork',
          '${job.id}_online_${DateTime.now().microsecondsSinceEpoch}.$ext',
        );
        await File(artwork).parent.create(recursive: true);
        await File(artwork).writeAsBytes(bytes, flush: true);
      }
      if (!mounted) return;
      job.tags = mergeTagFields(job.tags, result.candidate.tags, result.fields);
      if (artwork != null) {
        job.coverPath = artwork;
        job.coverRemoved = false;
      }
      refreshFields();
      highlighted = {...result.fields};
      highlightTimer?.cancel();
      highlightTimer = Timer(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => highlighted.clear());
      });
      pendingCoverUrl = result.pendingCoverUrl;
      offerUndo(
        result.pendingCoverUrl == null
            ? '已应用 ${result.count} 项'
            : '已应用 ${result.fields.length} 项，封面下载失败',
        previous,
      );
    } catch (_) {
      message('保存失败，请检查存储空间');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> retryCover() async {
    final url = pendingCoverUrl;
    if (url == null || disabled) return;
    final previous = _TagSnapshot(job);
    setState(() => busy = true);
    try {
      final bytes = await MetadataSearch().fetchArtwork(url);
      final ext = bytes[0] == 137 ? 'png' : 'jpg';
      final destination = p.join(
        widget.controller.workspace.path,
        'artwork',
        '${job.id}_${DateTime.now().microsecondsSinceEpoch}.$ext',
      );
      await File(destination).parent.create(recursive: true);
      await File(destination).writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      job.coverPath = destination;
      job.coverRemoved = false;
      pendingCoverUrl = null;
      widget.controller.markEdited(job);
      showSaved();
      offerUndo('封面已更新', previous);
    } catch (_) {
      message('封面下载失败');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importLyricsWithUndo() async {
    final previous = _TagSnapshot(job);
    await importLyrics();
    if (mounted && previous.tags.lyrics != job.tags.lyrics) {
      offerUndo('歌词已导入', previous);
    }
  }

  void offerUndo(String text, _TagSnapshot previous) {
    final applied = jsonEncode({
      'tags': job.tags.toJson(),
      'cover': job.coverPath,
      'removed': job.coverRemoved,
      'status': job.status.name,
    });
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () {
            if (!mounted || widget.controller.activeRun) return;
            if (applied !=
                jsonEncode({
                  'tags': job.tags.toJson(),
                  'cover': job.coverPath,
                  'removed': job.coverRemoved,
                  'status': job.status.name,
                })) {
              return;
            }
            previous.restore(job);
            pendingCoverUrl = null;
            for (final e in job.tags.toJson().entries) {
              fields[e.key]!.text = e.value;
            }
            widget.controller.changed();
            showSaved();
          },
        ),
      ),
    );
  }

  Future<void> restoreOriginal() async {
    final previous = _TagSnapshot(job);
    setState(() => busy = true);
    try {
      final original = await widget.controller.engine.import(
        job.inputPath,
        job.id,
        displayName: job.originalName,
      );
      if (!mounted) return;
      job.tags = original.tags;
      job.coverPath = original.coverPath;
      job.coverRemoved = false;
      job.clearedTags.clear();
      refreshFields();
      offerUndo('已恢复原始信息', previous);
    } catch (_) {
      message('无法读取原文件，未恢复');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> coverMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('选择图片'),
              onTap: () => Navigator.pop(context, 'pick'),
            ),
            ListTile(
              leading: const Icon(Icons.album_outlined),
              title: const Text('制作封面'),
              onTap: () => Navigator.pop(context, 'generate'),
            ),
            ListTile(
              enabled: job.coverPath != null,
              leading: const Icon(Icons.hide_image_outlined),
              title: const Text('移除封面'),
              onTap: job.coverPath == null
                  ? null
                  : () => Navigator.pop(context, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted || disabled) return;
    final previous = _TagSnapshot(job);
    switch (action) {
      case 'pick':
        await chooseCover();
      case 'generate':
        await generateCover();
      case 'remove':
        setState(() {
          job.coverPath = null;
          job.coverRemoved = true;
        });
        widget.controller.markEdited(job);
        showSaved();
    }
    if (mounted &&
        (job.coverPath != previous.coverPath ||
            job.coverRemoved != previous.coverRemoved)) {
      pendingCoverUrl = null;
      offerUndo('封面已更新', previous);
    }
  }

  Widget section(String label, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
        ?trailing,
      ],
    ),
  );

  Widget field(String key, String label, {bool multiline = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TagField(
      controller: fields[key]!,
      label: label,
      enabled: !disabled,
      multiline: multiline,
      highlighted: highlighted.contains(key),
      onChanged: (_) => commit(key),
    ),
  );

  Widget stateCard() {
    final scheme = Theme.of(context).colorScheme;
    final failure = job.status == JobStatus.failed;
    final working = widget.controller.activeRun;
    final warning = job.warnings.isNotEmpty;
    if (!failure &&
        !working &&
        job.status != JobStatus.complete &&
        !warning &&
        !job.reading) {
      return const SizedBox.shrink();
    }
    final reason = explainFailure(job.error, importing: job.importError);
    final text = failure
        ? reason.title
        : job.reading
        ? '正在读取…'
        : working
        ? (widget.controller.paused ? '已暂停，停止后才能修改' : '转换中，暂时不能修改')
        : warning
        ? job.warnings.join('\n')
        : (widget.controller.settings.tagsOnly && !job.isNcm
              ? '已导出，修改后需再次保存标签'
              : '已导出，修改后需再次转换');
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: failure
            ? scheme.errorContainer
            : warning
            ? scheme.tertiaryContainer
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                failure
                    ? Icons.error_outline_rounded
                    : warning
                    ? Icons.warning_amber_rounded
                    : Icons.info_outline_rounded,
                size: 18,
                color: failure
                    ? scheme.onErrorContainer
                    : warning
                    ? scheme.onTertiaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 13,
                    color: failure ? scheme.onErrorContainer : scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (failure) ...[
            const SizedBox(height: 8),
            Text(reason.suggestion, style: const TextStyle(fontSize: 12)),
            Wrap(
              spacing: 8,
              children: [
                if (!job.importError)
                  TextButton(
                    onPressed: widget.controller.activeRun
                        ? null
                        : () => widget.controller.retryJob(job),
                    child: const Text('重试'),
                  ),
                TextButton(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(
                        text: '${job.originalName}\n${job.error ?? ''}',
                      ),
                    );
                    message('已复制');
                  },
                  child: const Text('复制错误信息'),
                ),
                if (reason.changeFolder)
                  TextButton(
                    onPressed: widget.controller.activeRun
                        ? null
                        : widget.controller.chooseOutput,
                    child: const Text('更改保存位置'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    final scheme = Theme.of(context).colorScheme;
    final lyrics = fields['lyrics']!.text;
    final lines = lyrics.isEmpty ? 0 : lyrics.split('\n').length;
    final timed = RegExp(r'\[\d{1,3}:\d{2}').hasMatch(lyrics);
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  if (widget.modal)
                    IconButton(
                      tooltip: phone ? '返回' : '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(
                        phone ? Icons.arrow_back_rounded : Icons.close_rounded,
                      ),
                    ),
                  if (!widget.modal) const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '歌曲信息',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (saved)
                    Text(
                      '已保存',
                      style: TextStyle(fontSize: 12, color: scheme.primary),
                    ),
                  if (!phone) ...[
                    IconButton(
                      tooltip: '上一首',
                      onPressed: widget.onPrevious,
                      icon: const Icon(Icons.keyboard_arrow_up_rounded),
                    ),
                    IconButton(
                      tooltip: '下一首',
                      onPressed: widget.onNext,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    ),
                  ],
                  PopupMenuButton<String>(
                    tooltip: '更多',
                    enabled: !disabled,
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'filename',
                        child: Text('从文件名提取'),
                      ),
                      const PopupMenuItem(
                        value: 'restore',
                        child: Text('恢复原始信息'),
                      ),
                      if (widget.onRemove != null)
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('移出列表'),
                        ),
                    ],
                    onSelected: (action) {
                      switch (action) {
                        case 'filename':
                          final previous = _TagSnapshot(job);
                          job.tags.inferFromFilename(job.originalName);
                          refreshFields();
                          offerUndo('已从文件名提取', previous);
                        case 'restore':
                          restoreOriginal();
                        case 'remove':
                          widget.onRemove?.call();
                      }
                    },
                    icon: const Icon(Icons.more_horiz_rounded),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          if (busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: ListView(
              padding: EdgeInsets.all(phone ? 16 : 20),
              children: [
                stateCard(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: disabled ? null : coverMenu,
                      borderRadius: BorderRadius.circular(12),
                      child: AlbumArt(
                        path: job.coverPath,
                        title: job.tags.title,
                        size: 96,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            job.originalName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${job.isNcm ? 'NCM · ' : ''}${job.sourceFormat.toUpperCase()} · ${formatBytes(job.size)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (job.coverPath == null)
                            Text(
                              '没有封面',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: disabled ? null : coverMenu,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                            ),
                            child: Text(
                              job.coverPath == null ? '添加封面' : '更换封面',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (pendingCoverUrl != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text('封面下载失败', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton(
                          onPressed: disabled ? null : retryCover,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 44,
                  child: FilledButton.tonalIcon(
                    onPressed: disabled ? null : () => search(false),
                    icon: const Icon(Icons.manage_search_rounded, size: 20),
                    label: const Text('联网补全'),
                  ),
                ),
                section('基本信息'),
                field('title', '歌名'),
                field('artist', '歌手'),
                field('album', '专辑'),
                section('专辑与曲目'),
                field('album_artist', '专辑歌手'),
                Row(
                  children: [
                    Expanded(child: field('date', '年份')),
                    const SizedBox(width: 8),
                    Expanded(child: field('genre', '流派')),
                  ],
                ),
                Row(
                  children: [
                    Expanded(child: field('track', '曲号')),
                    const SizedBox(width: 8),
                    Expanded(child: field('disc', '碟号')),
                  ],
                ),
                section(
                  '歌词',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: disabled ? null : importLyricsWithUndo,
                        child: const Text('导入'),
                      ),
                      TextButton(
                        onPressed: disabled ? null : () => search(true),
                        child: const Text('联网搜索'),
                      ),
                    ],
                  ),
                ),
                field(
                  'lyrics',
                  lines == 0 ? '没有歌词' : '${timed ? '带时间轴' : '纯文本'} · $lines 行',
                  multiline: true,
                ),
                const SizedBox(height: 12),
                Text(
                  '自动保存；导出时写入新文件，原文件不变',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          if (phone) ...[
            const Divider(height: 1),
            SizedBox(
              height: 52,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: widget.onPrevious,
                    icon: const Icon(Icons.chevron_left_rounded),
                    label: const Text('上一首'),
                  ),
                  Text(
                    '${widget.position} / ${widget.totalCount}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TextButton(
                    onPressed: widget.onNext,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('下一首'),
                        Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TagSnapshot {
  final MusicTags tags;
  final String? coverPath;
  final bool coverRemoved;
  final Set<String> cleared;
  final JobStatus status;
  final String? error;
  _TagSnapshot(MusicJob job)
    : tags = job.tags.copy(),
      coverPath = job.coverPath,
      coverRemoved = job.coverRemoved,
      cleared = Set.of(job.clearedTags),
      status = job.status,
      error = job.error;
  void restore(MusicJob job) {
    job.tags = tags.copy();
    job.coverPath = coverPath;
    job.coverRemoved = coverRemoved;
    job.clearedTags = Set.of(cleared);
    job.status = status;
    job.error = error;
  }
}
