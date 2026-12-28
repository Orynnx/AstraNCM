import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../models.dart';
import 'audio_engine.dart';

class LibraryController extends ChangeNotifier {
  final jobs = <MusicJob>[];
  final history = <ExportRecord>[];
  final settings = AppSettings();
  late Directory workspace;
  late AudioEngine engine;
  bool initialized = false;
  bool importing = false;
  int importCurrent = 0;
  int importTotal = 0;
  int importAdded = 0;
  int _idCounter = 0;
  final importFailures = <ImportFailure>[];
  int? androidSdk;
  bool running = false;
  bool stopping = false;
  bool paused = false;
  bool recoveredRun = false;
  bool get activeRun => running || paused;
  bool _pauseRequested = false;
  final resumeIds = <String>{};
  AppSettings? _resumeSettings;
  DateTime _lastNotification = DateTime(2000);
  String? notice;
  String? diagnosticNotice, noticeDetails;
  void failureNotice(String summary, Object error) {
    notice = diagnosticNotice = summary;
    noticeDetails = error.toString();
  }

  String? activeId;
  int page = 0;
  Future<void> _saveChain = Future.value();
  Timer? _saveTimer;
  int completedThisRun = 0;
  int processedThisRun = 0;
  int totalThisRun = 0;
  final runJobIds = <String>{};
  int get currentIndexThisRun => running && totalThisRun > 0
      ? (processedThisRun + 1).clamp(1, totalThisRun)
      : processedThisRun;
  BatchResult? lastBatch;
  MusicJob? get active => jobs.where((j) => j.id == activeId).firstOrNull;
  List<MusicJob> get pending =>
      jobs.where((j) => j.selected && _canConvert(j)).toList();
  int get completed => jobs.where((j) => j.status == JobStatus.complete).length;
  List<MusicJob> get failedJobs => jobs
      .where((j) => j.status == JobStatus.failed && _canConvert(j))
      .toList();
  bool _canConvert(MusicJob job) =>
      !job.reading &&
      !job.importError &&
      job.status != JobStatus.complete &&
      (!settings.tagsOnly || !job.isNcm);
  bool get needsOutputDirectory =>
      Platform.isAndroid &&
      androidSdk != null &&
      androidSdk! < 29 &&
      settings.outputDirectory == null;

  Future<void> initialize({Directory? directory}) async {
    workspace = directory ?? await getApplicationSupportDirectory();
    await workspace.create(recursive: true);
    engine = AudioEngine(workspace);
    if (Platform.isAndroid) {
      androidSdk = await AudioEngine.storage.invokeMethod<int>('sdk');
      AudioEngine.storage.setMethodCallHandler((call) async {
        if (call.method == 'stopFromNotification') await stop();
        if (call.method == 'pauseFromNotification') await pause();
        if (call.method == 'resumeFromNotification') await resume();
        if (call.method == 'backgroundTimeout') {
          await pause();
          notice = '后台处理已暂停，可继续';
          changed();
        }
      });
    }
    final stale = Directory(p.join(workspace.path, 'processing'));
    if (await stale.exists()) {
      // Only our private disposable staging area; never source/export folders.
      try {
        await stale.delete(recursive: true);
      } catch (_) {}
    }
    final file = File(p.join(workspace.path, 'library.json'));
    if (await file.exists()) {
      try {
        final data =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        settings.restore(Map<String, dynamic>.from(data['settings'] ?? {}));
        for (final item in (data['jobs'] as List? ?? [])) {
          final job = MusicJob.fromJson(Map<String, dynamic>.from(item));
          if (job.status == JobStatus.complete) continue;
          if (job.importError) {
            importFailures.add(
              ImportFailure(
                filename: job.originalName,
                message: job.error ?? '文件未能读取，请重新添加。',
              ),
            );
            continue;
          }
          if (await File(job.inputPath).exists()) {
            if (job.coverPath != null && !await File(job.coverPath!).exists()) {
              job.coverPath = null;
            }
            jobs.add(job);
          }
        }
        history.addAll(
          (data['history'] as List? ?? []).map(
            (j) => ExportRecord.fromJson(Map<String, dynamic>.from(j)),
          ),
        );
        final savedRun = data['run'] as Map?;
        if (savedRun != null) {
          resumeIds.addAll(
            List<String>.from(savedRun['ids'] ?? []).where(
              (id) =>
                  jobs.any((j) => j.id == id && j.status != JobStatus.complete),
            ),
          );
          if (resumeIds.isNotEmpty) {
            paused = true;
            recoveredRun = true;
            _resumeSettings = AppSettings()
              ..restore(Map<String, dynamic>.from(savedRun['settings'] ?? {}));
            notice = '已恢复 ${resumeIds.length} 首未完成任务';
          }
        }
      } catch (_) {
        notice = '无法读取上次的工作区，原文件和导出文件不变';
      }
    }
    if (!Platform.isAndroid && settings.outputDirectory == null) {
      final downloads =
          await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      settings.outputDirectory = p.join(downloads.path, 'AstraNCM');
      settings.outputLabel = settings.outputDirectory;
    }
    activeId = jobs.firstOrNull?.id;
    initialized = true;
    notifyListeners();
    if (Platform.isAndroid) {
      final action = await AudioEngine.storage.invokeMethod<String>(
        'getLaunchAction',
      );
      if (action == 'resume') unawaited(resume());
      if (action == 'stop') discardPausedRun();
    }
  }

  void changed({bool save = true}) {
    // A completed tags-only batch must not leave pending NCM behind a zero
    // count. Completed ordinary audio remains in the list but not in this mode.
    bool pendingJob(MusicJob job) =>
        !job.reading && !job.importError && job.status != JobStatus.complete;
    if (!activeRun &&
        settings.tagsOnly &&
        jobs.any((j) => pendingJob(j) && j.isNcm) &&
        !jobs.any((j) => pendingJob(j) && !j.isNcm)) {
      settings.tagsOnly = false;
    }
    notifyListeners();
    if (save && initialized) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 350), persist);
    }
  }

  Future<void> persist() {
    if (!initialized) return Future.value();
    final text = jsonEncode({
      'run': running || paused
          ? {
              'ids': (running ? runJobIds : resumeIds).toList(),
              'settings': (_resumeSettings ?? settings).toJson(),
            }
          : null,
      'settings': settings.toJson(),
      'jobs': jobs.map((j) => j.toJson()).toList(),
      'history': history.take(300).map((h) => h.toJson()).toList(),
    });
    _saveChain = _saveChain
        .then((_) async {
          final file = File(p.join(workspace.path, 'library.json'));
          final temp = File('${file.path}.tmp');
          await temp.writeAsString(text, flush: true);
          await temp.rename(file.path);
        })
        .catchError((Object error) {
          failureNotice('保存工作区失败，请检查存储空间', error);
          notifyListeners();
        });
    return _saveChain;
  }

  Future<void> pickFiles() async {
    if (importing || activeRun) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: Platform.isAndroid ? FileType.any : FileType.custom,
        allowedExtensions: Platform.isAndroid
            ? null
            : ['ncm', 'mp3', 'flac', 'm4a', 'wav'],
        dialogTitle: '添加音乐文件',
      );
      if (result == null) return;
      await importPaths(
        result.files.where((f) => f.path != null).map((f) => f.path!).toList(),
        names: {
          for (final f in result.files.where((f) => f.path != null))
            f.path!: f.name,
        },
      );
    } catch (e) {
      failureNotice('无法打开文件，请重新选择', e);
      changed(save: false);
    }
  }

  Future<void> loadDemo() async {
    if (activeRun || importing) return;
    final folder = await Directory(
      p.join(workspace.path, 'samples'),
    ).create(recursive: true);
    final paths = <String>[];
    for (final format in ['flac', 'mp3']) {
      final data = await rootBundle.load('assets/demo/$format.ncm');
      final file = File(p.join(folder.path, 'Astra-$format.ncm'));
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      paths.add(file.path);
    }
    await importPaths(paths);
  }

  Future<void> importPaths(
    List<String> paths, {
    Map<String, String> names = const {},
  }) async {
    if (importing || running) return;
    importing = true;
    importCurrent = 0;
    importTotal = paths.length;
    importAdded = 0;
    importFailures.clear();
    notice = null;
    changed(save: false);
    try {
      for (final original in paths) {
        importCurrent++;
        changed(save: false);
        final name = names[original] ?? p.basename(original);
        if (![
          '.ncm',
          '.mp3',
          '.flac',
          '.m4a',
          '.wav',
        ].contains(p.extension(name).toLowerCase())) {
          importFailures.add(
            ImportFailure(filename: name, message: '不支持这个文件格式'),
          );
          continue;
        }
        if (jobs.any((j) => j.inputPath == original)) continue;
        final id = '${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}';
        final placeholder = MusicJob(
          id: id,
          inputPath: original,
          originalName: name,
          size: 0,
          isNcm: p.extension(name).toLowerCase() == '.ncm',
          sourceFormat: p.extension(name).substring(1).toLowerCase(),
          tags: MusicTags()..inferFromFilename(name),
          reading: true,
        );
        jobs.add(placeholder);
        lastBatch = null;
        activeId ??= id;
        changed(save: false);
        String path = original;
        try {
          if (Platform.isAndroid) {
            final inputs = await Directory(
              p.join(workspace.path, 'imports'),
            ).create(recursive: true);
            path = p.join(
              inputs.path,
              '${id}_${safeFilename(p.basenameWithoutExtension(name))}${p.extension(name)}',
            );
            await File(original).copy(path);
          }
          final job = await engine.import(path, id, displayName: name);
          jobs[jobs.indexOf(placeholder)] = job;
          importAdded++;
          changed(save: false);
        } catch (e) {
          jobs.remove(placeholder);
          if (activeId == placeholder.id) activeId = jobs.firstOrNull?.id;
          importFailures.add(
            ImportFailure(
              filename: name,
              message: e.toString().replaceFirst('FormatException: ', ''),
            ),
          );
          changed(save: false);
        }
      }
    } finally {
      importing = false;
      if (importAdded > 0) {
        settings.tagsOnly = jobs.isNotEmpty && jobs.every((j) => !j.isNcm);
      }
      notice = importFailures.isNotEmpty
          ? '已添加 $importAdded 首，${importFailures.length} 个无法读取'
          : importAdded > 0
          ? '已添加 $importAdded 首'
          : '这些文件已经在列表中';
      changed();
      await persist();
    }
  }

  void select(MusicJob job) {
    activeId = job.id;
    changed(save: false);
  }

  void navigate(int value) {
    page = value;
    changed(save: false);
  }

  void dismissNotice() {
    notice = null;
    changed(save: false);
  }

  void dismissBatch() {
    lastBatch = null;
    changed(save: false);
  }

  /// Selects exactly the supplied rows, leaving hidden/filter-excluded rows alone.
  void setSelected(Iterable<String> ids, bool selected) {
    if (activeRun || importing) return;
    final requested = ids.toSet();
    for (final job in jobs) {
      if (requested.contains(job.id)) job.selected = selected;
    }
    changed();
  }

  void markEdited(MusicJob job) {
    if (activeRun || job.reading || job.importError) return;
    if (job.status == JobStatus.complete ||
        job.status == JobStatus.failed ||
        job.status == JobStatus.cancelled) {
      job.status = JobStatus.ready;
      job.progress = 0;
      job.error = null;
    }
    lastBatch = null;
    changed();
  }

  /// Removes queue entries, never export records or files in the output folder.
  Future<int> clearCompleted() async {
    return removeJobs(
          jobs
              .where((job) => job.status == JobStatus.complete)
              .map((job) => job.id),
        )?.count ??
        0;
  }

  Future<void> remove(MusicJob job) async {
    removeJobs([job.id]);
  }

  QueueRemoval? removeJobs(Iterable<String> ids) {
    if (activeRun || importing) return null;
    final requested = ids.toSet();
    final entries = <RemovedQueueEntry>[
      for (var index = 0; index < jobs.length; index++)
        if (requested.contains(jobs[index].id))
          RemovedQueueEntry(index, jobs[index]),
    ];
    if (entries.isEmpty) return null;
    final removal = QueueRemoval(entries: entries, activeId: activeId);
    jobs.removeWhere((job) => requested.contains(job.id));
    if (!jobs.any((job) => job.id == activeId)) activeId = jobs.firstOrNull?.id;
    lastBatch = null;
    changed();
    return removal;
  }

  int restoreJobs(QueueRemoval removal) {
    if (activeRun || importing) return 0;
    var restored = 0;
    for (final entry in removal.entries) {
      if (jobs.any((job) => job.id == entry.job.id)) continue;
      jobs.insert(entry.index.clamp(0, jobs.length), entry.job);
      restored++;
    }
    if (restored == 0) return 0;
    if (jobs.any((job) => job.id == removal.activeId)) {
      activeId = removal.activeId;
    } else {
      activeId ??= jobs.firstOrNull?.id;
    }
    lastBatch = null;
    changed();
    return restored;
  }

  Future<void> chooseOutput() async {
    if (running) return;
    try {
      if (Platform.isAndroid) {
        final result = await AudioEngine.storage
            .invokeMapMethod<String, String>('chooseDirectory');
        if (result == null) return;
        settings.outputDirectory = result['uri'];
        settings.outputLabel = result['label'];
      } else {
        final path = await FilePicker.platform.getDirectoryPath(
          dialogTitle: '选择转换结果保存位置',
        );
        if (path == null) return;
        settings.outputDirectory = path;
        settings.outputLabel = path;
      }
      changed();
    } catch (e) {
      failureNotice('无法选择文件夹，请重试', e);
      changed(save: false);
    }
  }

  Future<void> start() => _run();

  /// Runs the requested rows independently of checkbox state, in queue order.
  Future<void> startJobs(Iterable<String> ids) => _run(ids: ids.toSet());

  /// Retrying failures must not also convert unrelated selected/ready rows.
  Future<void> retryFailed() => _run(failedOnly: true);

  Future<void> retryJob(MusicJob job) => _run(failedOnly: true, ids: {job.id});

  Future<void> _run({
    bool failedOnly = false,
    Set<String>? ids,
    bool resuming = false,
  }) async {
    List<MusicJob> requested() {
      if (ids == null) return failedOnly ? failedJobs : pending;
      return jobs
          .where(
            (job) =>
                ids.contains(job.id) &&
                _canConvert(job) &&
                (!failedOnly || job.status == JobStatus.failed),
          )
          .toList();
    }

    if (running || (paused && !resuming) || importing || requested().isEmpty) {
      return;
    }
    if (Platform.isAndroid && androidSdk == null) {
      androidSdk = await AudioEngine.storage.invokeMethod<int>('sdk');
    }
    if (needsOutputDirectory) {
      await chooseOutput();
      if (settings.outputDirectory == null) return;
    }
    final queue = requested();
    final snapshot = settings.copy();
    if (snapshot.tagsOnly) snapshot.format = OutputFormat.original;
    final results = <ExportRecord>[];
    var failed = 0;
    var cancelled = 0;
    if (Platform.isAndroid) {
      try {
        await AudioEngine.storage.invokeMethod('startBackground');
      } catch (e) {
        failureNotice('无法启动后台处理，请重试', e);
        changed(save: false);
        return;
      }
    }
    running = true;
    paused = false;
    recoveredRun = false;
    _pauseRequested = false;
    resumeIds.clear();
    _resumeSettings = snapshot;
    stopping = false;
    completedThisRun = 0;
    processedThisRun = 0;
    totalThisRun = queue.length;
    runJobIds
      ..clear()
      ..addAll(queue.map((job) => job.id));
    lastBatch = null;
    notice = null;
    changed(save: false);
    await persist();
    try {
      for (final job in queue) {
        if (stopping) break;
        job.status = JobStatus.working;
        job.error = null;
        job.progress = 0;
        activeId = job.id;
        changed(save: false);
        await persist();
        try {
          var result = await engine.convert(job, snapshot, (progress, stage) {
            job.progress = progress;
            job.stage = stage;
            changed(save: false);
            _updateNotification(job);
          });
          if (result.location.startsWith('content:') &&
              result.displayLabel == 'Android 文件') {
            result = result.withDisplayLabel(snapshot.outputDisplayLabel);
          }
          job.output = result.location;
          job.warnings = result.warnings;
          job.status = JobStatus.complete;
          job.progress = 1;
          history.insert(0, result);
          results.add(result);
          completedThisRun++;
        } on ConversionCancelled {
          cancelled++;
          job.status = JobStatus.cancelled;
          job.stage = '已取消，可重新开始';
        } catch (e) {
          failed++;
          job.status = JobStatus.failed;
          job.error = e.toString().replaceFirst('FormatException: ', '');
        }
        processedThisRun++;
        changed();
        await persist();
      }
    } finally {
      running = false;
      if (Platform.isAndroid) {
        await AudioEngine.storage.invokeMethod('stopBackground');
      }
      paused = _pauseRequested;
      if (paused) {
        resumeIds.addAll(
          queue.where((j) => j.status != JobStatus.complete).map((j) => j.id),
        );
        if (Platform.isAndroid) {
          await AudioEngine.storage.invokeMethod('showPaused', {
            'remaining': resumeIds.length,
          });
        }
      }
      lastBatch = BatchResult(
        total: queue.length,
        completed: completedThisRun,
        failed: failed,
        cancelled: cancelled,
        unprocessed: queue.length - completedThisRun - failed - cancelled,
        stopped: stopping,
        exports: results,
      );
      notice = paused
          ? null
          : stopping
          ? '已停止队列，已完成的文件仍然保留'
          : '已完成 $completedThisRun 首${failed > 0 ? '，$failed 首失败，可查看原因后重试' : '，可在「已导出」中打开'}';
      stopping = false;
      changed();
      await persist();
    }
  }

  Future<void> stop() async {
    if (paused && !running) {
      discardPausedRun();
      return;
    }
    if (!running || stopping) return;
    stopping = true;
    changed(save: false);
    await engine.cancel();
  }

  void _updateNotification(MusicJob job) {
    if (!running ||
        !Platform.isAndroid ||
        DateTime.now().difference(_lastNotification).inMilliseconds < 600) {
      return;
    }
    _lastNotification = DateTime.now();
    final progress = totalThisRun == 0
        ? 0
        : ((processedThisRun + job.progress) / totalThisRun * 100).round();
    unawaited(
      AudioEngine.storage
          .invokeMethod('updateBackground', {
            'text': '$currentIndexThisRun / $totalThisRun · ${job.tags.title}',
            'progress': progress,
          })
          .catchError((Object _) {}),
    );
  }

  Future<void> pause() async {
    if (!running || stopping) return;
    _pauseRequested = true;
    await stop();
  }

  Future<void> resume() async {
    if (!paused || resumeIds.isEmpty || running) return;
    final saved = settings.copy();
    final ids = resumeIds.toSet();
    settings.restore((_resumeSettings ?? settings).toJson());
    try {
      await _run(ids: ids, resuming: true);
    } finally {
      settings.restore(saved.toJson());
      changed();
    }
  }

  void discardPausedRun() {
    if (running) return;
    paused = false;
    recoveredRun = false;
    resumeIds.clear();
    _resumeSettings = null;
    if (Platform.isAndroid) {
      unawaited(AudioEngine.storage.invokeMethod('stopBackground'));
    }
    changed();
  }

  Future<void> open(String location, {bool share = false}) async {
    try {
      if (Platform.isAndroid) {
        await AudioEngine.storage.invokeMethod('open', {
          'uri': location,
          'share': share,
        });
      } else {
        if (!await File(location).exists() &&
            !await Directory(location).exists()) {
          throw const FileSystemException('文件已移动或删除');
        }
        await Process.start('explorer.exe', [location]);
      }
    } catch (e) {
      failureNotice('无法打开文件', e);
      changed(save: false);
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}
