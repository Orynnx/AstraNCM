import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/library_controller.dart';
import 'theme.dart';
import 'error_feedback.dart';
import 'cover_studio.dart';
import 'tag_field.dart';
import 'cover_crop.dart';
import '../services/filename_tags.dart';

const _batchFields = <String, String>{
  'title': '歌名',
  'artist': '歌手',
  'album': '专辑',
  'album_artist': '专辑歌手',
  'date': '年份',
  'genre': '流派',
  'disc': '碟号',
  'track': '曲号',
  'lyrics': '歌词',
};

class BatchEditor extends StatefulWidget {
  final List<MusicJob> jobs;
  final LibraryController controller;
  final VoidCallback? onApplied;
  final VoidCallback? onCancel;
  final bool modal;

  const BatchEditor({
    super.key,
    required this.jobs,
    required this.controller,
    this.onApplied,
    this.onCancel,
    this.modal = false,
  });

  @override
  State<BatchEditor> createState() => _BatchEditorState();
}

class _BatchEditorState extends State<BatchEditor> {
  final fields = <String, TextEditingController>{};
  final originalValues = <String, String>{};
  final mixedFields = <String>{};
  final editedFields = <String>{};
  final clearedFields = <String>{};
  final generated = <String, Map<String, String>>{};
  late String selection;
  bool busy = false;
  bool coverChanged = false;
  bool removeCover = false;
  String? coverPath;
  Map<String, String>? craftedCovers;

  @override
  void initState() {
    super.initState();
    _resetDraft();
  }

  @override
  void didUpdateWidget(covariant BatchEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (selection != widget.jobs.map((job) => job.id).join('\u0000')) {
      _resetDraft();
    }
  }

  void _resetDraft() {
    selection = widget.jobs.map((job) => job.id).join('\u0000');
    for (final field in fields.values) {
      field.dispose();
    }
    fields.clear();
    originalValues.clear();
    mixedFields.clear();
    editedFields.clear();
    clearedFields.clear();
    generated.clear();
    for (final name in _batchFields.keys) {
      final values = widget.jobs.map((job) => job.tags.toJson()[name]!).toSet();
      if (values.length > 1) mixedFields.add(name);
      final value = values.length == 1 ? values.single : '';
      originalValues[name] = value;
      fields[name] = TextEditingController(text: value);
    }
    coverChanged = false;
    removeCover = false;
    coverPath = null;
    craftedCovers = null;
  }

  @override
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  bool get locked =>
      widget.controller.activeRun || widget.controller.importing || busy;
  bool get hasChanges =>
      coverChanged ||
      clearedFields.isNotEmpty ||
      generated.isNotEmpty ||
      editedFields.any((name) => fields[name]!.text.trim().isNotEmpty);

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> numbering() async {
    final input = TextEditingController(text: '1');
    final start = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('自动曲号'),
        content: TextField(
          controller: input,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '起始曲号'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(input.text);
              if (n != null && n > 0 && n + widget.jobs.length - 1 <= 999) {
                Navigator.pop(context, n);
              }
            },
            child: const Text('预览'),
          ),
        ],
      ),
    );
    // The route's closing animation may still read the controller.
    if (start != null && mounted) {
      setState(() {
        for (final e in numberTracks(widget.jobs, start).entries) {
          generated.putIfAbsent(e.key, () => {}).addAll(e.value);
        }
        clearedFields.remove('track');
      });
    }
  }

  Future<void> filenames() async {
    var pattern = 'artist|title';
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('从文件名提取'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('按「 - 」拆分，开头的数字作为曲号'),
              DropdownButton<String>(
                value: pattern,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                    value: 'artist|title',
                    child: Text('歌手 - 歌名'),
                  ),
                  DropdownMenuItem(
                    value: 'title|artist',
                    child: Text('歌名 - 歌手'),
                  ),
                  DropdownMenuItem(
                    value: 'artist|album|title',
                    child: Text('歌手 - 专辑 - 歌名'),
                  ),
                  DropdownMenuItem(value: 'title', child: Text('歌名')),
                ],
                onChanged: (v) => update(() => pattern = v!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, pattern),
              child: const Text('预览'),
            ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        var skipped = 0;
        for (final job in widget.jobs) {
          final tags = extractFilenameTags(job.originalName, chosen);
          if (tags.isEmpty) {
            skipped++;
            continue;
          }
          generated.putIfAbsent(job.id, () => {}).addAll(tags);
          clearedFields.removeAll(tags.keys);
        }
        if (skipped > 0) message('已跳过 $skipped 首（格式不符）');
      });
    }
  }

  Future<void> chooseCover() async {
    if (locked) return;
    final currentSelection = selection;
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
        count: widget.jobs.length,
      );
      if (target == null ||
          !mounted ||
          currentSelection != selection ||
          widget.controller.activeRun) {
        return;
      }
      setState(() {
        craftedCovers = null;
        coverPath = target;
        coverChanged = true;
        removeCover = false;
      });
    } catch (e) {
      if (mounted) showErrorFeedback(context, '无法添加封面，请换一张图片', e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> makeCover() async {
    final selected = selection;
    final result = await showCoverStudio(
      context,
      widget.jobs,
      widget.controller.workspace,
    );
    if (!mounted ||
        result == null ||
        selection != selected ||
        widget.controller.activeRun) {
      return;
    }
    setState(() {
      craftedCovers = result;
      coverPath = result.values.first;
      coverChanged = true;
      removeCover = false;
    });
  }

  void apply() {
    if (locked || !hasChanges) return;
    final controller = widget.controller;
    final jobs = widget.jobs
        .where(
          (job) =>
              controller.jobs.contains(job) && !job.reading && !job.importError,
        )
        .toList();
    if (jobs.isEmpty) return;
    final previous = {for (final job in jobs) job: _EditSnapshot(job)};
    final values = <String, String>{
      for (final name in editedFields)
        if (fields[name]!.text.trim().isNotEmpty)
          name: fields[name]!.text.trim(),
    };
    for (final job in jobs) {
      final tags = job.tags.toJson()
        ..addAll(generated[job.id] ?? {})
        ..addAll(values);
      for (final field in clearedFields) {
        tags[field] = '';
      }
      job.tags = MusicTags.fromJson(tags);
      job.clearedTags.removeAll({...values.keys, ...?generated[job.id]?.keys});
      job.clearedTags.addAll(clearedFields);
      if (coverChanged) {
        job.coverPath = removeCover
            ? null
            : craftedCovers?[job.id] ?? coverPath;
        job.coverRemoved = removeCover;
      }
      controller.markEdited(job);
    }
    final applied = {for (final job in jobs) job: _EditSnapshot(job)};
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('已应用到 ${jobs.length} 首'),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () {
            if (controller.activeRun || controller.importing) {
              messenger.showSnackBar(
                const SnackBar(content: Text('转换中，暂时不能撤销')),
              );
              return;
            }
            var restored = 0;
            for (final job in jobs) {
              // Do not overwrite an intervening edit or a newly exported result.
              if (controller.jobs.contains(job) && applied[job]!.matches(job)) {
                previous[job]!.restore(job);
                restored++;
              }
            }
            controller.changed();
            if (mounted) setState(_resetDraft);
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  restored == jobs.length
                      ? '已撤销'
                      : restored > 0
                      ? '已撤销 $restored 首，之后改过的未还原'
                      : '歌曲已有新改动，无法撤销',
                ),
              ),
            );
          },
        ),
      ),
    );
    if (mounted) setState(_resetDraft);
    widget.onApplied?.call();
    if (widget.modal && mounted) Navigator.of(context).pop();
  }

  void cancel() {
    if (widget.onCancel != null) {
      widget.onCancel!();
    } else if (widget.modal) {
      Navigator.of(context).pop();
    } else {
      setState(_resetDraft);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final count = widget.jobs.length;
      if (count == 0) {
        return Center(
          child: Text(
            '选择要批量编辑的歌曲',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '批量编辑 $count 首',
                  style: TextStyle(
                    fontSize: widget.modal ? 20 : 16,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: locked ? null : numbering,
                      icon: const Icon(Icons.format_list_numbered),
                      label: const Text('自动曲号'),
                    ),
                    TextButton.icon(
                      onPressed: locked ? null : filenames,
                      icon: const Icon(Icons.text_snippet_outlined),
                      label: const Text('从文件名提取'),
                    ),
                  ],
                ),
                if (generated.isNotEmpty)
                  ExpansionTile(
                    title: Text('预览 ${generated.length} 首的改动'),
                    children: [
                      for (final job in widget.jobs.where(
                        (j) => generated.containsKey(j.id),
                      ))
                        ListTile(
                          dense: true,
                          title: Text(job.originalName),
                          subtitle: Text(
                            generated[job.id]!.entries
                                .map((e) => '${_batchFields[e.key]}：${e.value}')
                                .join(' · '),
                          ),
                        ),
                      TextButton(
                        onPressed: locked
                            ? null
                            : () => setState(generated.clear),
                        child: const Text('撤销'),
                      ),
                    ],
                  ),
                _cover(scheme),
                const SizedBox(height: 24),
                for (final entry in _batchFields.entries) ...[
                  Row(
                    key: ValueKey('batch-row-${entry.key}'),
                    children: [
                      Expanded(
                        child: TagField(
                          key: ValueKey('batch-input-${entry.key}'),
                          inputKey: ValueKey('batch-field-${entry.key}'),
                          controller: fields[entry.key]!,
                          enabled:
                              !locked && !clearedFields.contains(entry.key),
                          label: entry.value,
                          multiline: entry.key == 'lyrics',
                          hint: '保持不变',
                          keyboardType: entry.key == 'date'
                              ? TextInputType.number
                              : TextInputType.text,
                          onChanged: (value) => setState(() {
                            if (value != originalValues[entry.key]) {
                              editedFields.add(entry.key);
                            } else {
                              editedFields.remove(entry.key);
                            }
                          }),
                        ),
                      ),
                      IconButton(
                        tooltip: clearedFields.contains(entry.key)
                            ? '取消清空'
                            : '清空${entry.value}',
                        onPressed: locked
                            ? null
                            : () => setState(() {
                                if (!clearedFields.add(entry.key)) {
                                  clearedFields.remove(entry.key);
                                }
                              }),
                        icon: Icon(
                          clearedFields.contains(entry.key)
                              ? Icons.undo
                              : Icons.backspace_outlined,
                          size: 18,
                        ),
                      ),
                      if (editedFields.contains(entry.key))
                        IconButton(
                          tooltip: '保持不变',
                          onPressed: locked
                              ? null
                              : () => setState(() {
                                  fields[entry.key]!.text =
                                      originalValues[entry.key]!;
                                  editedFields.remove(entry.key);
                                }),
                          icon: const Icon(Icons.undo_rounded, size: 20),
                        ),
                    ],
                  ),
                  if (clearedFields.contains(entry.key))
                    const Text('应用后清空', style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: busy ? null : cancel,
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('batch-apply'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 40),
                      ),
                      onPressed: locked || !hasChanges || count == 0
                          ? null
                          : apply,
                      child: Text('应用到 $count 首'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _cover(ColorScheme scheme) {
    final paths = widget.jobs
        .map((job) => job.coverRemoved ? null : job.coverPath)
        .toSet();
    final common = paths.length == 1 ? paths.single : null;
    final preview = coverChanged ? (removeCover ? null : coverPath) : common;
    final caption = coverChanged
        ? removeCover
              ? '应用后移除封面'
              : '应用后使用此封面'
        : paths.length > 1
        ? '封面各不相同'
        : common == null
        ? '都没有封面'
        : '封面相同';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '封面',
          style: TextStyle(
            fontSize: 13,
            height: 18 / 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AlbumArt(path: preview, title: '封面', size: 72),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: 12,
                      height: 16 / 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!coverChanged && !paths.any((path) => path != null))
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        OutlinedButton(
                          onPressed: locked ? null : chooseCover,
                          child: const Text('选择图片'),
                        ),
                        TextButton(
                          onPressed: locked ? null : makeCover,
                          child: const Text('制作封面'),
                        ),
                      ],
                    ),
                  if (coverChanged || paths.any((path) => path != null))
                    PopupMenuButton<String>(
                      enabled: !locked,
                      tooltip: '更换封面',
                      onSelected: (value) {
                        if (value == 'choose') chooseCover();
                        if (value == 'create') makeCover();
                        if (value == 'remove') {
                          setState(() {
                            coverChanged = true;
                            removeCover = true;
                            coverPath = null;
                            craftedCovers = null;
                          });
                        }
                        if (value == 'reset') {
                          setState(() {
                            coverChanged = false;
                            removeCover = false;
                            coverPath = null;
                            craftedCovers = null;
                          });
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'choose',
                          child: Text('选择图片'),
                        ),
                        const PopupMenuItem(
                          value: 'create',
                          child: Text('制作封面'),
                        ),
                        if (paths.any((path) => path != null) || coverChanged)
                          const PopupMenuItem(
                            value: 'remove',
                            child: Text('移除封面'),
                          ),
                        if (coverChanged)
                          const PopupMenuItem(
                            value: 'reset',
                            child: Text('保持不变'),
                          ),
                      ],
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: scheme.outline),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (busy)
                              const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            if (busy) const SizedBox(width: 8),
                            Text(
                              '更换封面',
                              style: TextStyle(
                                fontSize: 13,
                                color: locked
                                    ? scheme.onSurfaceVariant
                                    : scheme.onSurface,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.expand_more_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _EditSnapshot {
  final MusicTags tags;
  final String? coverPath;
  final bool coverRemoved;
  final Set<String> clearedTags;
  final JobStatus status;
  final double progress;
  final String stage;
  final String? error;
  final String? output;

  _EditSnapshot(MusicJob job)
    : tags = job.tags.copy(),
      coverPath = job.coverPath,
      coverRemoved = job.coverRemoved,
      clearedTags = Set.of(job.clearedTags),
      status = job.status,
      progress = job.progress,
      stage = job.stage,
      error = job.error,
      output = job.output;

  bool matches(MusicJob job) =>
      mapEquals(tags.toJson(), job.tags.toJson()) &&
      coverPath == job.coverPath &&
      coverRemoved == job.coverRemoved &&
      clearedTags.length == job.clearedTags.length &&
      clearedTags.containsAll(job.clearedTags) &&
      status == job.status &&
      output == job.output;

  void restore(MusicJob job) {
    job
      ..tags = tags.copy()
      ..coverPath = coverPath
      ..coverRemoved = coverRemoved
      ..clearedTags = Set.of(clearedTags)
      ..status = status
      ..progress = progress
      ..stage = stage
      ..error = error
      ..output = output;
  }
}
