import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models.dart';
import '../services/metadata_search.dart';
import '../services/tag_updates.dart';
import 'theme.dart';

class MetadataChoice {
  final MetadataCandidate candidate;
  final Set<String> fields;
  final Uint8List? cover;
  final String? pendingCoverUrl;
  const MetadataChoice(
    this.candidate,
    this.fields,
    this.cover, {
    this.pendingCoverUrl,
  });
  int get count => fields.length + (cover == null ? 0 : 1);
}

class MetadataDialog extends StatefulWidget {
  final MusicJob job;
  final bool lyrics;
  final MetadataSearch? service;
  const MetadataDialog({
    super.key,
    required this.job,
    this.lyrics = false,
    this.service,
  });
  @override
  State<MetadataDialog> createState() => _MetadataDialogState();
}

class _MetadataDialogState extends State<MetadataDialog> {
  late final title = TextEditingController(text: widget.job.tags.title);
  late final artist = TextEditingController(text: widget.job.tags.artist);
  final cache = <String, Uint8List>{};
  List<MetadataCandidate> results = [];
  MetadataCandidate? selected;
  Set<String> chosen = {};
  bool loading = false;
  bool searched = false;
  bool reviewPage = false;
  bool selectAll = false;
  bool manualSelection = false;
  bool coverLoading = false;
  String? error;
  String? coverError;
  Uint8List? cover;
  int oldCoverEdge = 0;
  int newCoverEdge = 0;
  int request = 0;
  MetadataSearch get service => widget.service ?? MetadataSearch();
  bool get phone =>
      MediaQuery.sizeOf(context).width < 720 ||
      MediaQuery.sizeOf(context).height < 560;
  Map<String, String> get changes {
    final current = widget.job.tags.toJson();
    return {
      for (final e
          in selected?.tags.toJson().entries ?? <MapEntry<String, String>>[])
        if (e.key != 'lyrics' &&
            e.value.trim().isNotEmpty &&
            e.value != current[e.key])
          e.key: e.value,
    };
  }

  int get count =>
      chosen.where((key) => key != 'cover').length +
      (chosen.contains('cover') && cover != null ? 1 : 0);

  @override
  void initState() {
    super.initState();
    inspectCurrentCover();
  }

  Future<void> inspectCurrentCover() async {
    final path = widget.job.coverPath;
    if (path == null) return;
    try {
      final data = await File(path).readAsBytes();
      final descriptor = await ui.ImmutableBuffer.fromUint8List(data);
      final info = await ui.ImageDescriptor.encoded(descriptor);
      final edge = math.min(info.width, info.height);
      info.dispose();
      descriptor.dispose();
      if (mounted) {
        setState(() {
          oldCoverEdge = edge;
          if (!manualSelection) applyDefaults();
        });
      }
    } catch (_) {
      /* Unknown cover dimensions never justify replacing it. */
    }
  }

  @override
  void dispose() {
    title.dispose();
    artist.dispose();
    super.dispose();
  }

  Future<void> search() async {
    final query = '${title.text.trim()} ${artist.text.trim()}'.trim();
    if (query.isEmpty) {
      setState(() => error = '请输入歌名或歌手');
      return;
    }
    final ticket = ++request;
    FocusScope.of(context).unfocus();
    setState(() {
      loading = true;
      searched = true;
      error = null;
      results = [];
      selected = null;
      chosen = {};
      cover = null;
      reviewPage = false;
    });
    try {
      final found = await service.search(query, lyrics: widget.lyrics);
      if (!mounted || ticket != request) return;
      setState(() {
        results = found;
        loading = false;
      });
      if (found.isNotEmpty) choose(found.first, openReview: false);
    } catch (_) {
      if (mounted && ticket == request) {
        setState(() {
          loading = false;
          error = '网络连接失败';
        });
      }
    }
  }

  void applyDefaults() {
    final current = widget.job.tags.toJson();
    chosen = {
      for (final key in changes.keys)
        if (selectAll || (current[key] ?? '').isEmpty) key,
      if (cover != null &&
          (selectAll ||
              widget.job.coverPath == null ||
              (oldCoverEdge > 0 && newCoverEdge > oldCoverEdge)))
        'cover',
    };
  }

  void choose(MetadataCandidate candidate, {bool openReview = true}) {
    setState(() {
      selected = candidate;
      selectAll = false;
      manualSelection = false;
      cover = null;
      coverError = null;
      newCoverEdge = 0;
      coverLoading = !widget.lyrics && candidate.artworkUrl != null;
      reviewPage = phone && openReview;
      applyDefaults();
    });
    if (coverLoading) loadCover(candidate);
  }

  Future<void> loadCover(MetadataCandidate candidate) async {
    final url = candidate.artworkUrl!;
    try {
      final bytes = cache[url] ?? await service.fetchArtwork(url);
      cache[url] = bytes;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final edge = math.min(descriptor.width, descriptor.height);
      descriptor.dispose();
      buffer.dispose();
      if (!mounted || selected != candidate) return;
      setState(() {
        cover = bytes;
        newCoverEdge = edge;
        coverLoading = false;
        if (!manualSelection) applyDefaults();
      });
    } catch (_) {
      if (mounted && selected == candidate) {
        setState(() {
          coverLoading = false;
          coverError = '封面加载失败，不影响其他项';
        });
      }
    }
  }

  void apply() {
    if (selected == null) return;
    Navigator.pop(
      context,
      MetadataChoice(
        selected!,
        widget.lyrics
            ? {'lyrics'}
            : chosen.where((key) => key != 'cover').toSet(),
        !widget.lyrics && chosen.contains('cover') ? cover : null,
        pendingCoverUrl: coverError != null ? selected!.artworkUrl : null,
      ),
    );
  }

  String duration(double seconds) =>
      '${seconds ~/ 60}:${(seconds.toInt() % 60).toString().padLeft(2, '0')}';
  bool timed(String lyrics) => RegExp(r'\[\d{1,3}:\d{2}').hasMatch(lyrics);

  Widget searchFields() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: title,
                onSubmitted: (_) => search(),
                decoration: const InputDecoration(
                  labelText: '歌名',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: artist,
                onSubmitted: (_) => search(),
                decoration: const InputDecoration(
                  labelText: '歌手',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              child: FilledButton.tonal(
                onPressed: loading ? null : search,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: loading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('搜索'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '仅发送歌名和歌手，不上传音频 · 来源：${widget.lyrics ? 'LRCLIB' : 'Apple Music'}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );

  Widget resultList() {
    final scheme = Theme.of(context).colorScheme;
    if (loading) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              height: 78,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(child: Text('正在搜索…')),
            ),
        ],
      );
    }
    if (error != null || results.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                error == null
                    ? Icons.manage_search_rounded
                    : Icons.wifi_off_rounded,
                size: 32,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                error ?? (searched ? '没有结果，可去掉括号里的版本说明再试' : ''),
                textAlign: TextAlign.center,
              ),
              if (error != null)
                TextButton(onPressed: search, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final r = results[index];
        return Material(
          color: selected == r ? scheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => choose(r),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!widget.lyrics) ...[
                    if (r.artworkUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          r.artworkUrl!,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              AlbumArt(title: r.tags.title, size: 44),
                        ),
                      )
                    else
                      AlbumArt(title: r.tags.title, size: 44),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.tags.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${r.tags.artist} · ${r.tags.album}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '${widget.lyrics ? (timed(r.tags.lyrics) ? '带时间轴' : '纯文本') : r.tags.year} · ${duration(r.duration)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (phone) const Icon(Icons.chevron_right, size: 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget preview() {
    final scheme = Theme.of(context).colorScheme;
    if (selected == null) {
      return const Center(child: Text('选择一个结果', textAlign: TextAlign.center));
    }
    if (widget.lyrics) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            selected!.tags.title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${selected!.tags.artist} · ${timed(selected!.tags.lyrics) ? '带时间轴' : '纯文本'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          SelectableText(
            selected!.tags.lyrics.isEmpty ? '无歌词' : selected!.tags.lyrics,
            style: const TextStyle(fontSize: 14, height: 1.8),
          ),
        ],
      );
    }
    final current = widget.job.tags.toJson();
    final same = selected!.tags
        .toJson()
        .entries
        .where(
          (e) =>
              e.key != 'lyrics' &&
              e.value.isNotEmpty &&
              e.value == current[e.key],
        )
        .length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('勾选要应用的项', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('只补空白')),
            ButtonSegment(value: true, label: Text('全选')),
          ],
          selected: {selectAll},
          onSelectionChanged: (v) => setState(() {
            selectAll = v.first;
            manualSelection = false;
            applyDefaults();
          }),
        ),
        const SizedBox(height: 12),
        for (final e in changes.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: chosen.contains(e.key)
                  ? scheme.primaryContainer.withValues(alpha: .5)
                  : scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              child: CheckboxListTile(
                value: chosen.contains(e.key),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.only(left: 4, right: 12),
                dense: true,
                onChanged: (v) => setState(() {
                  manualSelection = true;
                  v! ? chosen.add(e.key) : chosen.remove(e.key);
                }),
                title: Text(
                  tagFieldLabels[e.key]!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.value,
                      style: TextStyle(fontSize: 15, color: scheme.onSurface),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '现在：${current[e.key]!.isEmpty ? '未填写' : current[e.key]}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (selected!.artworkUrl != null) ...[
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: chosen.contains('cover') && cover != null,
            onChanged: cover == null
                ? null
                : (v) => setState(() {
                    manualSelection = true;
                    v! ? chosen.add('cover') : chosen.remove('cover');
                  }),
            title: const Text('封面'),
            subtitle: Text(
              coverLoading
                  ? '加载封面…'
                  : coverError ??
                        '${widget.job.coverPath == null ? '添加封面' : '替换封面'} · $newCoverEdge × $newCoverEdge',
            ),
            secondary: cover != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      cover!,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                    ),
                  )
                : null,
          ),
        ],
        if (same > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '$same 项相同，已略过',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (changes.isEmpty && selected!.artworkUrl == null)
          const Text('与现有信息相同'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final mobile = phone;
    final showFooter = !mobile || reviewPage;
    final usable =
        selected != null &&
        !loading &&
        (widget.lyrics ? selected!.tags.lyrics.isNotEmpty : count > 0);
    final body = Column(
      children: [
        SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                if (mobile && reviewPage)
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => setState(() => reviewPage = false),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      widget.lyrics ? '搜索歌词' : '联网补全',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        ),
        if (!mobile || !reviewPage) searchFields(),
        const Divider(height: 1),
        Expanded(
          child: mobile
              ? (reviewPage ? preview() : resultList())
              : Row(
                  children: [
                    SizedBox(width: 280, child: resultList()),
                    const VerticalDivider(width: 1),
                    Expanded(child: preview()),
                  ],
                ),
        ),
        if (showFooter) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (!mobile)
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                if (!mobile) const Spacer(),
                if (mobile)
                  Expanded(
                    child: FilledButton(
                      onPressed: usable ? apply : null,
                      child: Text(
                        widget.lyrics
                            ? (widget.job.tags.lyrics.isEmpty ? '使用歌词' : '替换歌词')
                            : '应用 $count 项',
                      ),
                    ),
                  )
                else
                  FilledButton(
                    onPressed: usable ? apply : null,
                    child: Text(
                      widget.lyrics
                          ? (widget.job.tags.lyrics.isEmpty ? '使用歌词' : '替换歌词')
                          : '应用 $count 项',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
    final adaptiveBody = LayoutBuilder(
      builder: (context, bounds) => bounds.maxHeight < 340
          ? SingleChildScrollView(child: SizedBox(height: 520, child: body))
          : body,
    );
    return mobile
        ? Dialog.fullscreen(child: SafeArea(child: adaptiveBody))
        : Dialog(
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: SizedBox(
              width: 760,
              height: math.max(
                160,
                math.min(
                  648,
                  MediaQuery.sizeOf(context).height -
                      MediaQuery.viewInsetsOf(context).bottom -
                      48,
                ),
              ),
              child: adaptiveBody,
            ),
          );
  }
}
