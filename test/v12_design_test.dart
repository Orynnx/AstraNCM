import 'dart:io';
import 'dart:ui' as ui;
import 'package:astra_ncm/main.dart';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/ui/cover_studio.dart';
import 'package:astra_ncm/ui/cover_crop.dart';
import 'package:astra_ncm/ui/update_dialog.dart';
import 'package:astra_ncm/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'layout_test.dart' as review;

void main() {
  const captureDirectory = String.fromEnvironment(
    'V12_CAPTURE_DIR',
    defaultValue: 'artifacts/design-v1.2',
  );
  setUpAll(review.loadReviewFonts);
  for (final width in [390.0, 1280.0]) {
    testWidgets('v1.2 workflow screenshots $width', (tester) async {
      tester.view.physicalSize = Size(width, width == 390 ? 844 : 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = Directory.systemTemp.createTempSync('astra-design12-');
      addTearDown(() => root.deleteSync(recursive: true));
      final c = review.reviewController()..workspace = root;
      addTearDown(c.dispose);
      final key = GlobalKey();
      Future<void> capture(String name) async {
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('$captureDirectory/${width.toInt()}-$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: AstraApp(controller: c),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.text('晨间频率').first);
      await tester.pumpAndSettle();
      await capture('selection');
      c.jobs.add(
        MusicJob(
          id: 'audio',
          inputPath: 'hello.mp3',
          originalName: 'Hello.mp3',
          size: 100,
          isNcm: false,
          sourceFormat: 'mp3',
          tags: MusicTags(title: 'Hello', artist: 'Astra'),
        ),
      );
      c.settings.tagsOnly = true;
      c.changed(save: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hello').first);
      await tester.pumpAndSettle();
      await capture('tags-only');
      c.paused = true;
      c.resumeIds.add('audio');
      c.changed(save: false);
      await tester.pumpAndSettle();
      await capture('paused');
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            key: UniqueKey(),
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.light),
            home: CoverStudio(jobs: c.jobs, workspace: root),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('字体与排版'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('字体与排版'));
      await tester.pumpAndSettle();
      await capture('typography');
      await capture('cover-gallery');
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            key: UniqueKey(),
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.light),
            home: Scaffold(body: UpdateDialog(controller: c)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await capture('updates');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('crop saves actual square PNG and leaves source untouched', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('astra-crop12-');
    addTearDown(() => root.deleteSync(recursive: true));
    final source = File('${root.path}/input.png');
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(Colors.blue, BlendMode.src);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 200, 800),
        Paint()..color = Colors.red,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(1200, 800);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await source.writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
    });
    final original = source.readAsBytesSync();
    String? result;
    final key = GlobalKey();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await cropCover(context, source.path, root);
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '用作封面'))
              .onPressed !=
          null) {
        break;
      }
    }
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final image =
          await (key.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(
        'artifacts/design-v1.2/390-crop.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
      await tester.tap(find.text('用作封面'));
      for (var i = 0; i < 60 && result == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(
        await File(result!).readAsBytes(),
      );
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 1024);
      expect(frame.image.height, 1024);
      frame.image.dispose();
      codec.dispose();
    });
    expect(source.readAsBytesSync(), original);
    expect(tester.takeException(), isNull);
  });
}
