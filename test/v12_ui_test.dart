import 'dart:io';
import 'dart:ui' as ui;
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:astra_ncm/services/metadata_search.dart';
import 'package:astra_ncm/ui/batch_match_dialog.dart';
import 'package:astra_ncm/ui/batch_editor.dart';
import 'package:astra_ncm/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'layout_test.dart' as review;

class CatalogFixture extends MetadataSearch {
  @override
  Future<List<MetadataCandidate>> search(
    String query, {
    required bool lyrics,
  }) async {
    final title = query.contains('Morning') ? 'Morning' : 'Ambiguous';
    final result = MetadataCandidate(
      'Fixture',
      MusicTags(
        title: title,
        artist: 'Astra',
        album: 'New Album',
        year: '2026',
        lyrics: lyrics ? '[00:00]Hello' : '',
      ),
      duration: 180,
    );
    return title == 'Ambiguous'
        ? [
            result,
            MetadataCandidate(
              'Fixture',
              result.tags.copy()..album = 'Another Album',
              duration: 180,
            ),
          ]
        : [result];
  }
}

void main() {
  const captureDirectory = String.fromEnvironment(
    'V12_CAPTURE_DIR',
    defaultValue: 'artifacts/design-v1.2',
  );
  setUpAll(review.loadReviewFonts);
  for (final width in [390.0, 800.0, 1280.0]) {
    testWidgets('batch matching review and explicit application $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, width == 390 ? 844 : 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = Directory.systemTemp.createTempSync('astra-match-ui-');
      addTearDown(() => root.deleteSync(recursive: true));
      final c = LibraryController()..workspace = root;
      addTearDown(c.dispose);
      c.jobs.addAll([
        for (final title in ['Morning', 'Ambiguous'])
          MusicJob(
            id: title,
            inputPath: '$title.mp3',
            originalName: '$title.mp3',
            size: 100,
            isNcm: false,
            sourceFormat: 'mp3',
            tags: MusicTags(title: title, artist: 'Astra'),
            clearedTags: {'date'},
          ),
      ]);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    final child = BatchMatchDialog(
                      jobs: c.jobs,
                      controller: c,
                      service: CatalogFixture(),
                    );
                    if (width < 720) {
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => child),
                      );
                    } else {
                      showDialog<void>(
                        context: context,
                        builder: (_) => Dialog(
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: SizedBox(
                            width: 760,
                            height: 700,
                            child: child,
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('搜索 2 首'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.pumpAndSettle();
      expect(find.text('2 个相近结果，请选择'), findsOneWidget);
      expect(find.text('应用到 1 首'), findsOneWidget);
      expect(c.jobs.first.tags.album, isEmpty);
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('$captureDirectory/matching-${width.toInt()}.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.tap(find.text('应用到 1 首'));
      await tester.pumpAndSettle();
      expect(c.jobs.first.tags.album, 'New Album');
      expect(c.jobs.first.tags.year, isEmpty);
      expect(c.jobs.first.tags.lyrics, '[00:00]Hello');
      expect(c.jobs.last.tags.album, isEmpty);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(c.jobs.first.tags.album, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'batch clear requires explicit action; numbering previews before apply',
    (tester) async {
      final c = review.reviewController();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(Brightness.light),
          home: Scaffold(
            body: BatchEditor(jobs: c.jobs, controller: c),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('清空专辑'));
      await tester.tap(find.byTooltip('清空专辑'));
      await tester.pump();
      expect(c.jobs.first.tags.album, isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('batch-apply')));
      await tester.pumpAndSettle();
      expect(
        c.jobs.every(
          (j) => j.tags.album.isEmpty && j.clearedTags.contains('album'),
        ),
        isTrue,
      );
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('自动曲号'),
        -250,
        scrollable: find
            .descendant(
              of: find.byType(BatchEditor),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('自动曲号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '7');
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      expect(find.text('预览 3 首的改动'), findsOneWidget);
      expect(c.jobs.first.tags.track, isNot('7'));
      await tester.tap(find.byKey(const ValueKey('batch-apply')));
      await tester.pumpAndSettle();
      expect(c.jobs.map((j) => j.tags.track), ['7', '8', '9']);
      expect(tester.takeException(), isNull);
    },
  );
}
