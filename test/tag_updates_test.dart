import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/tag_updates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('catalog omissions and unchecked fields preserve hand-edited tags', () {
    final current = MusicTags(
      title: '手动标题',
      artist: '原歌手',
      album: '收藏版',
      year: '2020',
      disc: '2',
      lyrics: '[00:01.00] 已校对的歌词',
    );
    final incoming = MusicTags(title: '目录标题', artist: '新歌手', album: '');
    final merged = mergeTagFields(current, incoming, {
      'artist',
      'album',
      'date',
      'disc',
    });
    expect(merged.title, '手动标题');
    expect(merged.artist, '新歌手');
    expect(merged.album, '收藏版');
    expect(merged.year, '2020');
    expect(merged.disc, '2');
    expect(merged.lyrics, current.lyrics);
    expect(current.artist, '原歌手');
  });
}
