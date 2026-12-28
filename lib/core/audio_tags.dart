import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../models.dart';

Uint8List _u32(int n, [Endian endian = Endian.big]) =>
    (ByteData(4)..setUint32(0, n, endian)).buffer.asUint8List();
int _synch(List<int> b) => b.fold(0, (v, n) => (v << 7) | (n & 127));

/// Writes the standard USLT frame missing from FFmpeg 8.1's ID3 writer.
/// Only operates on our staged v2.3 output; audio bytes are streamed unchanged.
Future<void> writeMp3Lyrics(String path, String lyrics) async {
  final file = File(path);
  final input = await file.open();
  final temp = File('$path.tags');
  IOSink? sink;
  try {
    final h = await input.read(10);
    if (h.length != 10 ||
        ascii.decode(h.sublist(0, 3)) != 'ID3' ||
        h[3] != 3 ||
        h[5] != 0) {
      throw const FormatException('输出 ID3 标签版本无效');
    }
    final length = _synch(h.sublist(6, 10));
    if (length > 32 * 1024 * 1024) throw const FormatException('ID3 标签过大');
    final old = await input.read(length);
    if (old.length != length) throw const FormatException('ID3 标签被截断');
    final frames = BytesBuilder();
    var pos = 0;
    while (pos + 10 <= old.length && old[pos] != 0) {
      final id = ascii.decode(old.sublist(pos, pos + 4));
      final size = ByteData.sublistView(old, pos + 4, pos + 8).getUint32(0);
      if (size > old.length - pos - 10) throw const FormatException('ID3 帧被截断');
      // FFmpeg maps lyrics to TXXX:USLT. Its descriptor can be UTF-8/UTF-16.
      final raw = old.sublist(pos + 10, pos + 10 + size);
      var end = 1;
      if (raw.isNotEmpty && (raw[0] == 1 || raw[0] == 2)) {
        while (end + 1 < raw.length && (raw[end] | raw[end + 1]) != 0) {
          end += 2;
        }
      } else {
        while (end < raw.length && raw[end] != 0) {
          end++;
        }
      }
      final descriptor = raw.isEmpty
          ? ''
          : String.fromCharCodes(
              raw
                  .sublist(1, end.clamp(1, raw.length))
                  .where((b) => b != 0 && b < 254),
            ).toLowerCase();
      final fakeLyrics =
          id == 'TXXX' &&
          (descriptor == 'uslt' ||
              descriptor == 'lyrics' ||
              descriptor.startsWith('lyrics-'));
      if (id != 'USLT' && !fakeLyrics) {
        frames.add(old.sublist(pos, pos + 10 + size));
      }
      pos += 10 + size;
    }
    if (lyrics.isNotEmpty) {
      final body = BytesBuilder()
        ..add([1, 101, 110, 103, 255, 254, 0, 0, 255, 254]);
      for (final unit in lyrics.codeUnits) {
        body.add([unit & 255, unit >> 8]);
      }
      body.add([0, 0]);
      final bytes = body.takeBytes();
      frames
        ..add(ascii.encode('USLT'))
        ..add(_u32(bytes.length))
        ..add([0, 0])
        ..add(bytes);
    }
    frames.add(Uint8List(1024));
    final bytes = frames.takeBytes();
    final n = bytes.length;
    sink = temp.openWrite();
    sink.add([
      73,
      68,
      51,
      3,
      0,
      0,
      (n >> 21) & 127,
      (n >> 14) & 127,
      (n >> 7) & 127,
      n & 127,
    ]);
    sink.add(bytes);
    await sink.addStream(file.openRead(10 + length));
    await sink.close();
    sink = null;
    await input.close();
    await temp.rename(path);
  } catch (_) {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      await input.close();
    } catch (_) {}
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {}
    rethrow;
  }
}

class FlacBlock {
  final int type;
  final Uint8List data;
  FlacBlock(this.type, this.data);
}

class FlacHeader {
  final List<FlacBlock> blocks;
  final int audioOffset;
  FlacHeader(this.blocks, this.audioOffset);
  Uint8List get streamInfo => blocks.firstWhere((b) => b.type == 0).data;
  int get bits => ((streamInfo[12] & 1) << 4 | (streamInfo[13] >> 4)) + 1;
  String get md5 => streamInfo
      .sublist(18, 34)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  static Future<FlacHeader> read(String path) async {
    final f = await File(path).open();
    try {
      var magic = await f.read(4);
      if (magic.length == 4 &&
          ascii.decode(magic.sublist(0, 3), allowInvalid: true) == 'ID3') {
        await f.setPosition(0);
        final id3 = await f.read(10);
        if (id3.length != 10) throw const FormatException('FLAC 头被截断');
        await f.setPosition(
          10 + _synch(id3.sublist(6)) + ((id3[5] & 16) != 0 ? 10 : 0),
        );
        magic = await f.read(4);
      }
      if (ascii.decode(magic, allowInvalid: true) != 'fLaC') {
        throw const FormatException('FLAC 头无效');
      }
      final blocks = <FlacBlock>[];
      var total = 0;
      while (true) {
        final h = await f.read(4);
        if (h.length != 4) throw const FormatException('FLAC 标签被截断');
        final length = h[1] << 16 | h[2] << 8 | h[3];
        total += length + 4;
        if (total > 64 * 1024 * 1024) throw const FormatException('FLAC 标签过大');
        final b = await f.read(length);
        if (b.length != length) throw const FormatException('FLAC 标签被截断');
        blocks.add(FlacBlock(h[0] & 127, b));
        if (h[0] & 128 != 0) break;
      }
      if (blocks.isEmpty ||
          blocks.first.type != 0 ||
          blocks.first.data.length != 34) {
        throw const FormatException('FLAC STREAMINFO 无效');
      }
      return FlacHeader(blocks, await f.position());
    } finally {
      await f.close();
    }
  }
}

/// Preserves seek tables, application/cue blocks, unknown comments and audio frames.
Future<void> writeFlacTags(
  String source,
  String destination,
  MusicTags tags,
  Uint8List? cover,
  int width,
  int height, {
  void Function()? checkCancelled,
  bool removeCover = false,
  Set<String> cleared = const {},
}) async {
  if (p.equals(
    p.normalize(p.absolute(source)),
    p.normalize(p.absolute(destination)),
  )) {
    throw const FileSystemException('源文件与目标不能相同');
  }
  final header = await FlacHeader.read(source);
  final comments = <String>[];
  const aliases = {
    'TITLE': 'title',
    'ARTIST': 'artist',
    'ALBUM': 'album',
    'ALBUMARTIST': 'album_artist',
    'ALBUM_ARTIST': 'album_artist',
    'ALBUM ARTIST': 'album_artist',
    'DATE': 'date',
    'YEAR': 'date',
    'TRACK': 'track',
    'TRACKNUMBER': 'track',
    'DISC': 'disc',
    'DISCNUMBER': 'disc',
    'GENRE': 'genre',
    'LYRICS': 'lyrics',
    'UNSYNCEDLYRICS': 'lyrics',
    'UNSYNCED LYRICS': 'lyrics',
  };
  final updated = tags.toJson();
  final managed = aliases.entries
      .where(
        (e) => (updated[e.value] ?? '').isNotEmpty || cleared.contains(e.value),
      )
      .map((e) => e.key)
      .toSet();
  for (final b in header.blocks.where((b) => b.type == 4)) {
    var pos = 0;
    int n() {
      if (pos + 4 > b.data.length) throw const FormatException('FLAC 注释被截断');
      final value = ByteData.sublistView(
        b.data,
        pos,
        pos + 4,
      ).getUint32(0, Endian.little);
      pos += 4;
      return value;
    }

    String s() {
      final length = n();
      if (pos + length > b.data.length) {
        throw const FormatException('FLAC 注释被截断');
      }
      final value = utf8.decode(
        b.data.sublist(pos, pos + length),
        allowMalformed: true,
      );
      pos += length;
      return value;
    }

    s();
    final count = n();
    if (count > 100000) throw const FormatException('FLAC 注释数量异常');
    for (var i = 0; i < count; i++) {
      final text = s();
      if (!managed.contains(text.split('=').first.toUpperCase())) {
        comments.add(text);
      }
    }
  }
  for (final entry in tags.toJson().entries.where((e) => e.value.isNotEmpty)) {
    final key = switch (entry.key) {
      'album_artist' => 'ALBUMARTIST',
      'track' => 'TRACKNUMBER',
      'disc' => 'DISCNUMBER',
      _ => entry.key.toUpperCase(),
    };
    comments.add('$key=${entry.value}');
  }
  final comment = BytesBuilder();
  void string(BytesBuilder out, String value, [Endian endian = Endian.little]) {
    final data = utf8.encode(value);
    out
      ..add(_u32(data.length, endian))
      ..add(data);
  }

  string(comment, 'AstraNCM 1.0');
  comment.add(_u32(comments.length, Endian.little));
  for (final text in comments) {
    string(comment, text);
  }
  final blocks =
      header.blocks
          .where(
            (b) =>
                b.type != 1 &&
                b.type != 4 &&
                !(b.type == 6 &&
                    (removeCover ||
                        cover != null &&
                            b.data.length >= 4 &&
                            [0, 3].contains(
                              ByteData.sublistView(b.data, 0, 4).getUint32(0),
                            ))),
          )
          .toList()
        ..add(FlacBlock(4, comment.takeBytes()));
  if (cover != null) {
    final picture = BytesBuilder()..add(_u32(3));
    string(picture, cover[0] == 137 ? 'image/png' : 'image/jpeg', Endian.big);
    string(picture, '', Endian.big);
    picture
      ..add(_u32(width))
      ..add(_u32(height))
      ..add(_u32(24))
      ..add(_u32(0))
      ..add(_u32(cover.length))
      ..add(cover);
    blocks.add(FlacBlock(6, picture.takeBytes()));
  }
  blocks.add(FlacBlock(1, Uint8List(1024)));
  final sink = File(destination).openWrite();
  try {
    sink.add(ascii.encode('fLaC'));
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      final n = b.data.length;
      if (n > 0xffffff) throw const FormatException('FLAC 单个标签超过 16 MB');
      sink.add([
        b.type | (i == blocks.length - 1 ? 128 : 0),
        n >> 16,
        (n >> 8) & 255,
        n & 255,
      ]);
      sink.add(b.data);
    }
    await for (final chunk in File(source).openRead(header.audioOffset)) {
      checkCancelled?.call();
      sink.add(chunk);
      await sink.flush();
    }
  } finally {
    await sink.close();
  }
}
