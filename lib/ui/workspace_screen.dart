import 'dart:io';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models.dart';
import '../services/library_controller.dart';
import 'batch_editor.dart';
import 'failure_message.dart';
import 'tag_editor.dart';
import 'theme.dart';
import 'batch_match_dialog.dart';
import 'update_dialog.dart';
import '../services/app_updates.dart';

class WorkspaceScreen extends StatefulWidget {
  final LibraryController controller;
  const WorkspaceScreen({super.key, required this.controller});
  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  LibraryController get c => widget.controller;
  final selectedIds = <String>{};
  final queueScroll = ScrollController();
  final historyScroll = ScrollController();
  final rowKeys = <String, GlobalKey>{};
  bool selecting = false, dragging = false, userScrolled = false;
  bool wasRunning = false, showSearch = false;
  String filter = '', historyFilter = '', statusFilter = 'all';
  String? selectionAnchor, lastWorkingId, shownNotice;
  int editorRevision = 0;
  static const destinations = [
    (Icons.swap_horiz_rounded, '转换'),
    (Icons.folder_open_outlined, '已导出'),
    (Icons.tune_rounded, '设置'),
  ];
  bool get shortWindow => MediaQuery.sizeOf(context).height < 560;
  String get outputLabel => c.needsOutputDirectory
      ? '请选择保存位置'
      : (Platform.isWindows
            ? p.windows.normalize(c.settings.outputDisplayLabel)
            : c.settings.outputDisplayLabel);
  double get margin => MediaQuery.sizeOf(context).width < 600
      ? 16
      : MediaQuery.sizeOf(context).width < 1100
      ? 24
      : 32;
  List<MusicJob> get readyJobs => c.jobs
      .where(
        (j) =>
            !j.reading &&
            !j.importError &&
            (!c.settings.tagsOnly || !j.isNcm) &&
            (j.status == JobStatus.ready || j.status == JobStatus.cancelled),
      )
      .toList();
  List<MusicJob> get requested =>
      readyJobs.where((j) => !selecting || selectedIds.contains(j.id)).toList();
  List<MusicJob> get chosen =>
      c.jobs.where((j) => selectedIds.contains(j.id)).toList();
  List<MusicJob> get visible => c.jobs
      .where(
        (j) =>
            '${j.tags.title} ${j.tags.artist} ${j.originalName}'
                .toLowerCase()
                .contains(filter.toLowerCase()) &&
            (statusFilter == 'all' || statusFilter == j.status.name),
      )
      .toList();

  @override
  void initState() {
    super.initState();
    c.addListener(controllerChanged);
  }

  @override
  void didUpdateWidget(covariant WorkspaceScreen old) {
    super.didUpdateWidget(old);
    if (old.controller != c) {
      old.controller.removeListener(controllerChanged);
      c.addListener(controllerChanged);
    }
  }

  @override
  void dispose() {
    c.removeListener(controllerChanged);
    queueScroll.dispose();
    historyScroll.dispose();
    super.dispose();
  }

  void controllerChanged() {
    if (!mounted) return;
    selectedIds.removeWhere((id) => !c.jobs.any((j) => j.id == id));
    if (c.activeRun) {
      selecting = false;
      selectedIds.clear();
    }
    if (c.running && !wasRunning) {
      userScrolled = false;
      lastWorkingId = null;
    }
    wasRunning = c.running;
    final working = c.jobs
        .where((j) => j.status == JobStatus.working)
        .firstOrNull;
    if (working != null && working.id != lastWorkingId && !userScrolled) {
      lastWorkingId = working.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = rowKeys[working.id]?.currentContext;
        if (target != null && mounted && !userScrolled) {
          Scrollable.ensureVisible(
            target,
            alignment: .35,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
          );
        }
      });
    }
    final notice = c.notice;
    if (notice != null &&
        notice != shownNotice &&
        !notice.startsWith('已完成 ') &&
        !notice.startsWith('已停止')) {
      shownNotice = notice;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          toast(
            notice,
            action: c.importFailures.isNotEmpty
                ? SnackBarAction(label: '查看', onPressed: showImportFailures)
                : notice == c.diagnosticNotice && c.noticeDetails != null
                ? SnackBarAction(
                    label: '复制错误信息',
                    onPressed: () => Clipboard.setData(
                      ClipboardData(text: c.noticeDetails!),
                    ),
                  )
                : null,
          );
        }
      });
    }
    if (notice == null) shownNotice = null;
  }

  void showImportFailures() {
    final failures = List.of(c.importFailures);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('未添加的文件'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final failure in failures)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          failure.filename,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          explainFailure(
                            failure.message,
                            importing: true,
                          ).title,
                        ),
                      ],
                    ),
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
        ],
      ),
    );
  }

  void toast(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        action: action,
        duration: Duration(seconds: action == null ? 4 : 8),
      ),
    );
  }

  void leaveSelection() => setState(() {
    selecting = false;
    selectedIds.clear();
    selectionAnchor = null;
  });
  void enterSelection([MusicJob? job]) {
    if (c.activeRun || c.importing) return;
    setState(() {
      selecting = true;
      if (job != null) {
        selectedIds.add(job.id);
        selectionAnchor = job.id;
      }
    });
  }

  void selectRow(MusicJob job, {bool range = false}) {
    if (c.activeRun || c.importing) return;
    setState(() {
      selecting = true;
      final rows = visible,
          first = visible.indexWhere((j) => j.id == selectionAnchor),
          last = visible.indexOf(job);
      if (range && first >= 0 && last >= 0) {
        selectedIds.addAll(
          rows
              .sublist(
                first < last ? first : last,
                (first > last ? first : last) + 1,
              )
              .map((j) => j.id),
        );
      } else if (!selectedIds.add(job.id)) {
        selectedIds.remove(job.id);
      }
      selectionAnchor = job.id;
    });
  }

  void selectVisible() {
    if (c.activeRun || c.importing) return;
    setState(() {
      selecting = true;
      selectedIds.addAll(visible.map((j) => j.id));
    });
  }

  void invertVisible() => setState(() {
    for (final job in visible) {
      if (!selectedIds.add(job.id)) selectedIds.remove(job.id);
    }
  });

  Future<void> matchSelected() async {
    if (chosen.isEmpty || c.activeRun || c.importing) return;
    final child = BatchMatchDialog(jobs: chosen.toList(), controller: c);
    if (MediaQuery.sizeOf(context).width < 720) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => child),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: SizedBox(width: 760, height: 700, child: child),
        ),
      );
    }
  }

  Future<void> startRequested() async {
    final ids = requested.map((j) => j.id).toList();
    if (ids.isEmpty) return;
    if (selecting) leaveSelection();
    await c.startJobs(ids);
  }

  void activateRow(MusicJob job) {
    final keyboard = HardwareKeyboard.instance;
    if (selecting || keyboard.isControlPressed || keyboard.isShiftPressed) {
      selectRow(job, range: keyboard.isShiftPressed);
    } else {
      edit(job);
    }
  }

  void removeRows(List<MusicJob> jobs) {
    final removal = c.removeJobs(jobs.map((j) => j.id));
    if (removal == null) return;
    leaveSelection();
    toast(
      '已移出 ${removal.count} 首',
      action: SnackBarAction(
        label: '撤销',
        onPressed: () => c.restoreJobs(removal),
      ),
    );
  }

  void stepSong(int delta) {
    final index = c.jobs.indexWhere((j) => j.id == c.activeId) + delta;
    if (index >= 0 && index < c.jobs.length) c.select(c.jobs[index]);
  }

  Widget editor({bool modal = false}) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final job = c.active;
      if (job == null) return const Center(child: Text('选择一首歌曲'));
      final index = c.jobs.indexOf(job);
      return TagEditor(
        key: ValueKey('${job.id}:$editorRevision'),
        job: job,
        controller: c,
        modal: modal,
        position: index + 1,
        totalCount: c.jobs.length,
        onPrevious: index > 0 ? () => stepSong(-1) : null,
        onNext: index < c.jobs.length - 1 ? () => stepSong(1) : null,
        onRemove: () {
          removeRows([job]);
          if (modal && c.jobs.isEmpty) Navigator.pop(context);
        },
      );
    },
  );
  Future<void> edit(MusicJob job) async {
    c.select(job);
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1100) return;
    if (width < 600) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: SafeArea(child: editor(modal: true))),
        ),
      );
    } else {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭',
        barrierColor: Colors.black.withValues(alpha: .24),
        transitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        pageBuilder: (context, _, _) => Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              child: SizedBox(width: 400, child: editor(modal: true)),
            ),
          ),
        ),
        transitionBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          child: child,
        ),
      );
    }
  }

  Future<void> showBatchEditor() async {
    if (MediaQuery.sizeOf(context).width >= 1100) return;
    final child = BatchEditor(
      jobs: chosen,
      controller: c,
      modal: true,
      onApplied: () => setState(() => editorRevision++),
    );
    if (MediaQuery.sizeOf(context).width < 600) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: SafeArea(child: child)),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (_) =>
            Dialog(child: SizedBox(width: 480, height: 650, child: child)),
      );
    }
  }

  Future<void> confirmStop() async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('停止转换？'),
        content: Text('已导出的 ${c.completedThisRun} 首会保留，其余回到待转换。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('停止'),
          ),
        ],
      ),
    );
    if (stop == true) await c.stop();
  }

  void showExports() {
    c.navigate(1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (historyScroll.hasClients) historyScroll.jumpTo(0);
    });
  }

  Future<void> openFolder() async {
    final path = c.settings.outputDirectory;
    if (Platform.isWindows && path != null) {
      await c.open(path);
    } else {
      showExports();
    }
  }

  Future<void> locate(String path) async {
    if (!Platform.isWindows) return;
    try {
      await Process.start('explorer.exe', ['/select,', path]);
    } catch (_) {
      toast('无法打开文件夹');
    }
  }

  List<PopupMenuEntry<String>> menu(MusicJob job) => [
    const PopupMenuItem(value: 'edit', child: Text('编辑')),
    PopupMenuItem(
      value: 'convert',
      enabled: !c.activeRun && !job.reading && !job.importError,
      child: Text(
        c.settings.tagsOnly && !job.isNcm
            ? '保存标签'
            : job.status == JobStatus.complete
            ? '再次转换'
            : '转换',
      ),
    ),
    if (job.output != null)
      const PopupMenuItem(value: 'open', child: Text('打开')),
    if (Platform.isWindows && job.output != null)
      const PopupMenuItem(value: 'locate', child: Text('在文件夹中显示')),
    PopupMenuItem(
      value: 'remove',
      enabled: !c.activeRun,
      child: const Text('移出列表'),
    ),
  ];
  void menuAction(String action, MusicJob job) {
    switch (action) {
      case 'edit':
        edit(job);
      case 'convert':
        if (job.isNcm && c.settings.tagsOnly) {
          c.settings.tagsOnly = false;
          c.changed();
        }
        if (job.status == JobStatus.failed) {
          c.retryJob(job);
        } else {
          if (job.status == JobStatus.complete) c.markEdited(job);
          c.startJobs([job.id]);
        }
      case 'locate':
        locate(job.output!);
      case 'open':
        c.open(job.output!);
      case 'remove':
        removeRows([job]);
    }
  }

  Future<void> contextMenu(TapDownDetails details, MusicJob job) async {
    final box = Overlay.of(context).context.findRenderObject() as RenderBox;
    final result = await showMenu<String>(
      context: context,
      items: menu(job),
      position: RelativeRect.fromRect(
        details.globalPosition & const Size(1, 1),
        Offset.zero & box.size,
      ),
    );
    if (result != null) menuAction(result, job);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final width = MediaQuery.sizeOf(context).width,
          phone = MediaQuery.sizeOf(context).width < 600;
      return PopScope(
        canPop: !selecting,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && selecting) leaveSelection();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                c.pickFiles,
            const SingleActivator(LogicalKeyboardKey.enter, control: true):
                startRequested,
            const SingleActivator(LogicalKeyboardKey.keyA, control: true): () {
              if (c.page == 0) selectVisible();
            },
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (selecting) leaveSelection();
            },
            const SingleActivator(LogicalKeyboardKey.delete): () {
              if (selecting) removeRows(chosen);
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              bottomNavigationBar: phone
                  ? NavigationBar(
                      height: MediaQuery.textScalerOf(context).scale(12) > 12
                          ? 76
                          : 64,
                      selectedIndex: c.page,
                      onDestinationSelected: (value) {
                        if (selecting) leaveSelection();
                        c.navigate(value);
                      },
                      destinations: [
                        for (final d in destinations)
                          NavigationDestination(icon: Icon(d.$1), label: d.$2),
                      ],
                    )
                  : null,
              body: SafeArea(
                child: Row(
                  children: [
                    if (!phone) navigationRail(),
                    Expanded(
                      child: switch (c.page) {
                        1 => historyPage(phone),
                        2 => settingsPage(phone),
                        _ => workbench(phone, width >= 1100),
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
  Widget brandMark(double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primary,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      Icons.graphic_eq_rounded,
      color: Theme.of(context).colorScheme.onPrimary,
      size: size * .62,
    ),
  );
  Widget navigationRail() {
    final scheme = Theme.of(context).colorScheme;
    Widget item(int i) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Material(
        color: c.page == i ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            if (selecting) leaveSelection();
            c.navigate(i);
          },
          child: SizedBox(
            width: 64,
            height: 68,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  destinations[i].$1,
                  size: 24,
                  color: c.page == i ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 4),
                Text(
                  destinations[i].$2,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.33,
                    color: c.page == i
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Container(
      width: 80,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Tooltip(message: 'AstraNCM', child: brandMark(40)),
          ),
          item(0),
          item(1),
          const Spacer(),
          item(2),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget pageHeader(String title, bool phone, {Widget? action}) => Padding(
    padding: EdgeInsets.fromLTRB(
      margin,
      phone
          ? 0
          : shortWindow
          ? 8
          : 24,
      margin,
      phone ? 0 : 8,
    ),
    child: SizedBox(
      height: phone ? 56 : 40,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: phone ? 20 : 24,
                height: 1.33,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
  Widget centered(Widget child) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 920),
      child: child,
    ),
  );
  Widget workbench(bool phone, bool wide) => DropTarget(
    onDragEntered: (_) {
      if (!c.activeRun) setState(() => dragging = true);
    },
    onDragExited: (_) => setState(() => dragging = false),
    onDragDone: (d) {
      setState(() => dragging = false);
      c.importPaths(d.files.map((f) => f.path).toList());
    },
    child: Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                children: [
                  if (selecting)
                    selectionHeader(phone)
                  else
                    pageHeader(
                      '转换',
                      phone,
                      action: c.jobs.isEmpty
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (phone && c.jobs.length >= 8)
                                  IconButton(
                                    tooltip: '搜索',
                                    onPressed: () => setState(
                                      () => showSearch = !showSearch,
                                    ),
                                    icon: Icon(
                                      showSearch
                                          ? Icons.search_off
                                          : Icons.search,
                                    ),
                                  ),
                                FilledButton.tonalIcon(
                                  onPressed: c.activeRun || c.importing
                                      ? null
                                      : c.pickFiles,
                                  icon: const Icon(Icons.add_rounded, size: 20),
                                  label: const Text('添加文件'),
                                ),
                              ],
                            ),
                    ),
                  Expanded(
                    child: c.jobs.isEmpty
                        ? emptyState(phone)
                        : centered(queue(phone)),
                  ),
                  if (c.jobs.isNotEmpty) actionBar(phone),
                ],
              ),
            ),
            if (wide && c.jobs.isNotEmpty)
              Container(
                width: MediaQuery.sizeOf(context).width >= 1440 ? 400 : 360,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    left: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                ),
                child: selecting
                    ? BatchEditor(
                        key: ValueKey((selectedIds.toList()..sort()).join(',')),
                        jobs: chosen,
                        controller: c,
                        onCancel: leaveSelection,
                        onApplied: () => setState(() => editorRevision++),
                      )
                    : editor(),
              ),
          ],
        ),
        if (dragging)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.surface.withValues(alpha: .96),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  ),
                ),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.file_download_outlined, size: 48),
                      SizedBox(height: 16),
                      Text(
                        '松开即可添加',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
  Widget emptyState(bool phone) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          constraints.maxHeight > 500 ? 76 : 24,
          24,
          24,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Icon(
                    Icons.audio_file_outlined,
                    color: scheme.onSurfaceVariant,
                    size: 38,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  '添加音乐',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '支持 NCM、MP3、FLAC、M4A、WAV，可多选',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.6,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: phone ? double.infinity : 208,
                  child: FilledButton.icon(
                    onPressed: c.importing ? null : c.pickFiles,
                    icon: c.importing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_rounded, size: 20),
                    label: Text(c.importing ? '正在读取…' : '选择文件'),
                  ),
                ),
                if (Platform.isWindows)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      '或将文件拖入窗口',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                TextButton(
                  onPressed: c.importing ? null : c.loadDemo,
                  child: const Text('试用示例音轨'),
                ),
                const SizedBox(height: 12),
                Text(
                  '本机处理，不上传音乐',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget selectionHeader(bool phone) => Padding(
    padding: EdgeInsets.symmetric(horizontal: margin, vertical: phone ? 4 : 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: leaveSelection,
              tooltip: '退出多选',
              icon: const Icon(Icons.close),
            ),
            Expanded(
              child: Text(
                selectedIds.isEmpty ? '选择歌曲' : '已选 ${selectedIds.length} 首',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: '选择范围',
              onSelected: (v) {
                if (v == 'all') selectVisible();
                if (v == 'none') setState(selectedIds.clear);
                if (v == 'invert') invertVisible();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'all',
                  child: Text(
                    filter.isNotEmpty || statusFilter != 'all'
                        ? '全选当前结果（${visible.length} 首）'
                        : '全选（${visible.length} 首）',
                  ),
                ),
                const PopupMenuItem(value: 'none', child: Text('取消全选')),
                const PopupMenuItem(value: 'invert', child: Text('反选')),
              ],
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Text('全选'), Icon(Icons.expand_more, size: 16)],
                ),
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: selectedIds.isEmpty || c.running
                    ? null
                    : matchSelected,
                icon: const Icon(Icons.manage_search, size: 18),
                label: const Text('批量补全'),
              ),
              if (MediaQuery.sizeOf(context).width < 1100)
                TextButton.icon(
                  onPressed: selectedIds.isEmpty ? null : showBatchEditor,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('批量编辑'),
                ),
              TextButton.icon(
                onPressed: selectedIds.isEmpty
                    ? null
                    : () => removeRows(chosen),
                icon: const Icon(Icons.playlist_remove, size: 18),
                label: const Text('移出列表'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget queue(bool phone) {
    final scheme = Theme.of(context).colorScheme, rows = visible;
    final hadRun =
        c.lastBatch != null || c.completed > 0 || c.failedJobs.isNotEmpty;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      child: Column(
        children: [
          if (!selecting)
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  Expanded(
                    child: c.importing
                        ? Text(
                            '正在读取 ${c.importCurrent} / ${c.importTotal}',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          )
                        : hadRun && !c.activeRun
                        ? SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final item in [
                                  ('all', '全部'),
                                  ('complete', '已导出'),
                                  ('failed', '失败'),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: ChoiceChip(
                                      label: Text(
                                        item.$2,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      selected: statusFilter == item.$1,
                                      showCheckmark: false,
                                      onSelected: (_) => setState(
                                        () => statusFilter = item.$1,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : Text(
                            filter.isNotEmpty || statusFilter != 'all'
                                ? '显示 ${rows.length} 首，共 ${c.jobs.length} 首'
                                : c.activeRun
                                ? '${c.paused ? '已暂停' : '正在转换'}，已完成 ${c.completedThisRun} 首'
                                : '${readyJobs.length} 首待转换',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                  ),
                  if (!phone && c.jobs.length >= 8)
                    IconButton(
                      tooltip: '搜索',
                      onPressed: () => setState(() => showSearch = !showSearch),
                      icon: Icon(showSearch ? Icons.search_off : Icons.search),
                    ),
                  if (!selecting)
                    TextButton(
                      onPressed: c.activeRun || c.importing
                          ? null
                          : enterSelection,
                      child: const Text('多选'),
                    ),
                ],
              ),
            ),
          if (showSearch || filter.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: TextField(
                onChanged: (v) => setState(() => filter = v),
                decoration: const InputDecoration(
                  hintText: '搜索歌名、歌手或文件名',
                  prefixIcon: Icon(Icons.search, size: 20),
                  isDense: true,
                ),
              ),
            ),
          if (hadRun && (filter.isNotEmpty || statusFilter != 'all'))
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '显示 ${rows.length} 首，共 ${c.jobs.length} 首',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '没有匹配的歌曲',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            filter = '';
                            statusFilter = 'all';
                          }),
                          child: const Text('查看全部'),
                        ),
                      ],
                    ),
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      border: Border.all(color: scheme.outlineVariant),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n is ScrollStartNotification &&
                            n.dragDetails != null) {
                          userScrolled = true;
                        }
                        return false;
                      },
                      child: ListView.separated(
                        controller: queueScroll,
                        padding: EdgeInsets.zero,
                        itemCount: rows.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, indent: selecting ? 116 : 72),
                        itemBuilder: (_, i) => songRow(rows[i], phone),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget songRow(MusicJob job, bool phone) {
    final scheme = Theme.of(context).colorScheme;
    final working = job.status == JobStatus.working,
        complete = job.status == JobStatus.complete;
    final failed = job.status == JobStatus.failed,
        warning = complete && job.warnings.isNotEmpty;
    final incomplete =
        job.tags.title.trim().isEmpty || job.tags.artist.trim().isEmpty;
    final record = c.history.where((h) => h.location == job.output).firstOrNull;
    var source =
        '${job.isNcm ? 'NCM · ' : ''}${job.sourceFormat.toUpperCase()}';
    if (c.settings.format != OutputFormat.original &&
        c.settings.format.extension != job.sourceFormat.toLowerCase()) {
      source += ' → ${c.settings.format.label}';
    }
    final detail = job.reading
        ? '正在读取…'
        : working
        ? '正在转换 ${(job.progress * 100).round()}%'
        : failed
        ? explainFailure(job.error, importing: job.importError).title
        : warning
        ? '已导出，源文件可能不完整'
        : complete
        ? '${record?.format.toUpperCase() ?? job.sourceFormat.toUpperCase()} · ${formatBytes(record?.bytes ?? job.size)}'
        : '$source · ${formatBytes(job.size)}';
    final color = failed
        ? scheme.error
        : warning
        ? scheme.tertiary
        : working
        ? scheme.primary
        : scheme.onSurfaceVariant;
    final selected = selectedIds.contains(job.id),
        active =
            !selecting &&
            MediaQuery.sizeOf(context).width >= 1100 &&
            c.activeId == job.id;
    return GestureDetector(
      key: rowKeys.putIfAbsent(job.id, () => GlobalKey()),
      onSecondaryTapDown: (d) => contextMenu(d, job),
      child: Material(
        color: active || selected ? scheme.primaryContainer : scheme.surface,
        child: InkWell(
          onTap: () => activateRow(job),
          onLongPress: c.activeRun ? null : () => enterSelection(job),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(selecting ? 0 : 12, 10, 0, 10),
                child: Row(
                  children: [
                    if (selecting)
                      Checkbox(
                        value: selected,
                        onChanged: c.activeRun ? null : (_) => selectRow(job),
                      ),
                    AlbumArt(
                      path: job.coverPath,
                      title: job.tags.title,
                      size: 48,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            job.tags.title.isEmpty
                                ? p.basenameWithoutExtension(job.originalName)
                                : job.tags.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            job.tags.artist.isEmpty ? '未知歌手' : job.tags.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.33,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (failed && !job.importError)
                      TextButton(
                        onPressed: c.activeRun ? null : () => c.retryJob(job),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('重试', style: TextStyle(fontSize: 12)),
                      )
                    else if (warning)
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 20,
                        color: scheme.tertiary,
                      )
                    else if (complete)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 18,
                            color: scheme.primary,
                          ),
                          if (!phone)
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Text(
                                '已导出',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                        ],
                      )
                    else if (c.paused && c.resumeIds.contains(job.id))
                      Text(
                        job.status == JobStatus.cancelled ? '已暂停' : '排队中',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else if (c.settings.tagsOnly && job.isNcm)
                      Text(
                        '需转换',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else if (c.running &&
                        !working &&
                        !job.importError &&
                        !job.reading)
                      Text(
                        '排队中',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else if (incomplete && !working && !job.reading && !failed)
                      Text(
                        job.tags.title.trim().isEmpty ? '缺歌名' : '缺歌手',
                        style: TextStyle(fontSize: 12, color: scheme.tertiary),
                      ),
                    PopupMenuButton<String>(
                      tooltip: '更多',
                      itemBuilder: (_) => menu(job),
                      onSelected: (v) => menuAction(v, job),
                      icon: const Icon(Icons.more_horiz_rounded, size: 24),
                    ),
                  ],
                ),
              ),
              if (working)
                LinearProgressIndicator(value: job.progress, minHeight: 2),
            ],
          ),
        ),
      ),
    );
  }

  Widget actionBar(bool phone) {
    final scheme = Theme.of(context).colorScheme;
    final working = c.jobs
        .where((j) => j.status == JobStatus.working)
        .firstOrNull;
    Widget primary(String label, VoidCallback? action) => SizedBox(
      height: MediaQuery.textScalerOf(context).scale(14) > 14 ? 64 : 52,
      child: FilledButton(
        key: const ValueKey('start-conversion'),
        onPressed: action,
        style: FilledButton.styleFrom(
          padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 24),
        ),
        child: Text(label),
      ),
    );
    late Widget content;
    if (c.paused && !c.running) {
      content = Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.recoveredRun
                      ? '上次还剩 ${c.resumeIds.length} 首未完成'
                      : '已暂停，还剩 ${c.resumeIds.length} 首',
                ),
                const Text('继续时，当前这首从头开始', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
          TextButton(onPressed: c.discardPausedRun, child: const Text('停止')),
          primary('继续', c.resume),
        ],
      );
    } else if (c.running) {
      final progress = c.totalThisRun == 0
          ? 0.0
          : ((c.processedThisRun + (working?.progress ?? 0)) / c.totalThisRun)
                .clamp(0.0, 1.0);
      content = Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '正在转换 ${c.currentIndexThisRun} / ${c.totalThisRun}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  Platform.isAndroid
                      ? '可切到后台，进度见通知栏'
                      : working?.tags.title ?? '准备转换…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 5),
                LinearProgressIndicator(value: progress, minHeight: 3),
              ],
            ),
          ),
          const SizedBox(width: 16),
          OutlinedButton(
            onPressed: c.stopping ? null : c.pause,
            child: Text(c.stopping ? '正在暂停…' : '暂停'),
          ),
        ],
      );
    } else if (readyJobs.isNotEmpty || selecting) {
      final button = primary(
        c.settings.tagsOnly
            ? (requested.isEmpty ? '保存标签' : '保存标签 ${requested.length} 首')
            : selecting
            ? (requested.isEmpty ? '转换所选' : '转换所选 ${requested.length} 首')
            : '转换 ${requested.length} 首',
        requested.isEmpty || c.importing ? null : startRequested,
      );
      content = Row(
        children: [
          Expanded(
            child: phone
                ? InkWell(
                    onTap: showExportSettings,
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      height: MediaQuery.textScalerOf(context).scale(14) > 14
                          ? 64
                          : 52,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '导出设置',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${formatLabel(c.settings.format)} · ${shortLocation(outputLabel)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, size: 20),
                        ],
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, box) => Row(
                      children: [
                        SizedBox(
                          width: box.maxWidth > 380 ? 208 : 150,
                          child: InkWell(
                            onTap: showFormatPicker,
                            borderRadius: BorderRadius.circular(12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '导出方式',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Text(
                                      formatLabel(c.settings.format),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(Icons.expand_more, size: 20),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (box.maxWidth > 270) ...[
                          const SizedBox(width: 16),
                          Expanded(
                            child: InkWell(
                              onTap: c.chooseOutput,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        '保存到',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '更改',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    outputLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          button,
        ],
      );
    } else if (c.failedJobs.isNotEmpty) {
      final failures = c.failedJobs.length, done = c.completed;
      content = outcome(
        phone,
        icon: Icons.error_outline,
        color: scheme.error,
        title: done == 0 ? '$failures 首全部失败' : '$done 首已导出，$failures 首失败',
        subtitle: '',
        button: primary('重试', c.retryFailed),
        secondary: TextButton(
          onPressed: showExports,
          child: const Text('查看已导出', style: TextStyle(fontSize: 12)),
        ),
      );
    } else if (c.completed > 0) {
      content = outcome(
        phone,
        icon: Icons.check_circle_outline,
        color: scheme.primary,
        title: '已导出 ${c.completed} 首',
        subtitle: '保存在 $outputLabel',
        button: primary(
          Platform.isWindows ? '打开文件夹' : '查看已导出',
          Platform.isWindows ? openFolder : showExports,
        ),
        secondary: TextButton(
          onPressed: () async {
            await c.clearCompleted();
            if (mounted) setState(() => statusFilter = 'all');
          },
          child: const Text('清除已完成', style: TextStyle(fontSize: 12)),
        ),
      );
    } else {
      content = Row(
        children: [
          Expanded(
            child: Text(
              c.importing
                  ? '正在读取…'
                  : c.settings.tagsOnly
                  ? 'NCM 不能只保存标签，请切换到「转换」'
                  : '这些文件无法读取，请重新添加',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ),
          OutlinedButton(
            onPressed: c.importing
                ? null
                : () => removeRows(c.jobs.where((j) => j.importError).toList()),
            child: const Text('移出列表'),
          ),
        ],
      );
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 24, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!c.activeRun &&
              c.jobs.any(
                (j) =>
                    !j.isNcm &&
                    j.status != JobStatus.complete &&
                    !j.importError,
              )) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                height: 32,
                child: SegmentedButton<bool>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment(value: false, label: Text('转换')),
                    ButtonSegment(value: true, label: Text('只保存标签')),
                  ],
                  selected: {c.settings.tagsOnly},
                  onSelectionChanged: c.importing
                      ? null
                      : (v) {
                          c.settings.tagsOnly = v.single;
                          c.changed();
                        },
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (c.settings.tagsOnly &&
                c.jobs.any(
                  (j) => j.isNcm && (!selecting || selectedIds.contains(j.id)),
                ))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  selecting && requested.isEmpty
                      ? '所选均为 NCM，请切换到「转换」'
                      : '将跳过 ${c.jobs.where((j) => j.isNcm && (!selecting || selectedIds.contains(j.id))).length} 首 NCM',
                  style: TextStyle(fontSize: 12, color: scheme.tertiary),
                ),
              ),
          ],
          content,
        ],
      ),
    );
  }

  Widget outcome(
    bool phone, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required Widget button,
    required Widget secondary,
  }) => Row(
    children: [
      if (!phone) ...[
        Icon(icon, color: color, size: 24),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
      if (!phone) secondary,
      const SizedBox(width: 12),
      button,
    ],
  );
  String shortLocation(String label) => label.contains('\\')
      ? p.basename(label)
      : label.replaceFirst('内部存储 / ', '');
  String formatLabel(OutputFormat format) => c.settings.tagsOnly
      ? '保留原有编码'
      : format == OutputFormat.original
      ? '原始音质'
      : '转成 ${format == OutputFormat.m4a ? 'M4A' : format.label}';
  String formatDescription(OutputFormat format) => switch (format) {
    OutputFormat.original => '不重新编码，音质不变 · 推荐',
    OutputFormat.mp3 => '体积小，兼容性广 · ${c.settings.bitrate} kbps',
    OutputFormat.flac => '无损；源文件是 MP3 时音质不会提升',
    OutputFormat.m4a =>
      'AAC 编码，适合苹果设备 · ${c.settings.bitrate.clamp(128, 256)} kbps',
    OutputFormat.wav => '未压缩，体积最大；不能内嵌封面和歌词',
  };
  Future<void> showFormatPicker() => showExportSettings();

  Future<void> showExportSettings() async {
    if (c.activeRun) return;
    final phone = MediaQuery.sizeOf(context).width < 600;
    Widget body(BuildContext context) => ListenableBuilder(
      listenable: c,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '导出设置',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '导出方式',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (c.settings.tagsOnly)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('只更新标签，另存副本，原文件不变'),
                      ),
                    for (final format
                        in c.settings.tagsOnly
                            ? <OutputFormat>[]
                            : OutputFormat.values)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          formatLabel(format),
                          style: const TextStyle(fontSize: 14),
                        ),
                        subtitle: Text(
                          formatDescription(format),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Icon(
                          c.settings.format == format
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: c.settings.format == format
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        onTap: () {
                          c.settings.format = format;
                          c.changed();
                        },
                      ),
                    const Divider(height: 24),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('保存到', style: TextStyle(fontSize: 14)),
                      subtitle: Text(
                        outputLabel,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: TextButton(
                        onPressed: c.chooseOutput,
                        child: const Text('更改'),
                      ),
                    ),
                    if (c.settings.format == OutputFormat.mp3 ||
                        c.settings.format == OutputFormat.m4a)
                      bitrateSetting(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        '导出歌词文件',
                        style: TextStyle(fontSize: 14),
                      ),
                      subtitle: const Text(
                        '同名 .lrc，与音乐放在一起',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: c.settings.exportLyrics,
                      onChanged: (v) {
                        c.settings.exportLyrics = v;
                        c.changed();
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('完成'),
              ),
            ),
          ],
        ),
      ),
    );
    if (phone) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .92,
          ),
          child: body(context),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 480,
              maxHeight: (MediaQuery.sizeOf(context).height - 48).clamp(
                240,
                700,
              ),
            ),
            child: body(context),
          ),
        ),
      );
    }
  }

  Widget bitrateSetting() => ListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text('MP3 与 M4A 码率', style: TextStyle(fontSize: 14)),
    subtitle: const Text('M4A 最高 256 kbps', style: TextStyle(fontSize: 12)),
    trailing: DropdownButton<int>(
      value: c.settings.bitrate,
      underline: const SizedBox(),
      items: [
        for (final rate in [128, 192, 256, 320])
          DropdownMenuItem(
            value: rate,
            child: Text('$rate kbps', style: const TextStyle(fontSize: 13)),
          ),
      ],
      onChanged: c.activeRun
          ? null
          : (v) {
              c.settings.bitrate = v!;
              c.changed();
            },
    ),
  );

  String dayLabel(DateTime date) {
    final days = DateUtils.dateOnly(
      DateTime.now(),
    ).difference(DateUtils.dateOnly(date)).inDays;
    return days == 0
        ? '今天'
        : days == 1
        ? '昨天'
        : '${date.year} 年 ${date.month} 月 ${date.day} 日';
  }

  Widget historyPage(bool phone) {
    final scheme = Theme.of(context).colorScheme;
    final records = c.history
        .where(
          (r) => '${r.title} ${r.artist}'.toLowerCase().contains(
            historyFilter.toLowerCase(),
          ),
        )
        .toList();
    return Column(
      children: [
        pageHeader(
          '已导出',
          phone,
          action: !Platform.isWindows || c.history.isEmpty
              ? null
              : OutlinedButton.icon(
                  onPressed: openFolder,
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: Text(phone ? '文件夹' : '打开文件夹'),
                ),
        ),
        Expanded(
          child: c.history.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.folder_open_outlined,
                          size: 48,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          '还没有导出文件',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '转换后的音乐会显示在这里',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 24),
                        OutlinedButton(
                          onPressed: () => c.navigate(0),
                          child: const Text('去转换'),
                        ),
                      ],
                    ),
                  ),
                )
              : centered(
                  ListView(
                    controller: historyScroll,
                    padding: EdgeInsets.fromLTRB(margin, 16, margin, 24),
                    children: [
                      if (c.history.length > 20 ||
                          historyFilter.isNotEmpty) ...[
                        TextField(
                          onChanged: (value) =>
                              setState(() => historyFilter = value),
                          decoration: const InputDecoration(
                            hintText: '搜索歌名或歌手',
                            prefixIcon: Icon(Icons.search, size: 20),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (records.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(32),
                          child: Center(
                            child: Text(
                              '没有匹配的记录',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ),
                      for (var i = 0; i < records.length; i++) ...[
                        if (i == 0 ||
                            dayLabel(records[i].date) !=
                                dayLabel(records[i - 1].date))
                          Padding(
                            padding: const EdgeInsets.only(top: 12, bottom: 12),
                            child: Text(
                              dayLabel(records[i].date),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        historyRow(records[i], phone),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget historyRow(ExportRecord record, bool phone) {
    final scheme = Theme.of(context).colorScheme;
    final source = c.jobs.where((j) => j.output == record.location).firstOrNull;
    final exists = !Platform.isWindows || File(record.location).existsSync();
    void removeRecord() {
      c.history.remove(record);
      c.changed();
      toast('已从记录中移除');
    }

    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: exists ? () => c.open(record.location) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            children: [
              AlbumArt(path: source?.coverPath, title: record.title, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: exists
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${record.artist.isEmpty ? '未知歌手' : record.artist}${source?.tags.album.isNotEmpty == true ? ' · ${source!.tags.album}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      exists
                          ? '${record.format.toUpperCase()} · ${formatBytes(record.bytes)} · ${record.date.hour.toString().padLeft(2, '0')}:${record.date.minute.toString().padLeft(2, '0')}'
                          : '找不到文件',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: exists
                            ? scheme.onSurfaceVariant
                            : scheme.tertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!exists)
                TextButton(
                  onPressed: removeRecord,
                  child: const Text('从记录中移除', style: TextStyle(fontSize: 12)),
                )
              else if (Platform.isAndroid)
                IconButton(
                  tooltip: '分享文件',
                  onPressed: () => c.open(record.location, share: true),
                  icon: const Icon(Icons.ios_share_rounded, size: 22),
                )
              else
                IconButton(
                  tooltip: '在文件夹中显示',
                  onPressed: () => locate(record.location),
                  icon: const Icon(Icons.folder_open_outlined, size: 22),
                ),
              if (exists)
                PopupMenuButton<String>(
                  tooltip: '更多',
                  onSelected: (action) {
                    if (action == 'open') c.open(record.location);
                    if (action == 'remove') removeRecord();
                    if (action == 'location') {
                      showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('保存位置'),
                          content: SelectableText(record.displayLabel),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('关闭'),
                            ),
                          ],
                        ),
                      );
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'open', child: Text('打开文件')),
                    PopupMenuItem(value: 'location', child: Text('保存位置')),
                    PopupMenuItem(value: 'remove', child: Text('从记录中移除')),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget settingsPage(bool phone) => Column(
    children: [
      pageHeader('设置', phone),
      Expanded(
        child: ListView(
          padding: EdgeInsets.fromLTRB(margin, 16, margin, 24),
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    settingsGroup('导出', [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('保存位置'),
                        subtitle: Text(
                          outputLabel,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: c.activeRun ? null : c.chooseOutput,
                      ),
                      bitrateSetting(),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('文件名包含歌手'),
                        subtitle: Text(
                          c.settings.artistInFilename
                              ? '歌手 - 歌名；重名自动编号'
                              : '歌名；重名自动编号',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: c.settings.artistInFilename,
                        onChanged: c.activeRun
                            ? null
                            : (v) {
                                c.settings.artistInFilename = v;
                                c.changed();
                              },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('导出歌词文件'),
                        subtitle: const Text(
                          '同名 .lrc，与音乐放在一起',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: c.settings.exportLyrics,
                        onChanged: c.activeRun
                            ? null
                            : (v) {
                                c.settings.exportLyrics = v;
                                c.changed();
                              },
                      ),
                    ]),
                    const SizedBox(height: 24),
                    settingsGroup('外观', [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          runSpacing: 12,
                          children: [
                            const Text('主题', style: TextStyle(fontSize: 14)),
                            SegmentedButton<String>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: 'system',
                                  label: Text('跟随系统'),
                                ),
                                ButtonSegment(
                                  value: 'light',
                                  label: Text('浅色'),
                                ),
                                ButtonSegment(value: 'dark', label: Text('深色')),
                              ],
                              selected: {c.settings.theme},
                              onSelectionChanged: (v) {
                                c.settings.theme = v.first;
                                c.changed();
                              },
                            ),
                          ],
                        ),
                      ),
                    ]),
                    const SizedBox(height: 24),
                    settingsGroup('关于', [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('版本与更新'),
                        subtitle: const Text(appVersion),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => UpdateDialog(controller: c),
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: brandMark(40),
                        title: const Text(
                          'AstraNCM Dump',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          appVersion,
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showAboutDialog(
                          context: context,
                          applicationName: 'AstraNCM Dump',
                          applicationVersion: appVersion,
                          applicationIcon: brandMark(48),
                          children: const [
                            Text(
                              '由 Codex 与 Claude Opus 5.5 Max 协作开发。\n\n音频处理使用 FFmpeg 与 FFmpegKit。各组件许可证和源码地址见「查看许可」及项目第三方声明。元数据来自 Apple Music，歌词来自 LRCLIB。',
                            ),
                          ],
                        ),
                      ),
                      const ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('隐私'),
                        subtitle: Text(
                          '音乐只在本机处理；联网搜索时仅发送歌名和歌手',
                          style: TextStyle(fontSize: 12, height: 1.5),
                        ),
                      ),
                      if (Platform.isWindows)
                        const ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('键盘快捷键'),
                          subtitle: Text(
                            'Ctrl + O 添加文件  ·  Ctrl + Enter 转换\nCtrl + A 全选  ·  Esc 退出多选',
                            style: TextStyle(fontSize: 12, height: 1.8),
                          ),
                        ),
                    ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
  Widget settingsGroup(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 12),
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      Surface(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              children[i],
            ],
          ],
        ),
      ),
    ],
  );
}
