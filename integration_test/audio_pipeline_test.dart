import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:astra_ncm/core/audio_tags.dart';
import 'package:astra_ncm/core/ncm_decoder.dart';
import 'package:astra_ncm/main.dart';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/audio_engine.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:crypto/crypto.dart';
import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native NCM pipeline, codecs, metadata, artwork, cancellation and UI',
    (tester) async {
      final base = Platform.isWindows
          ? Directory('artifacts/native-windows').absolute
          : Directory(
              p.join((await getApplicationSupportDirectory()).path, 'qa'),
            );
      await base.create(recursive: true);
      final root = await base.createTemp('run_');
      final engine = AudioEngine(root);
      final records = <Map<String, dynamic>>[];
      const lyrics = '[00:00.00]晨间 “音乐” 🎵\n[00:01.20]Hello, Astra!';
      final jobs = <MusicJob>[];
      for (final ext in ['flac', 'mp3']) {
        final bytes = await rootBundle.load('assets/demo/$ext.ncm');
        final input = File(p.join(root.path, '$ext.ncm'));
        await input.writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        final job = await engine.import(input.path, ext);
        expect(job.sourceFormat, ext);
        expect(job.coverPath, isNotNull);
        job.tags
          ..title = 'QA 测试 $ext'
          ..artist = 'Astra 测试'
          ..album = '原始合成音'
          ..albumArtist = 'Astra Lab'
          ..year = '2026'
          ..track = '2/8'
          ..disc = '1/2'
          ..genre = 'Electronic'
          ..lyrics = lyrics;
        jobs.add(job);
        final originalHash = sha256
            .convert(await input.readAsBytes())
            .toString();
        for (final format
            in ext == 'flac' ? OutputFormat.values : [OutputFormat.original]) {
          final settings = AppSettings()
            ..format = format
            ..outputDirectory = Platform.isWindows
                ? p.join(root.path, 'export')
                : null;
          final result = await engine.convert(job, settings, (_, _) {});
          final location = Platform.isAndroid
              ? (await FFmpegKitConfig.getSafParameterForRead(result.location))!
              : result.location;
          final info = await AudioEngine.probe(location);
          if (Platform.isWindows && settings.exportLyrics) {
            expect(
              await File(
                p.setExtension(result.location, '.lrc'),
              ).readAsString(),
              lyrics,
            );
          }
          expect(info.codec, switch (format) {
            OutputFormat.original => ext,
            OutputFormat.m4a => 'aac',
            OutputFormat.wav => 'pcm_s24le',
            _ => format.extension,
          });
          expect(info.duration, closeTo(3, .2));
          expect(info.tags.title, job.tags.title);
          if (format != OutputFormat.wav) {
            expect(info.hasCover, isTrue);
            expect(info.tags.lyrics, lyrics);
            expect(info.tags.album, job.tags.album);
            expect(info.tags.artist, job.tags.artist);
            expect(info.tags.albumArtist, job.tags.albumArtist);
            expect(info.tags.track, '2/8');
          }
          if (Platform.isWindows &&
              format == OutputFormat.original &&
              ext == 'flac') {
            final decoded = p.join(root.path, 'original.flac');
            await NcmDecoder.decode(input.path, decoded);
            final a = await FlacHeader.read(decoded);
            final b = await FlacHeader.read(result.location);
            expect(
              await sha256.bind(File(decoded).openRead(a.audioOffset)).first,
              await sha256
                  .bind(File(result.location).openRead(b.audioOffset))
                  .first,
            );
          }
          records.add({
            'source': ext,
            'target': format.name,
            'location': result.location,
            'codec': info.codec,
            'duration': info.duration,
            'tags': info.tags.toJson(),
            'cover': info.hasCover,
          });
        }
        expect(
          sha256.convert(await input.readAsBytes()).toString(),
          originalHash,
        );
      }
      final settings = AppSettings()
        ..outputDirectory = Platform.isWindows
            ? p.join(root.path, 'export')
            : null;
      final again = await engine.convert(jobs.first, settings, (_, _) {});
      expect(again.location, isNot(records.first['location']));
      await expectLater(
        engine.convert(jobs.first, settings, (_, _) {
          engine.cancel();
        }),
        throwsA(isA<ConversionCancelled>()),
      );
      expect(
        await Directory(p.join(root.path, 'processing')).list().toList(),
        isEmpty,
      );
      final bad = File(p.join(root.path, 'truncated.ncm'));
      final data = await File(jobs.first.inputPath).readAsBytes();
      await bad.writeAsBytes(data.sublist(0, data.length - 20000));
      final damaged = await engine.import(bad.path, 'broken');
      await expectLater(
        engine.convert(damaged, settings, (_, _) {}),
        throwsA(isA<FormatException>()),
      );
      final c = LibraryController();
      await c.initialize(directory: Directory(p.join(root.path, 'ui')));
      final captureKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: captureKey,
          child: AstraApp(controller: c),
        ),
      );
      await tester.pumpAndSettle();
      await c.loadDemo();
      await tester.pumpAndSettle();
      expect(find.text('晨间频率'), findsWidgets);
      expect(tester.takeException(), isNull);
      c.settings.outputDirectory = settings.outputDirectory;
      c.settings.format = OutputFormat.mp3;
      await tester.tap(find.byKey(const ValueKey('start-conversion')));
      for (var i = 0; i < 100 && !c.running && c.completed == 0; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      while (c.running) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      expect(c.completed, 2, reason: c.notice);
      expect(c.history.length, 2);
      final screenshot =
          await (captureKey.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 1);
      final pixels = await screenshot.toByteData(
        format: ui.ImageByteFormat.png,
      );
      await File(
        p.join(base.path, 'running-app.png'),
      ).writeAsBytes(pixels!.buffer.asUint8List());
      screenshot.dispose();
      await c.persist();
      await File(p.join(base.path, 'report.json')).writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'platform': Platform.operatingSystem,
          'records': records,
          'duplicateName': again.location,
          'cancelPassed': true,
          'truncationRejected': true,
          'uiBatchCompleted': c.completed,
        }),
      );
      if (Platform.isAndroid) {
        await AudioEngine.publish(
          p.join(base.path, 'report.json'),
          'AstraNCM-QA-report.json',
          AppSettings(),
        );
        await AudioEngine.publish(
          p.join(base.path, 'running-app.png'),
          'AstraNCM-QA-screen.png',
          AppSettings(),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
