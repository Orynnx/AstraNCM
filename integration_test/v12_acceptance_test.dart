import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:astra_ncm/main.dart';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/audio_engine.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:crypto/crypto.dart';
import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native pause resume and tags-only preserve audio packets',
    (tester) async {
      final base = Platform.isWindows
          ? Directory('artifacts/native-v12-windows').absolute
          : Directory('${(await getApplicationSupportDirectory()).path}/v12qa');
      await base.create(recursive: true);
    final marker = File('${base.path}/paused.ready'); if (await marker.exists()) await marker.delete();
      final root = await base.createTemp('run_');
      final c = LibraryController();
      await c.initialize(directory: root);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: AstraApp(controller: c),
        ),
      );
      Future<void> capture(String name) async {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '${base.path}/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
        if (Platform.isAndroid) {
          await AudioEngine.publish(
            '${base.path}/$name.png',
            'AstraNCM-v12-$name.png',
            AppSettings(),
          );
        }
      }

      final input = '${root.path}/long.flac';
      await AudioEngine.run([
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=180',
        '-c:a',
        'flac',
        '-y',
        input,
      ]);
      for (var i = 0; i < 3; i++) {
        final job = await c.engine.import(
          input,
          'pause-$i',
          displayName: '晨间频率 ${i + 1}.flac',
        );
        job.tags
          ..title = '晨间频率 ${i + 1}'
          ..artist = 'Astra Lab';
        c.jobs.add(job);
      }
      c.settings
        ..format = OutputFormat.mp3
        ..tagsOnly = false;
      if (Platform.isWindows) {
        c.settings.outputDirectory = '${root.path}/exports';
      }
      final run = c.startJobs(c.jobs.map((j) => j.id));
      while (!c.jobs.any((j) => j.status == JobStatus.working)) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      await capture('running');
      await c.pause();
      await run;
      expect(c.paused, isTrue);
      expect(c.resumeIds, isNotEmpty);
      final remaining = c.resumeIds.length;
      await tester.pumpAndSettle();
      await capture('paused');
    if (Platform.isAndroid) { await marker.writeAsString('paused'); await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4))); }
      await c.importPaths([input]);
      expect(c.jobs.length, 3, reason: 'paused queue is locked');
      final resumed = c.resume();
      while (c.paused || c.running) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await resumed;
      expect(c.completed, 3, reason: c.notice);
      expect(c.history.length, 3);
      c.jobs.clear();
      final tagResults = <Map<String, dynamic>>[];
      for (final ext in ['mp3', 'flac']) {
        final source = '${root.path}/tags.$ext';
        await AudioEngine.run([
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=880:duration=3',
          '-c:a',
          ext == 'mp3' ? 'libmp3lame' : 'flac',
          '-y',
          source,
        ]);
        final job = await c.engine.import(source, 'tags-$ext');
        job.tags
          ..title = '标签保存 $ext'
          ..artist = 'Astra Lab'
          ..album = '只改标签'
          ..lyrics = '[00:00.00]Tags only';
        c.jobs.add(job);
      }
      c.settings
        ..tagsOnly = true
        ..format = OutputFormat.mp3;
      final tagRun = c.startJobs(c.jobs.map((j) => j.id));
      while (c.running || c.completed < 2) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tagRun;
      expect(c.completed, 2);
      for (final job in c.jobs) {
        final output = Platform.isAndroid
            ? (await FFmpegKitConfig.getSafParameterForRead(job.output!))!
            : job.output!;
        final info = await AudioEngine.probe(output);
        expect(info.codec, job.sourceFormat);
        expect(info.tags.title, job.tags.title);
        expect(info.tags.lyrics, job.tags.lyrics);
        final hashes = <String>[];
        for (final originalLocation in [job.inputPath, job.output!]) {
          final location = originalLocation.startsWith('content:')
              ? (await FFmpegKitConfig.getSafParameterForRead(
                  originalLocation,
                ))!
              : originalLocation;
          final hashFile = '${root.path}/hash-${hashes.length}.txt';
          await AudioEngine.run([
            '-i',
            location,
            '-map',
            '0:a:0',
            '-c:a',
            'copy',
            '-f',
            'hash',
            '-hash',
            'sha256',
            '-y',
            hashFile,
          ]);
          hashes.add(await File(hashFile).readAsString());
        }
        expect(
          hashes[0],
          hashes[1],
          reason: 'tags-only must preserve original audio packets',
        );
        tagResults.add({
          'codec': info.codec,
          'audioPacketsUnchanged': true,
          'packetHash': hashes[0].trim(),
          'sourceHash': sha256
              .convert(await File(job.inputPath).readAsBytes())
              .toString(),
        });
      }
      final report = File('${base.path}/acceptance.json');
      await report.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'platform': Platform.operatingSystem,
          'pausedRemaining': remaining,
          'resumeCompleted': 3,
          'pauseLocksImports': true,
          'tagsOnly': tagResults,
        }),
      );
      if (Platform.isAndroid) {
        await AudioEngine.publish(
          report.path,
          'AstraNCM-v12-acceptance.json',
          AppSettings(),
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
