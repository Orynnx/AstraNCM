import 'dart:convert';
import 'dart:io';
import 'package:astra_ncm/core/ncm_decoder.dart';
import 'package:astra_ncm/models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fixtures = Directory('test/fixtures');
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('astra_ncm_test_');
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });
  test(
    'independent Claude fixtures recover exact bytes and bounded keystream',
    () async {
      final manifest =
          jsonDecode(
                await File('${fixtures.path}/manifest.json').readAsString(),
              )
              as Map;
      for (final entry in manifest.entries) {
        final path = '${fixtures.path}/${entry.key}';
        if (entry.key.toString().contains('bad-key') ||
            entry.key.toString().contains('bad-magic')) {
          await expectLater(NcmDecoder.inspect(path), throwsFormatException);
          continue;
        }
        final header = await NcmDecoder.inspect(path);
        expect(header.format, entry.value['format'], reason: entry.key);
        expect(
          sha256.convert(header.keyStream).toString(),
          '806400dbc6b253d4736ad1532d643ff66d59523d03705d7bf642b9b0335b430a',
        );
        final output = '${temp.path}/${entry.key}.bin';
        await NcmDecoder.decode(path, output);
        expect(
          sha256.convert(await File(output).readAsBytes()).toString(),
          entry.value['audioSha256'],
          reason: entry.key,
        );
        if (entry.key.toString().contains('dj')) {
          expect(header.tags.title, '测试曲目 Test ♪');
        }
        if (entry.key.toString().contains('bad-meta')) {
          expect(header.warnings, isNotEmpty);
        }
      }
    },
  );
  test(
    'every header truncation fails cleanly; malicious lengths are bounded',
    () async {
      final bytes = await File(
        '${fixtures.path}/flac-normal.ncm',
      ).readAsBytes();
      final header = await NcmDecoder.inspect(
        '${fixtures.path}/flac-normal.ncm',
      );
      final partial = File('${temp.path}/partial.ncm');
      for (var end = 0; end <= header.audioOffset; end++) {
        await partial.writeAsBytes(bytes.sublist(0, end));
        await expectLater(
          NcmDecoder.inspect(partial.path),
          throwsFormatException,
          reason: 'truncated at $end',
        );
      }
      bytes.setRange(10, 14, [255, 255, 255, 255]);
      await partial.writeAsBytes(bytes);
      await expectLater(
        NcmDecoder.inspect(partial.path),
        throwsFormatException,
      );
    },
  );
  test('does not overwrite an existing destination', () async {
    final target = File('${temp.path}/keep.mp3');
    await target.writeAsString('original');
    await expectLater(
      NcmDecoder.decode('${fixtures.path}/mp3-normal.ncm', target.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(await target.readAsString(), 'original');
  });
  test(
    'safe filenames cannot escape destination or use Windows device names',
    () {
      expect(safeFilename('../../CON:bad?. '), '.._.._CON_bad_');
      expect(safeFilename('NUL'), '_NUL');
      expect(safeFilename('..'), '未命名');
      expect(safeFilename('A / B\\C'), 'A _ B_C');
      final tags = MusicTags()..inferFromFilename('歌手 - 歌曲.ncm');
      expect(tags.artist, '歌手');
      expect(tags.title, '歌曲');
    },
  );
}
