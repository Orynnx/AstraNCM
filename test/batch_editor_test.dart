import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:astra_ncm/ui/batch_editor.dart';
import 'package:astra_ncm/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late LibraryController controller;
  late List<MusicJob> jobs;
  setUp(() {
    controller = LibraryController();
    jobs = [
      for (var index = 0; index < 2; index++)
        MusicJob(
            id: '$index',
            inputPath: '$index.ncm',
            originalName: '$index.ncm',
            size: 100,
            isNcm: true,
            sourceFormat: 'flac',
            tags: MusicTags(
              title: '歌曲 $index',
              artist: '歌手 $index',
              album: '共同专辑',
              track: '${index + 1}',
              lyrics: '独立歌词 $index',
            ),
            clearedTags: {'genre'},
            coverRemoved: index == 0,
            status: index == 0 ? JobStatus.failed : JobStatus.complete,
            error: index == 0 ? '之前的错误' : null,
            output: index == 1 ? 'old.flac' : null,
          )
          ..progress = index == 0 ? .5 : 1
          ..stage = '原状态 $index',
    ];
    controller.jobs.addAll(jobs);
  });
  tearDown(() => controller.dispose());

  Future<void> showEditor(WidgetTester tester, {VoidCallback? onCancel}) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: Scaffold(
          body: BatchEditor(
            jobs: jobs,
            controller: controller,
            onCancel: onCancel,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String name) => find.byKey(ValueKey('batch-field-$name'));
  Finder getApply() => find.byKey(const ValueKey('batch-apply'));

  testWidgets('empty selection has no editable fields or apply action', (
    tester,
  ) async {
    jobs.clear();
    await showEditor(tester);
    expect(find.byType(TextField), findsNothing);
    expect(getApply(), findsNothing);
    expect(find.text('批量编辑 0 首'), findsNothing);
    jobs.add(
      MusicJob(
        id: 'selected',
        inputPath: 'selected.mp3',
        originalName: 'selected.mp3',
        size: 1,
        isNcm: false,
        sourceFormat: 'mp3',
        tags: MusicTags(title: 'Selected'),
      ),
    );
    await showEditor(tester);
    expect(getApply(), findsOneWidget);
    expect(
      tester.widget<TextField>(field('title')).controller!.text,
      'Selected',
    );
  });

  testWidgets(
    'mixed values stay unchanged; only explicit nonempty edits apply',
    (tester) async {
      await showEditor(tester);
      expect(
        tester.widget<TextField>(field('artist')).controller!.text,
        isEmpty,
      );
      expect(tester.widget<TextField>(field('album')).controller!.text, '共同专辑');
      expect(tester.widget<FilledButton>(getApply()).onPressed, isNull);

      await tester.enterText(field('artist'), '暂时填写');
      await tester.enterText(field('artist'), '');
      await tester.ensureVisible(field('date'));
      await tester.enterText(field('date'), '2026');
      await tester.pump();
      expect(tester.widget<TextField>(field('date')).controller!.text, '2026');
      expect(tester.widget<FilledButton>(getApply()).onPressed, isNotNull);
      expect(jobs.map((job) => job.tags.year), ['', '']);
      await tester.tap(getApply());
      await tester.pumpAndSettle();
      expect(jobs.map((job) => job.tags.year), ['2026', '2026']);
      expect(jobs.map((job) => job.tags.artist), ['歌手 0', '歌手 1']);
      expect(jobs.map((job) => job.tags.album), ['共同专辑', '共同专辑']);
      expect(jobs.map((job) => job.tags.title), ['歌曲 0', '歌曲 1']);
      expect(jobs.map((job) => job.tags.track), ['1', '2']);
      expect(jobs.map((job) => job.tags.lyrics), ['独立歌词 0', '独立歌词 1']);
      expect(jobs.first.clearedTags, {'genre'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('apply then undo restores all tag and job state snapshots', (
    tester,
  ) async {
    final previous = jobs.map((job) => job.toJson().toString()).toList();
    final progress = jobs.map((job) => job.progress).toList();
    final stages = jobs.map((job) => job.stage).toList();
    await showEditor(tester);
    await tester.enterText(field('artist'), '共同歌手');
    await tester.ensureVisible(field('genre'));
    await tester.enterText(field('genre'), 'Electronic');
    await tester.pump();
    await tester.tap(getApply());
    await tester.pumpAndSettle();
    expect(jobs.every((job) => job.status == JobStatus.ready), isTrue);
    expect(jobs.every((job) => !job.clearedTags.contains('genre')), isTrue);
    expect(jobs.first.error, isNull);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(jobs.map((job) => job.toJson().toString()), previous);
    expect(jobs.map((job) => job.progress), progress);
    expect(jobs.map((job) => job.stage), stages);
    expect(find.text('已撤销'), findsOneWidget);
  });

  testWidgets('undo preserves a later edit instead of restoring over it', (
    tester,
  ) async {
    await showEditor(tester);
    await tester.enterText(field('artist'), '共同歌手');
    await tester.pump();
    await tester.tap(getApply());
    await tester.pumpAndSettle();
    jobs.first.tags.title = '后来编辑的歌曲名';
    controller.markEdited(jobs.first);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(jobs.first.tags.title, '后来编辑的歌曲名');
    expect(jobs.first.tags.artist, '共同歌手');
    expect(jobs.last.tags.artist, '歌手 1');
    expect(jobs.last.status, JobStatus.complete);
    expect(find.text('已撤销 1 首，之后改过的未还原'), findsOneWidget);
  });

  testWidgets('cancel discards draft and converting locks editable actions', (
    tester,
  ) async {
    var cancelled = false;
    await showEditor(tester, onCancel: () => cancelled = true);
    await tester.enterText(field('album'), '未应用的专辑');
    await tester.tap(find.text('取消'));
    expect(cancelled, isTrue);
    expect(jobs.map((job) => job.tags.album), ['共同专辑', '共同专辑']);
    controller.running = true;
    controller.changed(save: false);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field('album')).enabled, isFalse);
    expect(tester.widget<FilledButton>(getApply()).onPressed, isNull);
    expect(jobs.map((job) => job.tags.album), ['共同专辑', '共同专辑']);
    expect(tester.takeException(), isNull);
  });
}
