import '../models.dart';
import 'metadata_search.dart';

String normalizeMatch(String value) => value.toLowerCase().replaceAll(
  RegExp(r'[\s\p{P}\p{S}]', unicode: true),
  '',
);

/// Conservative ranking, not a probability. Versions must retain their names.
double matchScore(MusicJob job, MetadataCandidate candidate) {
  final title = normalizeMatch(job.tags.title);
  final artist = normalizeMatch(job.tags.artist);
  if (title.isEmpty || title != normalizeMatch(candidate.tags.title)) return 0;
  var score = .55;
  if (artist.isNotEmpty && artist == normalizeMatch(candidate.tags.artist)) {
    score += .30;
  }
  final album = normalizeMatch(job.tags.album);
  if (album.isNotEmpty && album == normalizeMatch(candidate.tags.album)) {
    score += .08;
  }
  if (job.duration > 0 && candidate.duration > 0) {
    final delta = (job.duration - candidate.duration).abs();
    if (delta <= 3) score += .07;
    if (delta > 10) score -= .30;
  }
  return score;
}

class MatchRow {
  final MusicJob job;
  List<MetadataCandidate> tags = [], lyrics = [];
  MetadataCandidate? chosenTags, chosenLyrics;
  String? error;
  bool include = false, searched = false;
  MatchRow(this.job);
  bool get ambiguous => searched && chosenTags == null && tags.isNotEmpty;
}

class BatchMatcher {
  final MetadataSearch service;
  bool cancelled = false;
  BatchMatcher({MetadataSearch? service})
    : service = service ?? MetadataSearch();

  MetadataCandidate? reliable(MusicJob job, List<MetadataCandidate> items) {
    final unique = <String, MetadataCandidate>{};
    for (final item in items) {
      final key =
          '${normalizeMatch(item.tags.title)}|${normalizeMatch(item.tags.artist)}|${normalizeMatch(item.tags.album)}|${item.duration.round()}|${item.tags.track}|${item.tags.disc}';
      final old = unique[key];
      if (old == null ||
          (item.tags.lyrics.startsWith('[') &&
              !old.tags.lyrics.startsWith('['))) {
        unique[key] = item;
      }
    }
    final sorted = unique.values.toList()
      ..sort((a, b) => matchScore(job, b).compareTo(matchScore(job, a)));
    if (sorted.isEmpty || matchScore(job, sorted.first) < .85) return null;
    if (sorted.length > 1 &&
        matchScore(job, sorted.first) - matchScore(job, sorted[1]) < .05) {
      return null;
    }
    return sorted.first;
  }

  Future<void> search(
    MatchRow row, {
    required bool lyrics,
    String? queryOverride,
  }) async {
    row.error = null;
    final query =
        (queryOverride ?? '${row.job.tags.title} ${row.job.tags.artist}')
            .trim();
    if (query.isEmpty) {
      row.error = '缺少歌名，请先从文件名提取或填写';
      return;
    }
    try {
      final tags = await service.search(query, lyrics: false);
      if (cancelled) return;
      row.tags = tags;
      row.chosenTags = reliable(row.job, tags);
    } catch (e) {
      row.error = '标签搜索失败，可重试：$e';
    }
    if (cancelled) return;
    if (lyrics) {
      try {
        row.lyrics = await service.search(query, lyrics: true);
        if (cancelled) return;
        row.chosenLyrics = reliable(row.job, row.lyrics);
      } catch (e) {
        row.error = '${row.error == null ? '' : '${row.error}\n'}歌词搜索失败，可重试：$e';
      }
    }
    row.include = row.chosenTags != null || row.chosenLyrics != null;
    row.searched = !cancelled;
  }
}
