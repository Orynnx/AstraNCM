import 'dart:io';
import 'dart:ui' as ui;
import 'package:astra_ncm/ui/cover_studio.dart';
import 'package:astra_ncm/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'layout_test.dart' as review;

void main() {
  setUpAll(() async {
    await review.loadReviewFonts();
    Directory('artifacts/design-after').createSync(recursive: true);
  });
  for (final width in [390.0, 880.0]) {
    testWidgets('cover studio responsive and exports $width', (tester) async {
      tester.view.physicalSize = Size(width, width == 390 ? 844 : 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final workspace = Directory.systemTemp.createTempSync('astra-cover-test');
      addTearDown(() => workspace.deleteSync(recursive: true));
      final jobs = review.reviewController().jobs;
      final key = GlobalKey();
      final studioKey = GlobalKey();
      Map<String, String>? result;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showCoverStudio(context, jobs, workspace);
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('每首一张'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        RepaintBoundary(
          key: studioKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.light),
            home: CoverStudio(jobs: jobs, workspace: workspace),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final image =
            await (studioKey.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          'artifacts/design-after/cover-studio-${width.toInt()}.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showCoverStudio(context, jobs, workspace);
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('每首一张'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('用于所选 3 首'));
      });
      await tester.pumpAndSettle();
      // File writes and picture rasterization must run outside the fake clock.
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && result == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();
      expect(result?.length, 3);
      expect(result!.values.toSet().length, 3);
      final first = File(result!.values.first);
      expect(first.existsSync(), isTrue);
      expect(File('${first.path}.recipe.json').existsSync(), isTrue);
      final codec = await tester.runAsync(
        () => ui.instantiateImageCodec(first.readAsBytesSync()),
      );
      final frame = (await tester.runAsync(() => codec!.getNextFrame()))!;
      expect(frame.image.width, 1024);
      expect(frame.image.height, 1024);
      frame.image.dispose();
      codec!.dispose();

      for (var style = 0; style < 4; style++) {
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(Brightness.light),
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                    width: 512,
                    height: 512,
                    child: CustomPaint(
                      painter: CoverPainter(
                        CoverRecipe(
                          style: style,
                          palette: style,
                          seed: 54321,
                          title: '晨间频率',
                          subtitle: 'Astra Lab',
                          caption: '慢下来，听见生活',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final target = File(
            'artifacts/design-after/cover-${coverStyles[style]}.png',
          );
          await target.parent.create(recursive: true);
          await target.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}
