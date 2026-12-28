import 'package:path/path.dart' as p;
import '../models.dart';

Map<String, String> extractFilenameTags(String filename, String pattern) {
  var stem = p.basenameWithoutExtension(filename);
  String? track;
  final prefix = RegExp(r'^(\d{1,3})[ ._-]+').firstMatch(stem);
  if (prefix != null) {
    track = int.parse(prefix[1]!).toString();
    stem = stem.substring(prefix.end);
  }
  final parts = stem.split(' - ').map((s) => s.trim()).toList();
  final fields = pattern.split('|');
  if (parts.length != fields.length || parts.any((s) => s.isEmpty)) return {};
  return {
    for (var i = 0; i < fields.length; i++) fields[i]: parts[i],
    'track': ?track,
  };
}

Map<String, Map<String, String>> numberTracks(
  List<MusicJob> jobs,
  int start,
) => {
  for (var i = 0; i < jobs.length; i++) jobs[i].id: {'track': '${start + i}'},
};
