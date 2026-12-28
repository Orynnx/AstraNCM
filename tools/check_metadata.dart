import 'dart:io';
import 'dart:convert';
import 'package:astra_ncm/services/metadata_search.dart';

Future<void> main() async {
  final provider = MetadataSearch();
  final report = <String, dynamic>{};
  for (final lyrics in [false, true]) {
    try {
      final results = await provider.search('Coldplay Yellow', lyrics: lyrics);
      report[lyrics ? 'lyrics' : 'metadata'] = {'count': results.length, 'title': results.firstOrNull?.tags.title, 'lyricsLength': results.firstOrNull?.tags.lyrics.length};
      if (!lyrics && results.isNotEmpty && results.first.artworkUrl != null) {
        await provider.downloadArtwork(results.first.artworkUrl!, 'artifacts/network-cover.jpg');
        report['coverBytes'] = await File('artifacts/network-cover.jpg').length();
      }
    } catch (e) { report[lyrics ? 'lyrics' : 'metadata'] = {'error': e.toString()}; }
  }
  await File('artifacts/network-report.json').writeAsString(jsonEncode(report));
  stdout.writeln(jsonEncode(report));
}
