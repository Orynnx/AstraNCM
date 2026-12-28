import 'dart:io';
import 'dart:convert';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/audio_engine.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:astra_ncm/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Android background queue completes while activity is hidden',
    (tester) async {
      final base = Directory(
        '${(await getApplicationSupportDirectory()).path}/bgqa',
      );
      await base.create(recursive: true);
      for (final name in ['ready.json', 'done.json', 'resume.ok']) {
        final file = File('${base.path}/$name');
        if (await file.exists()) await file.delete();
      }
      final c = LibraryController();
      await c.initialize(directory: base);
      c.jobs.clear();
      c.history.clear();
      c.discardPausedRun();
      final input = '${base.path}/source.flac';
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
      for (var i = 0; i < 12; i++) {
        final job = await c.engine.import(
          input,
          'bg-$i',
          displayName: 'background-$i.flac',
        );
        job.tags.title = 'Background QA $i';
        c.jobs.add(job);
      }
      c.settings.format = OutputFormat.mp3;
      await tester.pumpWidget(AstraApp(controller: c));
      await tester.pumpAndSettle();
      final run = c.startJobs(c.jobs.map((j) => j.id));
      await tester.runAsync(() async {
        while (!c.running) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await File(
          '${base.path}/ready.json',
        ).writeAsString(jsonEncode({'ready': true, 'pid': pid}));
        await run;
        await File('${base.path}/done.json').writeAsString(
          jsonEncode({
            'completed': c.completed,
            'running': c.running,
            'history': c.history.map((h) => h.toJson()).toList(),
          }),
        );
        // Host resumes the activity after capturing background/service evidence.
        while (!await File('${base.path}/resume.ok').exists()) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      });
      expect(c.completed, 12, reason: c.notice);
      await tester.pumpAndSettle();
      c.dispose();
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
