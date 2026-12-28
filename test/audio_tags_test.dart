import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:astra_ncm/core/audio_tags.dart';
import 'package:astra_ncm/core/ncm_decoder.dart';
import 'package:astra_ncm/models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('astra_tags_');
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });
  test('odd decryption chunks preserve stream offset', () async {
    final fixture = File('test/fixtures/flac-normal.ncm');
    final header = await NcmDecoder.inspect(fixture.path);
    final small = File('${temp.path}/small.ncm');
    await small.writeAsBytes(
      (await fixture.readAsBytes()).sublist(0, header.audioOffset + 1027),
    );
    final expected = sha256.convert(
      (await File('test/fixtures/tone.flac').readAsBytes()).sublist(0, 1027),
    );
    for (final size in [1, 255, 257, 65537]) {
      final out = File('${temp.path}/$size.bin');
      await NcmDecoder.decode(small.path, out.path, chunkSize: size);
      expect(sha256.convert(await out.readAsBytes()), expected);
    }
  });
  test(
    'FLAC preserves unspecified tags, picture and audio; explicit clears work',
    () async {
      final source = '${temp.path}/tagged.flac';
      final output = '${temp.path}/output.flac';
      final cover = await File('test/fixtures/cover.png').readAsBytes();
      await writeFlacTags(
        'test/fixtures/tone.flac',
        source,
        MusicTags(title: '原名', year: '2026', track: '3', genre: 'Test'),
        cover,
        240,
        240,
      );
      await writeFlacTags(source, output, MusicTags(title: '新名'), null, 0, 0);
      final header = await FlacHeader.read(output);
      final comments = utf8.decode(
        header.blocks.firstWhere((b) => b.type == 4).data,
        allowMalformed: true,
      );
      expect(comments, contains('DATE=2026'));
      expect(comments, contains('TRACKNUMBER=3'));
      expect(comments, contains('TITLE=新名'));
      expect(header.blocks.where((b) => b.type == 6).length, 1);
      final old = await FlacHeader.read(source);
      expect(
        await sha256.bind(File(source).openRead(old.audioOffset)).first,
        await sha256.bind(File(output).openRead(header.audioOffset)).first,
      );
      final cleared = '${temp.path}/cleared.flac';
      await writeFlacTags(
        source,
        cleared,
        MusicTags(),
        null,
        0,
        0,
        removeCover: true,
        cleared: {'date'},
      );
      final changed = await FlacHeader.read(cleared);
      expect(changed.blocks.where((b) => b.type == 6), isEmpty);
      expect(
        utf8.decode(
          changed.blocks.firstWhere((b) => b.type == 4).data,
          allowMalformed: true,
        ),
        isNot(contains('DATE=')),
      );
      final hash = sha256.convert(await File(source).readAsBytes());
      await expectLater(
        writeFlacTags(source, source, MusicTags(), null, 0, 0),
        throwsA(isA<FileSystemException>()),
      );
      expect(sha256.convert(await File(source).readAsBytes()), hash);
    },
  );
  test(
    'MP3 lyrics replacement preserves unrelated TXXX values mentioning lyrics',
    () async {
      final file = File('${temp.path}/lyrics.mp3');
      final body = [
        0,
        ...latin1.encode('comment'),
        0,
        ...latin1.encode('see lyrics: uslt'),
      ];
      final size = (ByteData(
        4,
      )..setUint32(0, body.length)).buffer.asUint8List();
      final frames = [...ascii.encode('TXXX'), ...size, 0, 0, ...body];
      await file.writeAsBytes([
        73,
        68,
        51,
        3,
        0,
        0,
        0,
        0,
        0,
        frames.length,
        ...frames,
        255,
        251,
        0,
        1,
      ]);
      await writeMp3Lyrics(file.path, '中文 🎵\nsecond');
      final bytes = await file.readAsBytes();
      expect(latin1.decode(bytes), contains('see lyrics: uslt'));
      expect(latin1.decode(bytes), contains('USLT'));
      expect(bytes.sublist(bytes.length - 4), [255, 251, 0, 1]);
    },
  );
}
