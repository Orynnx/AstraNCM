import 'dart:async';
import 'dart:io';
import 'package:astra_ncm/main.dart';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:astra_ncm/services/metadata_search.dart';
import 'package:astra_ncm/ui/metadata_dialog.dart';
import 'package:astra_ncm/ui/tag_editor.dart';
import 'package:astra_ncm/ui/workspace_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const reviewTitles = ['晨间频率', '夜航信号', '慢下来的时光'];

Future<void> loadReviewFonts() async {
  for (final entry in {
    'Microsoft YaHei UI': 'C:/Windows/Fonts/msyh.ttc',
    'MaterialIcons':
        'C:/Develop/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  }.entries) {
    final file = File(entry.value);
    if (await file.exists()) {
      await (FontLoader(entry.key)..addFont(
            Future.value(ByteData.sublistView(await file.readAsBytes())),
          ))
          .load();
    }
  }
}

LibraryController reviewController({bool withSongs = true}) {
  final c = LibraryController();
  c.settings.outputDirectory = 'C:/Music/AstraNCM';
  c.settings.outputLabel = 'C:/Music/AstraNCM';
  if (withSongs) addReviewSongs(c);
  c.history.addAll(
    List.generate(
      3,
      (i) => ExportRecord(
        title: reviewTitles[i],
        artist: 'Astra Lab',
        location: File(
          'assets/demo/${i == 1 ? 'mp3' : 'flac'}.ncm',
        ).absolute.path,
        format: i == 1 ? 'MP3' : 'FLAC',
        bytes: i == 1 ? 8600000 : 23000000,
        date: DateTime.now().subtract(
          Duration(days: i == 2 ? 1 : 0, minutes: i * 9),
        ),
      ),
    ),
  );
  return c;
}

void addReviewSongs(LibraryController c) {
  c.jobs.addAll(
    List.generate(
      3,
      (i) => MusicJob(
        id: '$i',
        inputPath: 'sample$i.ncm',
        originalName: 'Astra Lab - ${reviewTitles[i]}.ncm',
        size: i == 1 ? 8600000 : 23000000,
        isNcm: true,
        sourceFormat: i == 1 ? 'mp3' : 'flac',
        tags: MusicTags(
          title: reviewTitles[i],
          artist: 'Astra Lab',
          album: '日常聆听',
          lyrics: '[00:00.00] 让声音陪伴每一个日常\n[00:05.00] 把喜欢的音乐留在身边',
        ),
      ),
    ),
  );
  c.activeId = '0';
}

class ReviewMetadataSearch extends MetadataSearch {
  @override
  Future<List<MetadataCandidate>> search(
    String query, {
    required bool lyrics,
  }) async => [
    MetadataCandidate(
      lyrics ? 'LRCLIB' : 'Apple Music',
      MusicTags(
        title: '晨间频率',
        artist: 'Astra Lab',
        album: '日常聆听 · 特别版',
        year: '2026',
        genre: 'Electronic',
        albumArtist: 'Astra Lab',
        track: '1',
        disc: '1',
        lyrics: '[00:00.00] 晨光落在窗台上\n[00:05.00] 让这一刻慢下来\n[00:10.00] 把声音留在身边',
      ),
      duration: 218,
    ),
    MetadataCandidate(
      lyrics ? 'LRCLIB' : 'Apple Music',
      MusicTags(
        title: '晨间频率（现场版）',
        artist: 'Astra Lab',
        album: '清晨现场',
        year: '2025',
        lyrics: '晨光落在窗台上\n让这一刻慢下来',
      ),
      duration: 226,
    ),
  ];
}

Future<void> openReviewMetadata(
  WidgetTester tester,
  MusicJob job, {
  bool lyrics = false,
}) async {
  unawaited(
    showDialog<void>(
      context: tester.element(find.byType(WorkspaceScreen)),
      builder: (_) => MetadataDialog(
        job: job,
        lyrics: lyrics,
        service: ReviewMetadataSearch(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> closeReviewEditor(WidgetTester tester, double width) async {
  if (width >= 1100) return;
  await tester.tap(find.byTooltip(width < 600 ? '返回' : '关闭'));
  await tester.pumpAndSettle();
}

class ReviewViewport {
  final double width, height, scale, keyboard;
  final String name;
  const ReviewViewport(
    this.width,
    this.height,
    this.name, {
    this.scale = 1,
    this.keyboard = 0,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadReviewFonts);
  for (final spec in [
    const ReviewViewport(390, 844, 'phone'),
    const ReviewViewport(800, 1280, 'tablet'),
    const ReviewViewport(1280, 800, 'desktop-1280'),
    const ReviewViewport(1440, 900, 'desktop-1440'),
    const ReviewViewport(800, 430, 'landscape'),
    const ReviewViewport(390, 640, 'phone-keyboard', keyboard: 260),
    const ReviewViewport(390, 844, 'phone-large-text', scale: 1.3),
    const ReviewViewport(1280, 800, 'desktop-large-text', scale: 1.3),
  ]) {
    testWidgets('responsive v1.1 ${spec.name}', (tester) async {
      tester.view.physicalSize = Size(spec.width, spec.height);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = spec.scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final oldError = FlutterError.onError;
      FlutterError.onError = (details) {
        debugPrint(details.toString());
        oldError?.call(details);
      };
      addTearDown(() => FlutterError.onError = oldError);
      final c = reviewController(withSongs: false);
      await tester.pumpWidget(AstraApp(controller: c));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'empty ${spec.name}');
      expect(find.text('添加音乐'), findsOneWidget);
      addReviewSongs(c);
      c.changed(save: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'ready ${spec.name}');
      if (spec.width < 1100) {
        await tester.tap(find.text('晨间频率').first);
        await tester.pumpAndSettle();
      }
      expect(find.text('歌曲信息'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'editor ${spec.name}');
      if (spec.scale > 1) {
        final inputs = find.descendant(
          of: find.byType(TagEditor),
          matching: find.byType(EditableText),
        );
        for (final element in inputs.evaluate()) {
          final editable = tester
              .state<EditableTextState>(find.byWidget(element.widget))
              .renderEditable;
          expect(
            editable.size.height + .5,
            greaterThanOrEqualTo(editable.preferredLineHeight),
            reason: 'Input text must fit at ${spec.scale} scale',
          );
        }
      }
      if (spec.keyboard > 0) {
        tester.view.viewInsets = FakeViewPadding(bottom: spec.keyboard);
        await tester.pumpAndSettle();
        final field = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.controller?.text == '晨间频率',
        );
        await tester.scrollUntilVisible(
          field,
          120,
          scrollable: find
              .descendant(
                of: find.byType(TagEditor),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(field);
        await tester.showKeyboard(field);
        tester.view.viewInsets = FakeViewPadding(bottom: spec.keyboard);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'editor keyboard ${spec.name}',
        );
        tester.view.viewInsets = FakeViewPadding.zero;
        tester.testTextInput.hide();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }
      await closeReviewEditor(tester, spec.width);
      await openReviewMetadata(tester, c.jobs.first);
      await tester.tap(find.text('搜索').last);
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'metadata results ${spec.name}',
      );
      if (spec.width < 720 || spec.height < 560) {
        await tester.tap(
          find
              .descendant(
                of: find.byType(MetadataDialog),
                matching: find.text('晨间频率'),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'metadata confirmation ${spec.name}',
        );
      }
      await tester.tap(find.byTooltip('关闭').last);
      await tester.pumpAndSettle();
      c.navigate(1);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'history ${spec.name}');
      c.navigate(2);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'settings ${spec.name}');
      c.navigate(0);
      c.settings.theme = 'dark';
      c.changed(save: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'dark ${spec.name}');
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    });
  }
}
