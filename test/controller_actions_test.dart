import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/audio_engine.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:flutter_test/flutter_test.dart';

MusicJob job(
  String id, {
  JobStatus status = JobStatus.ready,
  bool selected = true,
}) => MusicJob(
  id: id,
  inputPath: '$id.ncm',
  originalName: '$id.ncm',
  size: 1000,
  isNcm: true,
  sourceFormat: 'flac',
  tags: MusicTags(title: id, artist: 'Astra'),
  status: status,
  selected: selected,
);

ExportRecord record(String id, {String? location}) => ExportRecord(
  title: id,
  artist: 'Astra',
  location: location ?? 'C:/Music/$id.flac',
  format: 'flac',
  bytes: 2048,
  date: DateTime(2026, 10, 2),
);

class FakeEngine extends AudioEngine {
  FakeEngine() : super(Directory.systemTemp);

  final calls = <String>[];
  Future<ExportRecord> Function(MusicJob)? onConvert;
  Future<MusicJob> Function(String, String)? onImport;
  void Function()? onCancel;

  @override
  Future<ExportRecord> convert(
    MusicJob job,
    AppSettings settings,
    void Function(double, String) report,
  ) async {
    calls.add(job.id);
    report(.5, '测试转换');
    return onConvert == null ? record(job.id) : await onConvert!(job);
  }

  @override
  Future<void> cancel() async => onCancel?.call();

  @override
  Future<MusicJob> import(
    String path,
    String id, {
    String? displayName,
  }) async => onImport == null ? job(id) : await onImport!(path, id);
}

void main() {
  late LibraryController controller;
  late FakeEngine engine;
  setUp(() {
    engine = FakeEngine();
    controller = LibraryController()..engine = engine;
  });
  tearDown(() => controller.dispose());

  test(
    'filter selection affects only specified rows and cannot mutate a run',
    () {
      controller.jobs.addAll([job('visible'), job('hidden'), job('other')]);
      controller.setSelected(['visible', 'missing'], false);
      expect(controller.jobs.map((j) => j.selected), [false, true, true]);
      controller.running = true;
      controller.setSelected(['hidden'], false);
      expect(controller.jobs[1].selected, isTrue);
      controller.running = false;
      controller.importing = true;
      controller.setSelected(['other'], false);
      expect(controller.jobs[2].selected, isTrue);
    },
  );

  test(
    'retry isolates failed rows and preserves original selection and history',
    () async {
      final failed = job('failed', status: JobStatus.failed, selected: false);
      controller.jobs.addAll([
        failed,
        job('ready'),
        job('old', status: JobStatus.complete),
      ]);
      controller.history.add(record('old'));
      await controller.retryFailed();
      expect(engine.calls, ['failed']);
      expect(failed.selected, isFalse);
      expect(controller.jobs[1].status, JobStatus.ready);
      expect(controller.history.map((e) => e.title), ['failed', 'old']);
      expect(controller.lastBatch!.requested, 1);
      expect(controller.lastBatch!.allSucceeded, isTrue);
      expect(controller.lastBatch!.exports.single.title, 'failed');
    },
  );

  test(
    'explicit IDs ignore selection, duplicates, missing and completed rows',
    () async {
      final first = job('first', selected: false);
      final second = job('second', status: JobStatus.failed, selected: false);
      controller.jobs.addAll([
        first,
        job('hidden'),
        second,
        job('done', status: JobStatus.complete),
      ]);
      await controller.startJobs([
        'second',
        'missing',
        'done',
        'first',
        'first',
      ]);
      expect(engine.calls, ['first', 'second']);
      expect(controller.jobs.map((j) => j.selected), [
        false,
        true,
        false,
        true,
      ]);
      expect(controller.jobs[1].status, JobStatus.ready);
      expect(controller.lastBatch!.total, 2);
      await controller.startJobs(['first', 'done', 'missing']);
      expect(engine.calls, ['first', 'second']);
    },
  );

  test(
    'retry one row leaves other failures and ready rows untouched',
    () async {
      final target = job('target', status: JobStatus.failed, selected: false);
      controller.jobs.addAll([
        job('other-failure', status: JobStatus.failed),
        job('ready'),
        target,
      ]);
      await controller.retryJob(target);
      expect(engine.calls, ['target']);
      expect(target.selected, isFalse);
      expect(controller.jobs.first.status, JobStatus.failed);
      expect(controller.jobs[1].status, JobStatus.ready);
      await controller.retryJob(target);
      await controller.retryJob(controller.jobs[1]);
      expect(engine.calls, ['target']);
      expect(controller.lastBatch!.total, 1);
    },
  );

  test(
    'explicit-run APIs refuse mutation while converting or importing',
    () async {
      final target = job('failed', status: JobStatus.failed, selected: false);
      controller.jobs.add(target);
      controller.running = true;
      await controller.startJobs([target.id]);
      await controller.retryJob(target);
      controller.running = false;
      controller.importing = true;
      await controller.startJobs([target.id]);
      await controller.retryJob(target);
      expect(engine.calls, isEmpty);
      expect(target.status, JobStatus.failed);
      expect(target.selected, isFalse);
      expect(controller.lastBatch, isNull);
    },
  );

  test(
    'normal start keeps existing eligibility and reports only this batch',
    () async {
      controller.jobs.addAll([
        job('ready'),
        job('failed', status: JobStatus.failed),
        job('cancelled', status: JobStatus.cancelled),
        job('unselected', selected: false),
        job('complete', status: JobStatus.complete),
      ]);
      controller.history.add(record('previous'));
      engine.onConvert = (j) async {
        if (j.id == 'failed') throw const FormatException('损坏的数据');
        return record(j.id);
      };
      await controller.start();
      expect(engine.calls, ['ready', 'failed', 'cancelled']);
      final result = controller.lastBatch!;
      expect(result.total, 3);
      expect(result.completed, 2);
      expect(result.failed, 1);
      expect(controller.processedThisRun, 3);
      expect(controller.runJobIds, {'ready', 'failed', 'cancelled'});
      expect(result.cancelled, 0);
      expect(result.unprocessed, 0);
      expect(result.allSucceeded, isFalse);
      expect(controller.jobs[1].error, '损坏的数据');
      expect(result.exports.map((e) => e.title), ['ready', 'cancelled']);
      expect(() => result.exports.clear(), throwsUnsupportedError);
      controller.history.clear();
      expect(result.exports, hasLength(2));
    },
  );

  test(
    'stopped batch separates cancellation from old unprocessed failures',
    () async {
      controller.jobs.addAll([
        job('first'),
        job('current'),
        job('not-started', status: JobStatus.failed),
      ]);
      final entered = Completer<void>();
      final current = Completer<ExportRecord>();
      engine.onConvert = (j) {
        if (j.id == 'current') {
          entered.complete();
          return current.future;
        }
        return Future.value(record(j.id));
      };
      engine.onCancel = () => current.completeError(ConversionCancelled());
      final running = controller.start();
      await entered.future;
      await controller.stop();
      await running;
      final result = controller.lastBatch!;
      expect(engine.calls, ['first', 'current']);
      expect(result.total, 3);
      expect(result.processed, 2);
      expect(controller.processedThisRun, 2);
      expect(controller.currentIndexThisRun, 2);
      expect(result.completed, 1);
      expect(result.failed, 0);
      expect(result.cancelled, 1);
      expect(result.unprocessed, 1);
      expect(result.stopped, isTrue);
      expect(controller.jobs[2].status, JobStatus.failed);
      expect(controller.running, isFalse);
      expect(controller.stopping, isFalse);
    },
  );

  test(
    'clearing finished rows keeps source, exported file, and export history',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'astra_clear_completed_',
      );
      try {
        final source = await File(
          '${folder.path}/source.ncm',
        ).writeAsString('source');
        final output = await File(
          '${folder.path}/export.flac',
        ).writeAsString('export');
        final completed = MusicJob(
          id: 'done',
          inputPath: source.path,
          originalName: 'source.ncm',
          size: 6,
          isNcm: true,
          sourceFormat: 'flac',
          tags: MusicTags(title: 'done'),
          status: JobStatus.complete,
          output: output.path,
        );
        controller.jobs.addAll([completed, job('remaining')]);
        controller.history.add(record('done', location: output.path));
        controller.activeId = 'done';
        controller.running = true;
        expect(await controller.clearCompleted(), 0);
        controller.running = false;
        expect(await controller.clearCompleted(), 1);
        expect(controller.jobs.single.id, 'remaining');
        expect(controller.activeId, 'remaining');
        expect(controller.history.single.location, output.path);
        expect(await source.readAsString(), 'source');
        expect(await output.readAsString(), 'export');
      } finally {
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'multi-remove is reversible, preserves order, active row and files',
    () async {
      final folder = await Directory.systemTemp.createTemp('astra_undo_');
      try {
        final source = await File(
          '${folder.path}/source.ncm',
        ).writeAsString('source');
        final first = job('first');
        final middle = MusicJob(
          id: 'middle',
          inputPath: source.path,
          originalName: 'source.ncm',
          size: 6,
          isNcm: true,
          sourceFormat: 'flac',
          tags: MusicTags(title: 'middle'),
        );
        controller.jobs.addAll([first, middle, job('last'), job('tail')]);
        controller.activeId = 'middle';
        controller.history.add(record('existing'));
        final removal = controller.removeJobs(['middle', 'tail', 'missing'])!;
        expect(removal.count, 2);
        expect(removal.entries.map((entry) => entry.index), [1, 3]);
        expect(controller.jobs.map((j) => j.id), ['first', 'last']);
        expect(controller.activeId, 'first');
        expect(await source.readAsString(), 'source');
        expect(controller.restoreJobs(removal), 2);
        expect(controller.jobs.map((j) => j.id), [
          'first',
          'middle',
          'last',
          'tail',
        ]);
        expect(controller.activeId, 'middle');
        expect(controller.jobs[1], same(middle));
        expect(controller.restoreJobs(removal), 0);
        expect(controller.history.single.title, 'existing');
        controller.running = true;
        expect(controller.removeJobs(['middle']), isNull);
        expect(controller.restoreJobs(removal), 0);
        controller.running = false;
        controller.importing = true;
        expect(controller.removeJobs(['middle']), isNull);
      } finally {
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'reading progress and import failures stay separate from conversion queue',
    () async {
      final entered = Completer<void>();
      final read = Completer<MusicJob>();
      engine.onImport = (path, id) {
        entered.complete();
        return read.future;
      };
      final importing = controller.importPaths(['Astra - new.ncm']);
      await entered.future;
      final placeholder = controller.jobs.single;
      expect(placeholder.reading, isTrue);
      expect(controller.importCurrent, 1);
      expect(controller.importTotal, 1);
      expect(placeholder.tags.title, 'new');
      expect(controller.pending, isEmpty);
      read.complete(job(placeholder.id));
      await importing;
      expect(controller.jobs.single.reading, isFalse);
      expect(controller.jobs.single, isNot(same(placeholder)));
      expect(controller.importAdded, 1);

      String? failedId;
      engine.onImport = (path, id) async {
        if (path == 'broken.ncm') {
          failedId = id;
          throw const FormatException('文件头损坏');
        }
        return job(id);
      };
      await controller.importPaths([
        'broken.ncm',
        'valid.ncm',
        'unsupported.txt',
      ]);
      expect(controller.jobs, hasLength(2));
      expect(controller.jobs.any((job) => job.id == failedId), isFalse);
      expect(controller.importCurrent, 3);
      expect(controller.importTotal, 3);
      expect(controller.importAdded, 1);
      expect(controller.importFailures.map((failure) => failure.filename), [
        'broken.ncm',
        'unsupported.txt',
      ]);
      expect(controller.importFailures.first.message, '文件头损坏');
      expect(controller.notice, '已添加 1 首，2 个无法读取');
      expect(controller.failedJobs, isEmpty);
      await controller.startJobs([failedId!]);
      await controller.retryFailed();
      expect(engine.calls, isEmpty);
      await controller.importPaths(['next.ncm']);
      expect(controller.importFailures, isEmpty);
      expect(controller.importCurrent, 1);
      expect(controller.importTotal, 1);
    },
  );

  test(
    'restart retains unfinished rows and history, removes completed queue rows',
    () async {
      final folder = await Directory.systemTemp.createTemp('astra_restore_');
      try {
        final input = await File(
          '${folder.path}/source.ncm',
        ).writeAsString('source');
        final completed = job('completed', status: JobStatus.complete).toJson()
          ..['inputPath'] = input.path;
        final failed = job('failed', status: JobStatus.failed).toJson()
          ..['inputPath'] = input.path
          ..['error'] = '导出失败';
        final reading = job('interrupted').toJson()..['reading'] = true;
        await File('${folder.path}/library.json').writeAsString(
          jsonEncode({
            'settings': {'outputDirectory': folder.path},
            'jobs': [completed, failed, reading],
            'history': [record('completed').toJson()],
          }),
        );
        await controller.initialize(directory: folder);
        expect(controller.jobs.map((j) => j.id), ['failed']);
        expect(controller.jobs.first.status, JobStatus.failed);
        expect(controller.jobs.first.error, '导出失败');
        expect(controller.importFailures.single.filename, 'interrupted.ncm');
        expect(controller.importFailures.single.message, '上次读取被中断，请重新添加');
        expect(controller.history.single.title, 'completed');
        expect(await input.readAsString(), 'source');
      } finally {
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'friendly locations preserve raw URIs and restore old export records',
    () async {
      const uri = 'content://media/external/downloads/1024';
      final old = record('old', location: uri).toJson()..remove('displayLabel');
      final restored = ExportRecord.fromJson(old);
      expect(restored.location, uri);
      expect(restored.displayLabel, 'Android 文件');
      controller.settings.outputLabel = 'primary:Music/Astra';
      controller.jobs.add(job('new'));
      engine.onConvert = (_) async => record('new', location: uri);
      await controller.start();
      final exported = controller.history.single;
      expect(exported.displayLabel, '内部存储 / Music / Astra');
      expect(
        ExportRecord.fromJson(exported.toJson()).displayLabel,
        exported.displayLabel,
      );
      expect(exported.location, uri);
      expect(
        friendlyLocationLabel(
          'content://com.android.externalstorage.documents/document/primary%3AMusic%2Ftest.flac',
        ),
        '内部存储 / Music / test.flac',
      );
      expect(
        friendlyLocationLabel('content://downloads/document/msf%3A129'),
        'Android 文件',
      );
      expect(record('windows').displayLabel, 'C:/Music/windows.flac');
    },
  );

  test('new imports and edits dismiss stale completion summaries', () async {
    controller.jobs.add(job('first'));
    await controller.start();
    expect(controller.lastBatch, isNotNull);
    await controller.importPaths(['new-track.ncm']);
    expect(controller.lastBatch, isNull);
    await controller.start();
    expect(controller.lastBatch, isNotNull);
    controller.markEdited(controller.jobs.first);
    expect(controller.lastBatch, isNull);
    expect(controller.jobs.first.status, JobStatus.ready);
    await controller.start();
    controller.dismissBatch();
    expect(controller.lastBatch, isNull);
  });

  test(
    'dismissed edit hint persists and old settings default to showing it',
    () {
      final settings = AppSettings()..editHintDismissed = true;
      expect(settings.copy().editHintDismissed, isTrue);
      final restored = AppSettings()..restore({});
      expect(restored.editHintDismissed, isFalse);
    },
  );
}
