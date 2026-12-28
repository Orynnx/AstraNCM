import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models.dart';

class MetadataCandidate {
  final String source;
  final MusicTags tags;
  final String? artworkUrl;
  final double duration;
  MetadataCandidate(
    this.source,
    this.tags, {
    this.artworkUrl,
    this.duration = 0,
  });
}

class MetadataSearch {
  Future<List<MetadataCandidate>> search(
    String query, {
    required bool lyrics,
  }) async {
    final uri = lyrics
        ? Uri.https('lrclib.net', '/api/search', {'q': query})
        : Uri.https('itunes.apple.com', '/search', {
            'term': query,
            'entity': 'song',
            'limit': '15',
            'country': 'US',
          });
    final response = await http
        .get(
          uri,
          headers: {'User-Agent': 'AstraNCM/1.0 (local music tag editor)'},
        )
        .timeout(const Duration(seconds: 18));
    if (response.statusCode != 200) {
      throw HttpException('服务返回 ${response.statusCode}，请稍后重试');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (lyrics) {
      return (data as List)
          .take(20)
          .map(
            (d) => MetadataCandidate(
              'LRCLIB',
              MusicTags(
                title: d['trackName'] ?? '',
                artist: d['artistName'] ?? '',
                album: d['albumName'] ?? '',
                lyrics: d['syncedLyrics'] ?? d['plainLyrics'] ?? '',
              ),
              duration: (d['duration'] as num?)?.toDouble() ?? 0,
            ),
          )
          .toList();
    }
    return (data['results'] as List)
        .map(
          (d) => MetadataCandidate(
            'Apple Music 目录',
            MusicTags(
              title: d['trackName'] ?? '',
              artist: d['artistName'] ?? '',
              album: d['collectionName'] ?? '',
              albumArtist: d['artistName'] ?? '',
              year: (d['releaseDate'] as String? ?? '').split('-').first,
              genre: d['primaryGenreName'] ?? '',
              track: d['trackNumber']?.toString() ?? '',
              disc: d['discNumber']?.toString() ?? '',
            ),
            artworkUrl: (d['artworkUrl100'] as String?)?.replaceFirst(
              '100x100bb',
              '600x600bb',
            ),
            duration: ((d['trackTimeMillis'] as num?)?.toDouble() ?? 0) / 1000,
          ),
        )
        .toList();
  }

  Future<void> downloadArtwork(String url, String destination) async {
    await File(destination).writeAsBytes(await fetchArtwork(url), flush: true);
  }

  Future<Uint8List> fetchArtwork(String url) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' || !uri.host.endsWith('.mzstatic.com')) {
      throw const FormatException('封面来源不受支持');
    }
    final client = http.Client();
    try {
      final response = await client
          .send(http.Request('GET', uri))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > 12 * 1024 * 1024) {
        throw const FormatException('封面下载失败或尺寸过大');
      }
      final data = <int>[];
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 15),
      )) {
        data.addAll(chunk);
        if (data.length > 12 * 1024 * 1024) {
          throw const FormatException('封面文件过大');
        }
      }
      if (data.length < 8 ||
          !(data[0] == 255 && data[1] == 216 ||
              data[0] == 137 && data[1] == 80)) {
        throw const FormatException('返回的文件不是 JPEG / PNG 封面');
      }
      return Uint8List.fromList(data);
    } finally {
      client.close();
    }
  }
}
