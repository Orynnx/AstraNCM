import 'dart:convert';

enum OutputFormat {
  original('原始音质', '保留原来的 MP3 / FLAC，不重新编码', ''),
  mp3('MP3', '兼容大多数设备', 'mp3'),
  flac('FLAC', '无损编码；不会提升原文件音质', 'flac'),
  m4a('AAC / M4A', '更小体积，适合移动设备', 'm4a'),
  wav('WAV', '未压缩音频，适合后期制作', 'wav');

  const OutputFormat(this.label, this.description, this.extension);
  final String label;
  final String description;
  final String extension;
}

enum JobStatus { ready, working, complete, failed, cancelled }

class MusicTags {
  String title;
  String artist;
  String album;
  String albumArtist;
  String year;
  String track;
  String disc;
  String genre;
  String lyrics;
  MusicTags({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.albumArtist = '',
    this.year = '',
    this.track = '',
    this.disc = '',
    this.genre = '',
    this.lyrics = '',
  });
  Map<String, String> toJson() => {
    'title': title,
    'artist': artist,
    'album': album,
    'album_artist': albumArtist,
    'date': year,
    'track': track,
    'disc': disc,
    'genre': genre,
    'lyrics': lyrics,
  };
  factory MusicTags.fromJson(Map<String, dynamic> json) {
    String s(String k) => json[k]?.toString() ?? '';
    return MusicTags(
      title: s('title'),
      artist: s('artist'),
      album: s('album'),
      albumArtist: s('album_artist').isEmpty
          ? s('albumartist')
          : s('album_artist'),
      year: s('date'),
      track: s('track').isEmpty ? s('tracknumber') : s('track'),
      disc: s('disc').isEmpty ? s('discnumber') : s('disc'),
      genre: s('genre'),
      lyrics: s('lyrics'),
    );
  }
  MusicTags copy() => MusicTags.fromJson(toJson());
  void inferFromFilename(String filename) {
    final stem = filename.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final separator = stem.indexOf(' - ');
    if (separator > 0) {
      if (artist.isEmpty) artist = stem.substring(0, separator).trim();
      if (title.isEmpty) title = stem.substring(separator + 3).trim();
    } else if (title.isEmpty) {
      title = stem;
    }
  }
}

class MusicJob {
  final String id;
  final String inputPath;
  final String originalName;
  final int size;
  final bool isNcm;
  String sourceFormat;
  double duration;
  MusicTags tags;
  String? coverPath;
  bool coverRemoved;
  Set<String> clearedTags;
  List<String> warnings;
  JobStatus status;
  bool selected;
  bool reading;
  bool importError;
  double progress = 0;
  String stage = '';
  String? error;
  String? output;
  MusicJob({
    required this.id,
    required this.inputPath,
    required this.originalName,
    required this.size,
    required this.isNcm,
    required this.sourceFormat,
    required this.tags,
    this.duration = 0,
    this.coverPath,
    this.coverRemoved = false,
    Set<String>? clearedTags,
    this.warnings = const [],
    this.selected = true,
    this.status = JobStatus.ready,
    this.reading = false,
    this.importError = false,
    this.error,
    this.output,
  }) : clearedTags = clearedTags ?? {};
  Map<String, dynamic> toJson() => {
    'id': id,
    'inputPath': inputPath,
    'originalName': originalName,
    'size': size,
    'isNcm': isNcm,
    'sourceFormat': sourceFormat,
    'duration': duration,
    'tags': tags.toJson(),
    'coverPath': coverPath,
    'coverRemoved': coverRemoved,
    'clearedTags': clearedTags.toList(),
    'warnings': warnings,
    'selected': selected,
    'status': status.name,
    'reading': reading,
    'importError': importError,
    'error': error,
    'output': output,
  };
  factory MusicJob.fromJson(Map<String, dynamic> j) {
    final interruptedRead = j['reading'] == true;
    final importError = interruptedRead || j['importError'] == true;
    final savedStatus = JobStatus.values.firstWhere(
      (status) => status.name == j['status'],
      orElse: () => JobStatus.ready,
    );
    return MusicJob(
      id: j['id'],
      inputPath: j['inputPath'],
      originalName: j['originalName'],
      size: j['size'],
      isNcm: j['isNcm'],
      sourceFormat: j['sourceFormat'],
      duration: (j['duration'] as num?)?.toDouble() ?? 0,
      tags: MusicTags.fromJson(Map<String, dynamic>.from(j['tags'])),
      coverPath: j['coverPath'],
      coverRemoved: j['coverRemoved'] ?? false,
      clearedTags: Set<String>.from(j['clearedTags'] ?? []),
      warnings: List<String>.from(j['warnings'] ?? []),
      selected: j['selected'] ?? true,
      status: importError
          ? JobStatus.failed
          : savedStatus == JobStatus.working
          ? JobStatus.ready
          : savedStatus,
      importError: importError,
      error: interruptedRead ? '上次读取被中断，请重新添加' : j['error'],
      output: j['output'],
    );
  }
}

class RemovedQueueEntry {
  final int index;
  final MusicJob job;
  const RemovedQueueEntry(this.index, this.job);
}

class ImportFailure {
  final String filename;
  final String message;
  const ImportFailure({required this.filename, required this.message});
}

/// Reversible removal of queue references; source and output files are untouched.
class QueueRemoval {
  final List<RemovedQueueEntry> entries;
  final String? activeId;
  QueueRemoval({required List<RemovedQueueEntry> entries, this.activeId})
    : entries = List.unmodifiable(entries);
  int get count => entries.length;
}

class ExportRecord {
  final String title;
  final String artist;
  final String location;
  final String format;
  final int bytes;
  final DateTime date;
  final List<String> warnings;
  final String? _displayLabel;

  /// A readable location for the UI; [location] remains the URI/path to open.
  String get displayLabel =>
      friendlyLocationLabel(_displayLabel ?? location, fallback: 'Android 文件');
  ExportRecord({
    required this.title,
    required this.artist,
    required this.location,
    required this.format,
    required this.bytes,
    required this.date,
    this.warnings = const [],
    this._displayLabel,
  });
  ExportRecord withDisplayLabel(String label) => ExportRecord(
    title: title,
    artist: artist,
    location: location,
    format: format,
    bytes: bytes,
    date: date,
    warnings: warnings,
    displayLabel: label,
  );
  Map<String, dynamic> toJson() => {
    'title': title,
    'artist': artist,
    'location': location,
    'format': format,
    'bytes': bytes,
    'date': date.toIso8601String(),
    'warnings': warnings,
    'displayLabel': _displayLabel,
  };
  factory ExportRecord.fromJson(Map<String, dynamic> j) => ExportRecord(
    title: j['title'],
    artist: j['artist'],
    location: j['location'],
    format: j['format'],
    bytes: j['bytes'],
    date: DateTime.parse(j['date']),
    warnings: List<String>.from(j['warnings'] ?? []),
    displayLabel: j['displayLabel'],
  );
}

/// A finished run, kept independently of mutable queue rows and their selection.
class BatchResult {
  final int total;
  final int completed;
  final int failed;
  final int cancelled;
  final int unprocessed;
  final bool stopped;
  final List<ExportRecord> exports;

  BatchResult({
    required this.total,
    required this.completed,
    required this.failed,
    required this.cancelled,
    required this.unprocessed,
    required this.stopped,
    required List<ExportRecord> exports,
  }) : assert(total == completed + failed + cancelled + unprocessed),
       exports = List.unmodifiable(exports);

  int get requested => total;
  int get processed => completed + failed + cancelled;
  bool get allSucceeded => total > 0 && completed == total;
}

class AppSettings {
  bool tagsOnly = false;
  String updateFeed = '';
  OutputFormat format = OutputFormat.original;
  int bitrate = 320;
  bool exportLyrics = true;
  bool artistInFilename = true;
  bool editHintDismissed = false;
  String theme = 'system';
  String? outputDirectory;
  String? outputLabel;
  String get outputDisplayLabel => friendlyLocationLabel(
    outputLabel ?? outputDirectory ?? '',
    fallback: '下载 / AstraNCM',
  );
  Map<String, dynamic> toJson() => {
    'tagsOnly': tagsOnly,
    'updateFeed': updateFeed,
    'format': format.name,
    'bitrate': bitrate,
    'exportLyrics': exportLyrics,
    'artistInFilename': artistInFilename,
    'editHintDismissed': editHintDismissed,
    'theme': theme,
    'outputDirectory': outputDirectory,
    'outputLabel': outputLabel,
  };
  void restore(Map<String, dynamic> j) {
    tagsOnly = j['tagsOnly'] == true;
    updateFeed = j['updateFeed']?.toString() ?? '';
    format = OutputFormat.values.firstWhere(
      (f) => f.name == j['format'],
      orElse: () => OutputFormat.original,
    );
    bitrate = [128, 192, 256, 320].contains(j['bitrate']) ? j['bitrate'] : 320;
    exportLyrics = j['exportLyrics'] ?? true;
    artistInFilename = j['artistInFilename'] ?? true;
    editHintDismissed = j['editHintDismissed'] ?? false;
    theme = j['theme'] ?? 'system';
    outputDirectory = j['outputDirectory'];
    outputLabel = j['outputLabel'];
  }

  AppSettings copy() =>
      AppSettings()..restore(jsonDecode(jsonEncode(toJson())));
}

String friendlyLocationLabel(
  String location, {
  String fallback = 'Android 文件',
}) {
  if (location.trim().isEmpty) return fallback;
  var label = location;
  if (location.startsWith('content:')) {
    final uri = Uri.tryParse(location);
    if (uri == null) return fallback;
    final segments = uri.pathSegments;
    final marker = segments.lastIndexOf('document');
    final tree = segments.lastIndexOf('tree');
    final index = marker >= 0 ? marker : tree;
    if (index < 0 || index + 1 >= segments.length) return fallback;
    label = segments[index + 1];
    // Opaque provider IDs are not meaningful folder names.
    if (!label.startsWith('primary:') &&
        !RegExp(r'^[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}:').hasMatch(label)) {
      return fallback;
    }
  }
  if (label.startsWith('primary:')) {
    final path = label.substring('primary:'.length);
    return path.isEmpty ? '内部存储' : '内部存储 / ${path.replaceAll('/', ' / ')}';
  }
  if (RegExp(r'^[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}:').hasMatch(label)) {
    final path = label.substring(label.indexOf(':') + 1);
    return path.isEmpty ? '外部存储' : '外部存储 / ${path.replaceAll('/', ' / ')}';
  }
  return label;
}

String formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}

String safeFilename(String value) {
  var name = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (name.isEmpty || name == '.' || name == '..') name = '未命名';
  if (RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)',
    caseSensitive: false,
  ).hasMatch(name)) {
    name = '_$name';
  }
  return String.fromCharCodes(name.runes.take(100));
}
