import 'dart:io';
import 'dart:ui' as ui;
import 'package:astra_ncm/main.dart';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/ui/metadata_dialog.dart';
import 'package:astra_ncm/ui/tag_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'layout_test.dart' as review;

void main() {
  const captureDirectory = String.fromEnvironment(
    'CAPTURE_DIR',
    defaultValue: 'artifacts/design-after',
  );
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(review.loadReviewFonts);
  for (final spec in [
    const review.ReviewViewport(390, 844, 'phone'),
    const review.ReviewViewport(800, 1280, 'tablet'),
    const review.ReviewViewport(1280, 800, 'desktop-1280'),
    const review.ReviewViewport(1440, 900, 'desktop-1440'),
  ]) {
    testWidgets('design v1.1 capture ${spec.name}', (tester) async {
      tester.view.physicalSize = Size(spec.width, spec.height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = review.reviewController(withSongs: false);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: AstraApp(controller: c),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture(String state) async {
        expect(tester.takeException(), isNull, reason: '${spec.name}/$state');
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('$captureDirectory/${spec.name}-$state.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
          await File('$captureDirectory/README.txt').writeAsString(
            'Flutter production widgets rendered on Windows at stated logical viewport sizes.\n'
            'Queue, progress, errors, export records and metadata candidates are deterministic test fixtures, not evidence of a native conversion or live service query.\n'
            'Metadata dialogs use the real components with an injected MetadataSearch fixture; no network requests.\n'
            'Platform-dependent actions reflect the Windows test host. Android native verification is separate.\n',
          );
        });
      }

      if (spec.name == 'phone' || spec.name == 'desktop-1280') {
        await capture('empty');
      }
      review.addReviewSongs(c);
      c.changed(save: false);
      await tester.pumpAndSettle();
      await capture('ready');
      if (spec.width < 1100) {
        await tester.tap(find.text('晨间频率').first);
        await tester.pumpAndSettle();
      }
      if (spec.name != 'desktop-1440') {
        await capture(spec.name == 'tablet' ? 'drawer' : 'editor');
      }
      if (spec.name == 'phone') {
        await tester.scrollUntilVisible(
          find.text('歌词'),
          220,
          scrollable: find
              .descendant(
                of: find.byType(TagEditor),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await capture('editor-lyrics');
      }
      await review.closeReviewEditor(tester, spec.width);
      if (spec.name == 'phone' || spec.name == 'desktop-1280') {
        await review.openReviewMetadata(tester, c.jobs.first);
        await tester.tap(find.text('搜索').last);
        await tester.pumpAndSettle();
        await capture('metadata-results');
        if (spec.name == 'phone') {
          await tester.tap(
            find
                .descendant(
                  of: find.byType(MetadataDialog),
                  matching: find.text('晨间频率'),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await capture('metadata-confirm');
        }
        await tester.tap(find.byTooltip('关闭').last);
        await tester.pumpAndSettle();
      }
      if (spec.name == 'desktop-1280') {
        await tester.tap(find.text('多选').first);
        await tester.pumpAndSettle();
        await capture('selection-empty');
        await tester.tap(find.text('晨间频率').first);
        await tester.tap(find.text('夜航信号').first);
        await tester.pumpAndSettle();
        await capture('multiselect');
        await tester.tap(find.byTooltip('退出多选'));
        await tester.pumpAndSettle();
      }
      if (spec.name == 'phone' || spec.name == 'desktop-1280') {
        c.jobs[0].status = JobStatus.complete;
        c.jobs[0].output = c.history.first.location;
        c.jobs[1].status = JobStatus.working;
        c.jobs[1].progress = .48;
        c.jobs[1].stage = '正在转换';
        c.running = true;
        c.completedThisRun = 1;
        c.totalThisRun = 3;
        c.changed(save: false);
        await tester.pumpAndSettle();
        await capture('running');
        c.running = false;
        for (final j in c.jobs) {
          j.status = JobStatus.complete;
          j.output = c.history.first.location;
        }
        c.completedThisRun = 3;
        c.lastBatch = BatchResult(
          total: 3,
          completed: 3,
          failed: 0,
          cancelled: 0,
          unprocessed: 0,
          stopped: false,
          exports: c.history,
        );
        c.changed(save: false);
        await tester.pumpAndSettle();
        await capture('complete');
        c.jobs[1].status = JobStatus.failed;
        c.jobs[1].error = 'FormatException: source audio is truncated';
        c.lastBatch = BatchResult(
          total: 3,
          completed: 2,
          failed: 1,
          cancelled: 0,
          unprocessed: 0,
          stopped: false,
          exports: c.history.take(2).toList(),
        );
        c.changed(save: false);
        await tester.pumpAndSettle();
        await capture('failure');
      }
      if (spec.name == 'phone' || spec.name == 'desktop-1440') {
        c.navigate(1);
        await tester.pumpAndSettle();
        await capture('history');
        c.navigate(2);
        await tester.pumpAndSettle();
        await capture('settings');
        c.navigate(0);
        c.settings.theme = 'dark';
        c.changed(save: false);
        await tester.pumpAndSettle();
        await capture('dark');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    });
  }
}
