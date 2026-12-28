import 'dart:io';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/audio_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'concurrent Windows exports never overwrite existing tracks and pair LRC names',
    () async {
      if (!Platform.isWindows) return;
      final dir = await Directory.systemTemp.createTemp('astra_publish_');
      try {
        final output = await Directory('${dir.path}/export').create();
        final original = File('${output.path}/测试.mp3');
        await original.writeAsString('user original');
        await File(
          '${output.path}/测试 (2).lrc',
        ).writeAsString('existing lyrics');
        final settings = AppSettings()..outputDirectory = output.path;
        final sources = <File>[];
        for (var i = 0; i < 10; i++) {
          final source = File('${dir.path}/$i.bin');
          await source.writeAsString('payload $i');
          sources.add(source);
        }
        final results = await Future.wait([
          for (final source in sources)
            AudioEngine.publish(
              source.path,
              '测试.mp3',
              settings,
              companionExtension: '.lrc',
            ),
        ]);
        expect(
          results.map((r) => r['location']).toSet().length,
          10,
          reason: results.toString(),
        );
        expect(await original.readAsString(), 'user original');
        expect(await File('${output.path}/测试 (2).mp3').exists(), isFalse);
        for (var i = 0; i < sources.length; i++) {
          expect(
            await File(results[i]['location']!).readAsString(),
            'payload $i',
          );
        }
        expect(
          (await output.list().toList()).where((f) => f.path.endsWith('.part')),
          isEmpty,
        );
        expect((await output.list().toList()).length, 12);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
