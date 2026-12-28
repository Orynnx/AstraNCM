import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models.dart';
import '../services/batch_matching.dart';
import '../services/edit_transaction.dart';
import '../services/library_controller.dart';
import '../services/metadata_search.dart';
import '../services/tag_updates.dart';

class BatchMatchDialog extends StatefulWidget {
  final List<MusicJob> jobs;
  final LibraryController controller;
  final MetadataSearch? service;
  const BatchMatchDialog({
    super.key,
    required this.jobs,
    required this.controller,
    this.service,
  });
  @override
  State<BatchMatchDialog> createState() => _BatchMatchDialogState();
}

class _BatchMatchDialogState extends State<BatchMatchDialog> {
  late final rows = widget.jobs.map(MatchRow.new).toList();
  late final matcher = BatchMatcher(service: widget.service);
  final fields = tagFieldLabels.keys.toSet();
  bool busy = false,
      searched = false,
      onlyMissing = true,
      cover = true,
      lyrics = true;
  bool applying = false;
  int current = 0;
  String? message;
  @override
  void dispose() {
    matcher.cancelled = true;
    super.dispose();
  }

  Future<void> search({bool retry = false}) async {
    matcher.cancelled = false;
    setState(() {
      busy = true;
      current = 0;
      message = null;
    });
    final work = rows
        .where((row) => !retry || row.error != null || !row.searched)
        .toList();
    for (final row in work) {
      if (!mounted || matcher.cancelled) break;
      await matcher.search(row, lyrics: lyrics);
      if (!mounted) return;
      setState(() => current++);
      // Be courteous to public search services, with one request in flight.
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (mounted) {
      setState(() {
        busy = false;
        searched = true;
      });
    }
  }

  Map<String, String> changes(MatchRow row) {
    final incoming = row.chosenTags?.tags.toJson() ?? <String, String>{};
    if (row.chosenLyrics != null) {
      incoming['lyrics'] = row.chosenLyrics!.tags.lyrics;
    }
    final old = row.job.tags.toJson();
    return {
      for (final entry in incoming.entries)
        if (fields.contains(entry.key) &&
            entry.value.trim().isNotEmpty &&
            old[entry.key] != entry.value &&
            (!onlyMissing || (old[entry.key] ?? '').isEmpty) &&
            !row.job.clearedTags.contains(entry.key))
          entry.key: entry.value,
    };
  }

  bool wantsCover(MatchRow row) =>
      cover &&
      row.chosenTags?.artworkUrl != null &&
      !row.job.coverRemoved &&
      (!onlyMissing || row.job.coverPath == null);
  int get applicable => rows
      .where((r) => r.include && (changes(r).isNotEmpty || wantsCover(r)))
      .length;

  Future<void> choose(MatchRow row, bool forLyrics) async {
    final candidates = forLyrics ? row.lyrics : row.tags;
    final chosen = await showModalBottomSheet<MetadataCandidate>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .75,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  '为「${row.job.tags.title}」选择${forLyrics ? '歌词' : '标签'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final c in candidates)
                      ListTile(
                        title: Text(c.tags.title),
                        subtitle: Text(
                          '${c.tags.artist} · ${c.tags.album}\n${c.source}${c.duration > 0 ? ' · ${c.duration.round() ~/ 60}:${(c.duration.round() % 60).toString().padLeft(2, '0')}' : ''}${forLyrics ? '\n${c.tags.lyrics.isEmpty ? '无歌词' : c.tags.lyrics.substring(0, c.tags.lyrics.length.clamp(0, 100))}' : ''}',
                        ),
                        isThreeLine: true,
                        onTap: () => Navigator.pop(context, c),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        if (forLyrics) {
          row.chosenLyrics = chosen;
        } else {
          row.chosenTags = chosen;
        }
        row.include = true;
      });
    }
  }

  Future<void> apply() async {
    final c = widget.controller;
    if (c.activeRun || c.importing) return;
    matcher.cancelled = false;
    setState(() {
      busy = true;
      applying = true;
      message = null;
    });
    final targets = rows
        .where((r) => r.include && c.jobs.contains(r.job))
        .toList();
    final tx = EditTransaction(targets.map((r) => r.job));
    final downloaded = <MatchRow, String>{};
    var failedCovers = 0;
    for (final row in targets.where(wantsCover)) {
      if (!mounted) return;
      if (matcher.cancelled) {
        setState(() {
          busy = false;
          message = '已取消，未作修改';
        });
        return;
      }
      try {
        final bytes = await matcher.service.fetchArtwork(
          row.chosenTags!.artworkUrl!,
        );
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        frame.image.dispose();
        codec.dispose();
        final file = File(
          p.join(
            c.workspace.path,
            'artwork',
            'match_${DateTime.now().microsecondsSinceEpoch}.jpg',
          ),
        );
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
        downloaded[row] = file.path;
      } catch (_) {
        failedCovers++;
      }
    }
    if (!mounted) return;
    if (matcher.cancelled || c.activeRun || c.importing) {
      setState(() {
        busy = false;
        message = '已取消，未作修改';
      });
      return;
    }
    var applied = 0;
    for (final row in targets) {
      final values = changes(row);
      if (values.isEmpty && !downloaded.containsKey(row)) continue;
      row.job.tags = MusicTags.fromJson(row.job.tags.toJson()..addAll(values));
      if (downloaded.containsKey(row)) row.job.coverPath = downloaded[row];
      c.markEdited(row.job);
      applied++;
    }
    tx.seal();
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '已应用到 $applied 首${failedCovers > 0 ? '；$failedCovers 张封面下载失败，可重新匹配补齐' : ''}',
        ),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () {
            final count = tx.undo(c);
            messenger.showSnackBar(
              SnackBar(content: Text('已撤销 $count 首，之后改过的未还原')),
            );
          },
        ),
      ),
    );
    Navigator.pop(context);
  }

  Future<void> chooseFields() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => StatefulBuilder(
      builder: (context, update) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              const ListTile(title: Text('选择字段')),
              for (final e in tagFieldLabels.entries)
                CheckboxListTile(
                  title: Text(e.value),
                  value: fields.contains(e.key),
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        fields.add(e.key);
                      } else {
                        fields.remove(e.key);
                      }
                    });
                    update(() {});
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> manual(MatchRow row) async {
    final input = TextEditingController(
      text: '${row.job.tags.title} ${row.job.tags.artist}'.trim(),
    );
    final query = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('手动搜索'),
        content: TextField(
          controller: input,
          autofocus: true,
          decoration: const InputDecoration(labelText: '歌名或歌手'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input.text),
            child: const Text('搜索'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    input.dispose();
    if (!mounted || query == null || query.trim().isEmpty) return;
    matcher.cancelled = false;
    setState(() => busy = true);
    await matcher.search(row, lyrics: lyrics, queryOverride: query);
    if (mounted) {
      setState(() {
        busy = false;
        searched = true;
      });
    }
  }

  int rank(MatchRow row) =>
      row.ambiguous ||
          (row.chosenTags == null &&
              row.lyrics.isNotEmpty &&
              row.chosenLyrics == null)
      ? 0
      : row.chosenTags == null && row.chosenLyrics == null
      ? 1
      : 2;

  Widget resultRow(MatchRow row) {
    final candidate = row.chosenTags ?? row.tags.firstOrNull;
    final values = changes(row);
    final supplements = [
      if (wantsCover(row)) '封面',
      for (final key in values.keys) tagFieldLabels[key]!,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: row.include,
            onChanged: busy || !row.searched
                ? null
                : (v) => setState(() => row.include = v ?? false),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox.square(
              dimension: 48,
              child: candidate?.artworkUrl == null
                  ? const ColoredBox(
                      color: Color(0xffe4e9e5),
                      child: Icon(Icons.album_outlined),
                    )
                  : Image.network(
                      candidate!.artworkUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.album_outlined),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.job.tags.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  candidate == null
                      ? row.job.tags.artist
                      : [
                          candidate.tags.artist,
                          candidate.tags.album,
                          candidate.tags.year,
                        ].where((v) => v.isNotEmpty).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  !row.searched
                      ? '待搜索'
                      : rank(row) == 0
                      ? '${row.ambiguous ? row.tags.length : row.lyrics.length} 个相近结果，请选择'
                      : supplements.isEmpty
                      ? '无需补全'
                      : '将补：${supplements.join('、')}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (row.error != null)
                  Text(
                    '部分搜索失败，可重试',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (row.searched && rank(row) == 2)
                  Align(
                    alignment: Alignment.centerRight,
                    child: PopupMenuButton<String>(
                      tooltip: '更改',
                      onSelected: (v) => choose(row, v == 'lyrics'),
                      itemBuilder: (_) => [
                        if (row.tags.isNotEmpty)
                          const PopupMenuItem(
                            value: 'tags',
                            child: Text('更改标签结果'),
                          ),
                        if (row.lyrics.isNotEmpty)
                          const PopupMenuItem(
                            value: 'lyrics',
                            child: Text('更改歌词结果'),
                          ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('更改'),
                      ),
                    ),
                  ),
                if (row.searched && rank(row) != 2)
                  Wrap(
                    spacing: 4,
                    children: [
                      if (row.ambiguous && candidate != null)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  row.chosenTags = candidate;
                                  row.include = true;
                                }),
                          child: const Text('用这个'),
                        ),
                      if (row.ambiguous)
                        TextButton(
                          onPressed: busy ? null : () => choose(row, false),
                          child: const Text('看其他'),
                        ),
                      if (lyrics &&
                          row.chosenLyrics == null &&
                          row.lyrics.isNotEmpty)
                        TextButton(
                          onPressed: busy ? null : () => choose(row, true),
                          child: const Text('选择歌词'),
                        ),
                      if (candidate == null)
                        TextButton(
                          onPressed: busy ? null : () => manual(row),
                          child: const Text('手动搜索'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget footerButton() => busy
      ? OutlinedButton(
          onPressed: () => setState(() => matcher.cancelled = true),
          child: Text(applying ? '取消' : '停止'),
        )
      : !searched
      ? FilledButton(onPressed: search, child: Text('搜索 ${rows.length} 首'))
      : FilledButton(
          onPressed: applicable == 0 ? null : apply,
          child: Text('应用到 $applicable 首'),
        );

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 720;
    final sorted = [...rows]..sort((a, b) => rank(a).compareTo(rank(b)));
    final ready = rows.where((r) => rank(r) == 2).length;
    final confirm = rows.where((r) => rank(r) == 0).length;
    final failed = rows.where((r) => r.error != null).length;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          actions: [
            if (!phone)
              IconButton(
                tooltip: '关闭',
                onPressed: busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
          ],
          title: const Text('批量补全'),
          leading: phone
              ? BackButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                )
              : null,
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    searched
                        ? '${rows.length} 首：${[if (ready > 0) '$ready 首可直接应用', if (confirm > 0) '$confirm 首需确认', if (rows.length - ready - confirm > 0) '${rows.length - ready - confirm} 首没找到'].join('，')}'
                        : '仅发送歌名和歌手，不上传音频 · Apple Music、LRCLIB',
                  ),
                  if (searched && failed > 0)
                    TextButton(
                      onPressed: busy ? null : () => search(retry: true),
                      child: Text('重试失败的 $failed 首'),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('只补空白'),
                    value: onlyMissing,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => onlyMissing = v),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilterChip(
                        label: const Text('标签'),
                        selected: fields.any((f) => f != 'lyrics'),
                        onSelected: busy ? null : (_) => chooseFields(),
                      ),
                      FilterChip(
                        label: const Text('封面'),
                        selected: cover,
                        onSelected: busy
                            ? null
                            : (v) => setState(() => cover = v),
                      ),
                      FilterChip(
                        label: const Text('歌词'),
                        selected: lyrics,
                        onSelected: busy
                            ? null
                            : (v) => setState(() {
                                lyrics = v;
                                if (v) {
                                  fields.add('lyrics');
                                } else {
                                  fields.remove('lyrics');
                                }
                              }),
                      ),
                    ],
                  ),
                  if (busy) ...[
                    LinearProgressIndicator(
                      value: current == 0 || applying
                          ? null
                          : current / rows.length,
                    ),
                    Text(applying ? '正在应用…' : '正在搜索 $current / ${rows.length}'),
                  ],
                  if (message != null) Text(message!),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                itemCount: sorted.length,
                itemBuilder: (_, i) => resultRow(sorted[i]),
                separatorBuilder: (_, _) => const Divider(height: 1),
              ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (!phone && !busy)
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                    if (phone)
                      Expanded(child: footerButton())
                    else
                      footerButton(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
