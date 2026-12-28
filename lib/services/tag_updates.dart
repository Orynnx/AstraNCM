import '../models.dart';

/// A catalog may omit fields. Only explicit, non-empty selections are applied.
MusicTags mergeTagFields(
  MusicTags current,
  MusicTags incoming,
  Set<String> selectedFields,
) {
  final values = current.toJson();
  for (final entry in incoming.toJson().entries) {
    if (selectedFields.contains(entry.key) && entry.value.trim().isNotEmpty) {
      values[entry.key] = entry.value;
    }
  }
  return MusicTags.fromJson(values);
}

const tagFieldLabels = <String, String>{
  'title': '歌曲名称',
  'artist': '歌手',
  'album': '专辑',
  'album_artist': '专辑歌手',
  'date': '年份',
  'track': '曲号',
  'disc': '碟号',
  'genre': '流派',
  'lyrics': '歌词',
};
