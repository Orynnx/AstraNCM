import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/app_updates.dart';
import 'package:astra_ncm/services/audio_engine.dart';
import 'package:astra_ncm/services/batch_matching.dart';
import 'package:astra_ncm/services/edit_transaction.dart';
import 'package:astra_ncm/services/filename_tags.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:astra_ncm/services/metadata_search.dart';
import 'package:astra_ncm/ui/cover_crop.dart';
import 'package:astra_ncm/ui/cover_studio.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'controller_actions_test.dart' as fixture;

class FixtureSearch extends MetadataSearch {
  List<MetadataCandidate> results = [];
  Object? error;
  Completer<List<MetadataCandidate>>? pending;
  @override
  Future<List<MetadataCandidate>> search(
    String query, {
    required bool lyrics,
  }) async {
    if (error != null) throw error!;
    return pending == null ? results : pending!.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('matching rejects title/artist/version mismatches and ties', () {
    final job = fixture.job('song')
      ..tags = MusicTags(title: 'Hello', artist: 'Adele');
    final exact = MetadataCandidate(
      'test',
      MusicTags(title: 'Hello', artist: 'Adele'),
    );
    final other = MetadataCandidate(
      'test',
      MusicTags(title: 'Hello (Live)', artist: 'Adele'),
    );
    final wrong = MetadataCandidate(
      'test',
      MusicTags(title: 'Hello', artist: 'Someone'),
    );
    final matcher = BatchMatcher();
    expect(matcher.reliable(job, [other, exact]), exact);
    expect(matcher.reliable(job, [wrong]), isNull);
    expect(matcher.reliable(job, [exact, exact]), exact);
    expect(
      matcher.reliable(job, [
        exact,
        MetadataCandidate('test', exact.tags.copy()..album = 'other'),
      ]),
      isNull,
    );
    job.duration = 200;
    expect(
      matcher.reliable(job, [
        MetadataCandidate('test', exact.tags, duration: 260),
      ]),
      isNull,
    );
  });
  test(
    'batch lookup cancellation ignores in-flight result; errors retry',
    () async {
      final service = FixtureSearch()..pending = Completer();
      final matcher = BatchMatcher(service: service);
      final row = MatchRow(fixture.job('song'));
      final future = matcher.search(row, lyrics: false);
      matcher.cancelled = true;
      service.pending!.complete([MetadataCandidate('test', row.job.tags)]);
      await future;
      expect(row.searched, isFalse);
      expect(row.chosenTags, isNull);
      matcher.cancelled = false;
      service.pending = null;
      service.error = const HttpException('offline');
      await matcher.search(row, lyrics: false);
      expect(row.error, isNotNull);
      service.error = null;
      service.results = [MetadataCandidate('test', row.job.tags)];
      await matcher.search(row, lyrics: false);
      expect(row.error, isNull);
      expect(row.include, isTrue);
    },
  );
  test(
    'filename extraction skips malformed patterns and retains track prefix',
    () {
      expect(
        extractFilenameTags('03 Adele - 25 - Hello.flac', 'artist|album|title'),
        {'artist': 'Adele', 'album': '25', 'title': 'Hello', 'track': '3'},
      );
      expect(extractFilenameTags('bad.mp3', 'artist|title'), isEmpty);
      expect(numberTracks([fixture.job('a'), fixture.job('b')], 7)['b'], {
        'track': '8',
      });
    },
  );
  test('undo never overwrites a later edit or completed export', () {
    final c = LibraryController();
    addTearDown(c.dispose);
    final a = fixture.job('a'), b = fixture.job('b');
    c.jobs.addAll([a, b]);
    final tx = EditTransaction(c.jobs);
    a.tags.album = b.tags.album = 'new';
    tx.seal();
    b.tags.album = 'later';
    expect(tx.undo(c), 1);
    expect(a.tags.album, '');
    expect(b.tags.album, 'later');
  });
  test('pause retries current item and preserves completed results', () async {
    final engine = fixture.FakeEngine();
    final c = LibraryController()..engine = engine;
    addTearDown(c.dispose);
    c.jobs.addAll([fixture.job('a'), fixture.job('b'), fixture.job('c')]);
    final started = Completer<void>(), blocked = Completer<ExportRecord>();
    engine.onConvert = (j) async {
      if (j.id == 'b') {
        started.complete();
        return blocked.future;
      }
      return fixture.record(j.id);
    };
    engine.onCancel = () => blocked.completeError(ConversionCancelled());
    final run = c.start();
    await started.future;
    await c.pause();
    await run;
    expect(c.paused, isTrue);
    expect(c.resumeIds, {'b', 'c'});
    expect(c.history.map((h) => h.title), ['a']);
    engine.onConvert = null;
    await c.resume();
    expect(c.completed, 3);
    expect(engine.calls, ['a', 'b', 'b', 'c']);
    expect(c.paused, isFalse);
  });
  test(
    'restart restores run IDs/settings without re-exporting completed files',
    () async {
      final dir = await Directory.systemTemp.createTemp('astra-recovery-');
      addTearDown(() => dir.delete(recursive: true));
      final input = File('${dir.path}/source.flac');
      await input.writeAsBytes([1, 2]);
      final a = fixture.job('a'), b = fixture.job('b');
      final dataA = a.toJson()
        ..['inputPath'] = input.path
        ..['status'] = 'complete';
      final dataB = b.toJson()
        ..['inputPath'] = input.path
        ..['status'] = 'working';
      await File('${dir.path}/library.json').writeAsString(
        jsonEncode({
          'settings': {'outputDirectory': dir.path},
          'jobs': [dataA, dataB],
          'run': {
            'ids': ['a', 'b'],
            'settings': AppSettings().toJson(),
          },
        }),
      );
      final c = LibraryController();
      addTearDown(c.dispose);
      await c.initialize(directory: dir);
      expect(c.jobs.single.id, 'b');
      expect(c.jobs.single.status, JobStatus.ready);
      expect(c.resumeIds, {'b'});
      expect(c.paused, isTrue);
    },
  );
  test(
    'tag-only queue excludes NCM and forces audio copy independent of selected format',
    () async {
      final e = fixture.FakeEngine();
      final c = LibraryController()..engine = e;
      addTearDown(c.dispose);
      final ncm = fixture.job('ncm');
      final audio = MusicJob(
        id: 'audio',
        inputPath: 'a.mp3',
        originalName: 'a.mp3',
        size: 1,
        isNcm: false,
        sourceFormat: 'mp3',
        tags: MusicTags(title: 'a'),
      );
      c.jobs.addAll([ncm, audio]);
      c.settings.tagsOnly = true;
      c.settings.format = OutputFormat.flac;
      await c.start();
      expect(e.calls, ['audio']);
      expect(
        c.settings.tagsOnly,
        isFalse,
        reason: 'remaining NCM automatically returns to conversion',
      );
      expect(ncm.status, JobStatus.ready);
    },
  );
  test('crop geometry stays bounded at all corners and zooms', () {
    for (final size in [const Size(1200, 600), const Size(600, 1200)]) {
      for (final zoom in [1.0, 4.0]) {
        for (final x in [0.0, 1.0]) {
          for (final y in [0.0, 1.0]) {
            final rect = coverCropRect(size, zoom, x, y);
            expect(rect.width, rect.height);
            expect((Offset.zero & size).contains(rect.topLeft), isTrue);
            expect(
              rect.right <= size.width && rect.bottom <= size.height,
              isTrue,
            );
          }
        }
      }
    }
  });
  test('old cover recipes remain compatible; new typography round-trips', () {
    const r = CoverRecipe(
      seed: 42,
      title: 'Hello',
      font: 2,
      alignment: 1,
      textScale: 1.2,
      textOffset: -20,
    );
    expect(CoverRecipe.fromJson(r.toJson()).toJson(), r.toJson());
    final old = r.toJson()
      ..remove('font')
      ..remove('alignment')
      ..remove('textScale')
      ..remove('textOffset');
    expect(CoverRecipe.fromJson(old).textScale, 1);
  });
  test(
    'update versions compare numerically; feed/download verify SHA and clean corruption',
    () async {
      expect(compareVersions('1.10.0', '1.2.0'), greaterThan(0));
      final dir = await Directory.systemTemp.createTemp('astra-update-');
      addTearDown(() => dir.delete(recursive: true));
      final bytes = utf8.encode('fixture installer');
      final hash = sha256.convert(bytes).toString();
      final updates = AppUpdates(
        client: MockClient(
          (request) async => request.url.path == '/feed'
              ? http.Response(
                  jsonEncode({
                    'version': '1.3.0',
                    'notes': 'new',
                    'assets': {
                      'windows': {
                        'url': 'https://example.test/setup.exe',
                        'sha256': hash,
                      },
                    },
                  }),
                  200,
                )
              : http.Response.bytes(bytes, 200),
        ),
      );
      addTearDown(updates.close);
      final release = await updates.check(
        'https://example.test/feed',
        'windows',
      );
      final file = await updates.download(release, dir, 'exe', (_) {});
      expect(await file.readAsBytes(), bytes);
      final bad = AppRelease('1.4.0', '', release.url, '0' * 64);
      await expectLater(
        updates.download(bad, dir, 'exe', (_) {}),
        throwsFormatException,
      );
      expect(
        await File('${dir.path}/updates/AstraNCM-1.4.0.exe.part').exists(),
        isFalse,
      );
      await expectLater(
        updates.check('http://example.test/feed', 'windows'),
        throwsFormatException,
      );
    },
  );
}
