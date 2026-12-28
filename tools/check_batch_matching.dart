import 'dart:convert';
import 'dart:io';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/batch_matching.dart';
Future<void> main() async {
  final rows=<Map<String,dynamic>>[];
  for (final spec in [('Yellow','Coldplay','Parachutes'),('Hello','Adele','25'),('晴天','周杰伦','叶惠美')]) {
    final job=MusicJob(id:spec.$1,inputPath:'fixture',originalName:'fixture.mp3',size:1,isNcm:false,sourceFormat:'mp3',tags:MusicTags(title:spec.$1,artist:spec.$2,album:spec.$3));
    final row=MatchRow(job); await BatchMatcher().search(row,lyrics:true);
    rows.add({'query':'${spec.$1} ${spec.$2}','tagsCount':row.tags.length,'lyricsCount':row.lyrics.length,'chosenTags':row.chosenTags?.tags.toJson(),'chosenLyricsTitle':row.chosenLyrics?.tags.title,'lyricsLength':row.chosenLyrics?.tags.lyrics.length,'error':row.error,'reviewRequired':row.ambiguous});
  }
  final json=const JsonEncoder.withIndent('  ').convert(rows);
  await File('artifacts/v1.2-live-matching.json').writeAsString(json); stdout.writeln(json);
}
