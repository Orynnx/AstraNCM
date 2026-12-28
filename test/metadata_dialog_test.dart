import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/metadata_search.dart';
import 'package:astra_ncm/ui/metadata_dialog.dart';
import 'package:astra_ncm/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class CatalogFixture extends MetadataSearch {
  int calls = 0;
  @override
  Future<List<MetadataCandidate>> search(
    String query, {
    required bool lyrics,
  }) async {
    calls++;
    return [
      MetadataCandidate(
        lyrics ? 'LRCLIB' : 'Apple Music',
        MusicTags(
          title: '目录标题',
          artist: '',
          album: '新专辑',
          year: '2026',
          lyrics: '[00:01.00] 新歌词',
        ),
        duration: 180,
      ),
    ];
  }
}

void main() {
  for (final size in [
    const Size(1280, 800),
    const Size(390, 844),
    const Size(800, 430),
  ]) {
    testWidgets(
      'metadata confirmation ${size.width}x${size.height}: explicit search, safe defaults, apply',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final service = CatalogFixture();
        final job = MusicJob(
          id: '1',
          inputPath: 'sample.ncm',
          originalName: 'sample.ncm',
          size: 20,
          isNcm: true,
          sourceFormat: 'flac',
          tags: MusicTags(
            title: '我的标题',
            artist: '我的歌手',
            year: '2020',
            lyrics: '旧歌词',
          ),
        );
        MetadataChoice? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await showDialog<MetadataChoice>(
                      context: context,
                      builder: (_) =>
                          MetadataDialog(job: job, service: service),
                    );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        expect(service.calls, 0, reason: 'opening must not send a query');
        await tester.tap(find.text('搜索'));
        await tester.pumpAndSettle();
        expect(service.calls, 1);
        if (size.width < 720 || size.height < 560) {
          expect(find.text('确认要修改的信息'), findsNothing);
          await tester.tap(find.text('目录标题').first);
          await tester.pumpAndSettle();
        }
        expect(find.text('应用 1 项'), findsOneWidget);
        expect(find.text('现在：我的标题'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('全选'));
        await tester.pumpAndSettle();
        expect(find.text('应用 3 项'), findsOneWidget);
        await tester.tap(find.text('只补空白'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('应用 1 项'));
        await tester.pumpAndSettle();
        expect(result?.fields, {'album'});
        expect(
          job.tags.title,
          '我的标题',
          reason: 'preview never mutates the working track',
        );
        expect(
          job.tags.artist,
          '我的歌手',
          reason: 'missing catalog values never clear tags',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
