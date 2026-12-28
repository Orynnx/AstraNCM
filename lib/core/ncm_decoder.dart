import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';
import '../models.dart';

class NcmHeader {
  final Uint8List keyStream;
  final int audioOffset;
  final int audioLength;
  final String format;
  final MusicTags tags;
  final Uint8List? cover;
  final List<String> warnings;
  NcmHeader(
    this.keyStream,
    this.audioOffset,
    this.audioLength,
    this.format,
    this.tags,
    this.cover,
    this.warnings,
  );
}

/// Local, bounded-memory NCM container reader. Never modifies the source file.
class NcmDecoder {
  static final _coreKey = Uint8List.fromList(utf8.encode('hzHRAmso5kInbaxW'));
  static final _metaKey = Uint8List.fromList(utf8.encode('#14ljk_!\\]&0U<\'('));

  static Uint8List _decrypt(Uint8List bytes, Uint8List key) {
    if (bytes.isEmpty || bytes.length % 16 != 0) {
      throw const FormatException('NCM 加密块长度不正确');
    }
    final cipher = ECBBlockCipher(AESEngine())..init(false, KeyParameter(key));
    final result = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i += 16) {
      cipher.processBlock(bytes, i, result, i);
    }
    final padding = result.last;
    if (padding < 1 ||
        padding > 16 ||
        result.skip(result.length - padding).any((b) => b != padding)) {
      throw const FormatException('NCM 加密数据已损坏');
    }
    return result.sublist(0, result.length - padding);
  }

  static Future<NcmHeader> inspect(String path) async {
    final file = await File(path).open();
    try {
      final length = await file.length();
      Future<Uint8List> read(int n, {int cap = 32 * 1024 * 1024}) async {
        if (n < 0 || n > cap || await file.position() + n > length) {
          throw const FormatException('NCM 字段越界或文件被截断');
        }
        final bytes = await file.read(n);
        if (bytes.length != n) throw const FormatException('NCM 文件读取不完整');
        return bytes;
      }

      Future<int> u32() async =>
          ByteData.sublistView(await read(4)).getUint32(0, Endian.little);
      if (ascii.decode(await read(8), allowInvalid: true) != 'CTENFDAM') {
        throw const FormatException('这不是有效的 NCM 文件');
      }
      await read(2);
      final keyBlock = await read(await u32(), cap: 65536);
      final plain = _decrypt(
        Uint8List.fromList(keyBlock.map((b) => b ^ 0x64).toList()),
        _coreKey,
      );
      const prefix = 'neteasecloudmusic';
      if (plain.length <= prefix.length ||
          ascii.decode(plain.sublist(0, prefix.length), allowInvalid: true) !=
              prefix) {
        throw const FormatException('NCM 音频密钥无效');
      }
      final key = plain.sublist(prefix.length);
      final box = Uint8List.fromList(List.generate(256, (i) => i));
      var last = 0;
      for (var i = 0; i < 256; i++) {
        final c = box[i];
        last = (c + last + key[i % key.length]) & 255;
        box[i] = box[last];
        box[last] = c;
      }
      final stream = Uint8List(256);
      for (var i = 0; i < 256; i++) {
        final j = (i + 1) & 255;
        stream[i] = box[(box[j] + box[(box[j] + j) & 255]) & 255];
      }
      final warnings = <String>[];
      var tags = MusicTags();
      String? declaredFormat;
      final metaLength = await u32();
      final encryptedMeta = await read(metaLength, cap: 8 * 1024 * 1024);
      if (metaLength > 0) {
        try {
          final text = ascii.decode(
            encryptedMeta.map((b) => b ^ 0x63).toList(),
          );
          const metaPrefix = "163 key(Don't modify):";
          if (!text.startsWith(metaPrefix)) {
            throw const FormatException('元数据前缀');
          }
          final decoded = utf8.decode(
            _decrypt(base64Decode(text.substring(metaPrefix.length)), _metaKey),
          );
          final colon = decoded.indexOf(':');
          if (colon < 0) throw const FormatException('元数据类型');
          final kind = decoded.substring(0, colon);
          var meta =
              jsonDecode(decoded.substring(colon + 1)) as Map<String, dynamic>;
          if (kind == 'dj') {
            meta = Map<String, dynamic>.from(meta['mainMusic'] as Map);
          } else if (kind != 'music') {
            throw const FormatException('元数据类型');
          }
          tags = MusicTags(
            title: meta['musicName']?.toString() ?? '',
            artist: (meta['artist'] is List)
                ? (meta['artist'] as List)
                      .whereType<List>()
                      .where((a) => a.isNotEmpty)
                      .map((a) => a.first.toString())
                      .join(' / ')
                : '',
            album: meta['album']?.toString() ?? '',
            track: meta['trackNumber']?.toString() ?? '',
            disc: meta['disc']?.toString() ?? '',
          );
          declaredFormat = meta['format']?.toString().toLowerCase();
        } catch (_) {
          warnings.add('内嵌标签损坏，已从文件名生成可编辑标签');
        }
      }
      await read(4); // CRC field: not a checksum of the decoded audio stream.
      await read(1);
      final allocated = await u32();
      final imageLength = await u32();
      if (allocated < imageLength ||
          allocated > 32 * 1024 * 1024 ||
          await file.position() + allocated >= length) {
        throw const FormatException('NCM 封面区长度无效');
      }
      final image = await read(imageLength);
      await file.setPosition(await file.position() + allocated - imageLength);
      final offset = await file.position();
      final sample = await read((length - offset).clamp(0, 16));
      for (var i = 0; i < sample.length; i++) {
        sample[i] ^= stream[i];
      }
      var id3Flac = false;
      if (sample.length >= 10 &&
          ascii.decode(sample.sublist(0, 3), allowInvalid: true) == 'ID3') {
        final tagLength =
            (sample[6] & 127) << 21 |
            (sample[7] & 127) << 14 |
            (sample[8] & 127) << 7 |
            (sample[9] & 127);
        final skip = 10 + tagLength + ((sample[5] & 16) != 0 ? 10 : 0);
        if (skip + 4 > length - offset || tagLength > 32 * 1024 * 1024) {
          throw const FormatException('内嵌 ID3 标签长度无效');
        }
        await file.setPosition(offset + skip);
        final next = await read(4);
        for (var i = 0; i < 4; i++) {
          next[i] ^= stream[(skip + i) & 255];
        }
        id3Flac = ascii.decode(next, allowInvalid: true) == 'fLaC';
      }
      final String format;
      if (id3Flac ||
          sample.length >= 4 &&
              ascii.decode(sample.sublist(0, 4), allowInvalid: true) ==
                  'fLaC') {
        format = 'flac';
      } else if (sample.length >= 3 &&
          (ascii.decode(sample.sublist(0, 3), allowInvalid: true) == 'ID3' ||
              (sample[0] == 255 &&
                  (sample[1] & 0xe0) == 0xe0 &&
                  (sample[1] & 6) != 0))) {
        format = 'mp3';
      } else {
        throw const FormatException('解密后的音频不是受支持的 MP3 / FLAC');
      }
      if (declaredFormat != null && declaredFormat != format) {
        warnings.add('文件内声明的格式不匹配，已按实际音频识别为 ${format.toUpperCase()}');
      }
      final isJpeg = image.length > 3 && image[0] == 255 && image[1] == 216;
      final isPng =
          image.length > 8 &&
          image[0] == 137 &&
          image[1] == 80 &&
          image[2] == 78 &&
          image[3] == 71;
      if (image.isNotEmpty && !isJpeg && !isPng) {
        warnings.add('内嵌封面格式无效，可重新添加封面');
      }
      return NcmHeader(
        stream,
        offset,
        length - offset,
        format,
        tags,
        isJpeg || isPng ? image : null,
        warnings,
      );
    } finally {
      await file.close();
    }
  }

  static Future<void> decode(
    String source,
    String destination, {
    void Function(double)? onProgress,
    int chunkSize = 256 * 1024,
  }) async {
    if (chunkSize < 1 || chunkSize > 1024 * 1024) {
      throw ArgumentError.value(chunkSize, 'chunkSize');
    }
    if (await File(destination).exists()) {
      throw const FileSystemException('目标临时文件已存在');
    }
    final header = await inspect(source);
    final input = await File(source).open();
    final output = await File(destination).open(mode: FileMode.write);
    var success = false;
    try {
      await input.setPosition(header.audioOffset);
      var position = 0;
      while (position < header.audioLength) {
        final bytes = await input.read(
          (header.audioLength - position).clamp(0, chunkSize),
        );
        if (bytes.isEmpty) throw const FormatException('音频数据被截断');
        for (var i = 0; i < bytes.length; i++) {
          bytes[i] ^= header.keyStream[(position + i) & 255];
        }
        await output.writeFrom(bytes);
        position += bytes.length;
        onProgress?.call(position / header.audioLength);
      }
      await output.flush();
      success = true;
    } finally {
      await input.close();
      await output.close();
      if (!success && await File(destination).exists()) {
        await File(destination).delete();
      }
    }
  }
}
