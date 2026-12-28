import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;
import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/media_information.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../core/ncm_decoder.dart';
import '../core/audio_tags.dart';
import '../core/windows_publish.dart';
import '../models.dart';

class ConversionCancelled implements Exception {
  @override
  String toString() => '已取消';
}

class AudioInfo {
  final String codec;
  final double duration;
  final MusicTags tags;
  final bool hasCover;
  AudioInfo(this.codec, this.duration, this.tags, this.hasCover);
}

void _decodeWorker(List<dynamic> args) async {
  final output = args[2] as SendPort;
  final control = ReceivePort();
  var cancelled = false;
  control.listen((_) => cancelled = true);
  output.send(control.sendPort);
  try {
    await NcmDecoder.decode(
      args[0] as String,
      args[1] as String,
      onProgress: (value) {
        if (cancelled) throw ConversionCancelled();
        output.send(value);
      },
    );
    output.send('done');
  } catch (error) {
    output.send({'error': error.toString()});
  } finally {
    control.close();
  }
}

class AudioEngine {
  static const storage = MethodChannel('app.astra.ncm/storage');
  final Directory workspace;
  bool _cancelled = false;
  int? _sessionId;
  SendPort? _decodeControl;
  AudioEngine(this.workspace);

  Future<void> cancel() async {
    _cancelled = true;
    if (Platform.isAndroid) await storage.invokeMethod('cancelPublish');
    _decodeControl?.send(true);
    final id = _sessionId;
    if (id != null) await FFmpegKit.cancel(id);
  }

  void _checkCancelled() {
    if (_cancelled) throw ConversionCancelled();
  }

  static Future<AudioInfo> probe(String file) async {
    MediaInformation? info;
    if (Platform.isWindows) {
      // The Windows library's console redirection replaces non-ASCII bytes.
      // FFprobe's AVIO output preserves UTF-8; decode that JSON in Dart.
      final dir = await Directory.systemTemp.createTemp('astra_probe_');
      try {
        final report = File(p.join(dir.path, 'probe.json'));
        final session = await FFprobeKit.executeWithArguments([
          '-v',
          'error',
          '-hide_banner',
          '-of',
          'json',
          '-show_format',
          '-show_streams',
          '-o',
          report.path,
          file,
        ]);
        if (ReturnCode.isSuccess(await session.getReturnCode()) &&
            await report.exists()) {
          info = MediaInformation(
            jsonDecode(await report.readAsString()) as Map,
          );
        }
      } finally {
        await dir.delete(recursive: true);
      }
    } else {
      final session = await FFprobeKit.getMediaInformation(file);
      info = session.getMediaInformation();
    }
    if (info == null) throw const FormatException('无法读取音频；文件可能损坏或格式不受支持');
    final audio = info.getStreams().where((s) => s.getType() == 'audio');
    if (audio.isEmpty) throw const FormatException('文件中没有音轨');
    final tags = <String, dynamic>{};
    void collect(Map<dynamic, dynamic>? map) {
      map?.forEach((key, value) => tags[key.toString().toLowerCase()] = value);
    }

    collect(info.getTags());
    collect(audio.first.getTags());
    tags['lyrics'] ??= tags.entries
        .where((e) => e.key.startsWith('lyrics-'))
        .map((e) => e.value)
        .firstOrNull;
    return AudioInfo(
      audio.first.getCodec() ?? '',
      double.tryParse(info.getDuration() ?? '') ?? 0,
      MusicTags.fromJson(tags),
      info.getStreams().any((s) => s.getType() == 'video'),
    );
  }

  static Future<void> run(List<String> args) async {
    final session = await FFmpegKit.executeWithArguments([
      '-hide_banner',
      '-loglevel',
      'error',
      '-nostdin',
      ...args,
    ]);
    if (!ReturnCode.isSuccess(await session.getReturnCode())) {
      final log = await session.getOutput() ?? '';
      throw FormatException(
        '音频处理失败：${log.length > 600 ? log.substring(log.length - 600) : log}',
      );
    }
  }

  Future<MusicJob> import(String path, String id, {String? displayName}) async {
    final input = File(path);
    final size = await input.length();
    if (size == 0) throw const FormatException('文件为空');
    final original = displayName ?? p.basename(path);
    final ncm = p.extension(original).toLowerCase() == '.ncm';
    final dir = await Directory(
      p.join(workspace.path, 'artwork'),
    ).create(recursive: true);
    MusicTags tags;
    String format;
    String? cover;
    var duration = 0.0;
    final warnings = <String>[];
    if (ncm) {
      final header = await Isolate.run(() => NcmDecoder.inspect(path));
      tags = header.tags;
      format = header.format;
      warnings.addAll(header.warnings);
      if (header.cover != null) {
        cover = p.join(
          dir.path,
          '$id.${header.cover![0] == 137 ? 'png' : 'jpg'}',
        );
        await File(cover).writeAsBytes(header.cover!, flush: true);
      }
    } else {
      final info = await probe(path);
      tags = info.tags;
      duration = info.duration;
      format = switch (info.codec) {
        'aac' => 'm4a',
        'pcm_s16le' || 'pcm_s24le' || 'pcm_f32le' => 'wav',
        _ => info.codec,
      };
      if (!['mp3', 'flac', 'm4a', 'wav'].contains(format)) {
        throw const FormatException('支持导入 NCM、MP3、FLAC、M4A 和 WAV');
      }
      if (info.hasCover) {
        final candidate = p.join(dir.path, '$id.png');
        try {
          await run([
            '-i',
            path,
            '-map',
            '0:v:0',
            '-frames:v',
            '1',
            '-update',
            '1',
            '-y',
            candidate,
          ]);
          cover = candidate;
        } catch (_) {
          warnings.add('封面无法读取，可重新添加');
        }
      }
    }
    tags.inferFromFilename(original);
    return MusicJob(
      id: id,
      inputPath: path,
      originalName: original,
      size: size,
      isNcm: ncm,
      sourceFormat: format,
      tags: tags,
      coverPath: cover,
      duration: duration,
      warnings: warnings,
    );
  }

  Future<void> _decode(
    String input,
    String output,
    void Function(double) progress,
  ) async {
    final port = ReceivePort();
    final done = Completer<void>();
    final sub = port.listen((message) {
      if (message is SendPort) {
        _decodeControl = message;
        if (_cancelled) message.send(true);
      } else if (message is double) {
        progress(message);
      } else if (message == 'done') {
        if (!done.isCompleted) done.complete();
      } else if (message is Map) {
        if (!done.isCompleted) {
          done.completeError(
            _cancelled
                ? ConversionCancelled()
                : FormatException(message['error'].toString()),
          );
        }
      }
    });
    final isolate = await Isolate.spawn(_decodeWorker, [
      input,
      output,
      port.sendPort,
    ]);
    try {
      await done.future;
    } finally {
      _decodeControl = null;
      await sub.cancel();
      port.close();
      isolate.kill(priority: Isolate.immediate);
    }
  }

  static List<String> conversionArguments(
    String source,
    String destination,
    MusicJob job,
    AppSettings settings,
  ) {
    final ext = p.extension(destination).substring(1);
    final cover = job.coverPath;
    final embedArt = cover != null && ext != 'wav';
    final args = <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      '-nostdin',
      '-y',
      '-i',
      source,
    ];
    if (embedArt) args.addAll(['-i', cover]);
    args.addAll(['-map', '0:a:0']);
    if (embedArt) {
      args.addAll([
        '-map',
        '1:v:0',
        '-c:v',
        'copy',
        '-disposition:v:0',
        'attached_pic',
        '-metadata:s:v:0',
        'comment=Cover (front)',
        '-metadata:s:v:0',
        'title=',
      ]);
    } else if (ext != 'wav' && !job.coverRemoved) {
      args.addAll([
        '-map',
        '0:v?',
        '-c:v',
        'copy',
        '-disposition:v:0',
        'attached_pic',
      ]);
    }
    args.addAll(['-map_metadata', '0']);
    if (settings.format == OutputFormat.original) {
      args.addAll(['-c:a', 'copy']);
    } else {
      switch (settings.format) {
        case OutputFormat.mp3:
          args.addAll([
            '-c:a',
            'libmp3lame',
            '-b:a',
            '${settings.bitrate}k',
            '-ar',
            '48000',
            '-ac',
            '2',
          ]);
        case OutputFormat.flac:
          args.addAll(['-c:a', 'flac', '-compression_level', '5']);
        case OutputFormat.m4a:
          args.addAll([
            '-c:a',
            'aac',
            '-b:a',
            '${settings.bitrate.clamp(128, 256)}k',
            '-ar',
            '48000',
            '-ac',
            '2',
          ]);
        case OutputFormat.wav:
          args.addAll(['-c:a', 'pcm_s24le']);
        case OutputFormat.original:
          break;
      }
    }
    // Explicit empty values allow the editor to remove tags, including lyrics.
    for (final tag in job.tags.toJson().entries) {
      args.addAll([
        '-metadata',
        '${tag.key}=${ext == 'mp3' && tag.key == 'lyrics' ? '' : tag.value}',
      ]);
    }
    if (ext == 'mp3') args.addAll(['-id3v2_version', '3']);
    if (ext == 'm4a') args.addAll(['-movflags', '+faststart']);
    args.add(destination);
    return args;
  }

  Future<ExportRecord> convert(
    MusicJob inputJob,
    AppSettings settings,
    void Function(double, String) report,
  ) async {
    final job = MusicJob.fromJson(inputJob.toJson());
    _cancelled = false;
    final temp = await Directory(
      p.join(workspace.path, 'processing'),
    ).create(recursive: true);
    final work = await temp.createTemp('job_');
    final ext = settings.format == OutputFormat.original
        ? job.sourceFormat
        : settings.format.extension;
    final staged = p.join(work.path, 'converted.$ext');
    try {
      var source = job.inputPath;
      report(0, job.isNcm ? '解码 NCM' : '读取音频');
      if (job.isNcm) {
        source = p.join(work.path, 'decoded.${job.sourceFormat}');
        await _decode(job.inputPath, source, (v) => report(v * .35, '解码 NCM'));
      }
      _checkCancelled();
      final sourceInfo = await probe(source);
      job.duration = sourceInfo.duration;
      inputJob.duration = sourceInfo.duration;
      final merged = job.tags.toJson();
      for (final tag in sourceInfo.tags.toJson().entries) {
        if ((merged[tag.key] ?? '').isEmpty &&
            !job.clearedTags.contains(tag.key)) {
          merged[tag.key] = tag.value;
        }
      }
      job.tags = MusicTags.fromJson(merged);
      report(.35, '校验源音频完整性');
      if (sourceInfo.codec == 'flac') {
        final flac = await FlacHeader.read(source);
        final checksum = p.join(work.path, 'source.md5');
        await _execute([
          '-hide_banner',
          '-loglevel',
          'error',
          '-nostdin',
          '-xerror',
          '-err_detect',
          'explode',
          '-i',
          source,
          '-map',
          '0:a:0',
          '-c:a',
          flac.bits <= 8
              ? 'pcm_s8'
              : flac.bits <= 16
              ? 'pcm_s16le'
              : flac.bits <= 24
              ? 'pcm_s24le'
              : 'pcm_s32le',
          '-f',
          'md5',
          '-y',
          checksum,
        ]);
        final actual = (await File(
          checksum,
        ).readAsString()).trim().split('=').last;
        if ([16, 24].contains(flac.bits) &&
            flac.md5 != '00000000000000000000000000000000' &&
            actual != flac.md5) {
          throw const FormatException('源音频校验失败：文件可能不完整或损坏，未导出');
        }
        if (![16, 24].contains(flac.bits) ||
            flac.md5 == '00000000000000000000000000000000') {
          job.warnings = [
            ...job.warnings,
            '该 FLAC 的位深或校验字段不支持 MD5 比对，已执行完整解码检查',
          ];
        }
      } else {
        await _execute([
          '-hide_banner',
          '-loglevel',
          'error',
          '-nostdin',
          '-xerror',
          '-err_detect',
          'explode',
          '-i',
          source,
          '-map',
          '0:a:0',
          '-f',
          'null',
          '-',
        ]);
      }
      _checkCancelled();
      if (settings.format == OutputFormat.original &&
          sourceInfo.codec == 'flac') {
        final cover = job.coverPath == null
            ? null
            : await File(job.coverPath!).readAsBytes();
        var width = 0;
        var height = 0;
        if (cover != null) {
          final codec = await ui.instantiateImageCodec(cover);
          final frame = await codec.getNextFrame();
          width = frame.image.width;
          height = frame.image.height;
          frame.image.dispose();
          codec.dispose();
        }
        await writeFlacTags(
          source,
          staged,
          job.tags,
          cover,
          width,
          height,
          checkCancelled: _checkCancelled,
          removeCover: job.coverRemoved,
          cleared: job.clearedTags,
        );
      } else {
        final done = Completer<void>();
        final session = await FFmpegKit.executeWithArgumentsAsync(
          conversionArguments(source, staged, job, settings),
          (finished) async {
            final result = await finished.getReturnCode();
            if (done.isCompleted) return;
            if (ReturnCode.isSuccess(result)) {
              done.complete();
            } else if (_cancelled || ReturnCode.isCancel(result)) {
              done.completeError(ConversionCancelled());
            } else {
              final log = await finished.getOutput() ?? '';
              done.completeError(
                FormatException(
                  '转换失败：${log.length > 500 ? log.substring(log.length - 500) : log}',
                ),
              );
            }
          },
          null,
          (statistics) {
            final total = job.duration;
            if (total > 0) {
              report(
                .35 + .55 * (statistics.getTime() / 1000 / total).clamp(0, 1),
                settings.format == OutputFormat.original
                    ? '写入标签与封面'
                    : '转码为 ${ext.toUpperCase()}',
              );
            }
          },
        );
        _sessionId = session.getSessionId();
        if (_cancelled) await FFmpegKit.cancel(_sessionId);
        await done.future;
        _sessionId = null;
        final errors = (await session.getOutput() ?? '').trim();
        if (errors.isNotEmpty) throw FormatException('源音频或转码异常：$errors');
      }
      if (ext == 'mp3') await writeMp3Lyrics(staged, job.tags.lyrics);
      _checkCancelled();
      report(.91, '校验输出');
      final check = await probe(staged);
      final expectedCodec = switch (ext) {
        'm4a' => 'aac',
        'wav' => 'pcm_s24le',
        _ => ext,
      };
      if (settings.format != OutputFormat.original &&
          check.codec != expectedCodec) {
        throw const FormatException('输出编码校验失败，未导出文件');
      }
      if (sourceInfo.duration > 0 &&
          (check.duration - sourceInfo.duration).abs() > 1.5) {
        throw const FormatException('输出时长异常，未导出文件');
      }
      final bytes = await File(staged).length();
      if (bytes < 32) throw const FormatException('输出文件不完整');
      _checkCancelled();
      final warnings = List<String>.from(job.warnings);
      if (ext == 'wav' &&
          (job.coverPath != null || job.tags.lyrics.isNotEmpty)) {
        warnings.add('WAV 不内嵌封面和歌词；歌词可另存为 LRC');
      }
      final stem = safeFilename(
        settings.artistInFilename && job.tags.artist.isNotEmpty
            ? '${job.tags.artist} - ${job.tags.title}'
            : job.tags.title,
      );
      report(.96, '保存到输出文件夹');
      final published = await publish(
        staged,
        '$stem.$ext',
        settings,
        checkCancelled: _checkCancelled,
        companionExtension:
            settings.exportLyrics && job.tags.lyrics.trim().isNotEmpty
            ? '.lrc'
            : null,
      );
      if (settings.exportLyrics && job.tags.lyrics.trim().isNotEmpty) {
        try {
          final lyrics = File(p.join(work.path, 'lyrics.lrc'));
          await lyrics.writeAsString(job.tags.lyrics, flush: true);
          final name = '${p.basenameWithoutExtension(published['name']!)}.lrc';
          await publish(lyrics.path, name, settings);
        } catch (e) {
          warnings.add('音频已完成，LRC 保存失败：$e');
        }
      }
      report(1, '转换完成');
      return ExportRecord(
        title: job.tags.title,
        artist: job.tags.artist,
        location: published['location']!,
        format: ext,
        bytes: bytes,
        date: DateTime.now(),
        warnings: warnings,
      );
    } catch (_) {
      if (_cancelled) throw ConversionCancelled();
      rethrow;
    } finally {
      _sessionId = null;
      try {
        await work.delete(recursive: true);
      } catch (_) {
        /* OS may still release a cancelled native handle. */
      }
    }
  }

  Future<void> _execute(List<String> arguments) async {
    _checkCancelled();
    final done = Completer<void>();
    final session = await FFmpegKit.executeWithArgumentsAsync(arguments, (
      s,
    ) async {
      final result = await s.getReturnCode();
      final output = (await s.getOutput() ?? '').trim();
      if (_cancelled || ReturnCode.isCancel(result)) {
        done.completeError(ConversionCancelled());
      } else if (!ReturnCode.isSuccess(result) || output.isNotEmpty) {
        done.completeError(
          FormatException(
            '音频校验失败：${output.length > 400 ? output.substring(output.length - 400) : output}',
          ),
        );
      } else {
        done.complete();
      }
    });
    _sessionId = session.getSessionId();
    if (_cancelled) await FFmpegKit.cancel(_sessionId);
    try {
      await done.future;
    } finally {
      _sessionId = null;
    }
    _checkCancelled();
  }

  static Future<Map<String, String>> publish(
    String source,
    String name,
    AppSettings settings, {
    void Function()? checkCancelled,
    String? companionExtension,
  }) async {
    checkCancelled?.call();
    if (Platform.isAndroid) {
      final result = await storage.invokeMapMethod<String, String>('publish', {
        'source': source,
        'name': name,
        'treeUri': settings.outputDirectory,
        'companionExtension': companionExtension,
      });
      if (result == null) throw const FileSystemException('无法保存文件');
      return result;
    }
    final dir = Directory(settings.outputDirectory!);
    await dir.create(recursive: true);
    var target = p.join(dir.path, name);
    var counter = 2;
    final staging = await dir.createTemp('.astra_');
    final partial = p.join(staging.path, 'output.part');
    var committed = false;
    var retries = 0;
    try {
      await File(source).copy(partial);
      checkCancelled?.call();
      while (!committed) {
        checkCancelled?.call();
        if (companionExtension != null &&
            await File(p.setExtension(target, companionExtension)).exists()) {
          target = p.join(
            dir.path,
            '${p.basenameWithoutExtension(name)} (${counter++})${p.extension(name)}',
          );
          continue;
        }
        final error = moveWithoutReplacing(partial, target);
        if (error == 0) {
          committed = true;
        } else if (error == 80 || error == 183 || await File(target).exists()) {
          target = p.join(
            dir.path,
            '${p.basenameWithoutExtension(name)} (${counter++})${p.extension(name)}',
          );
        } else if ((error == 5 || error == 32) && retries++ < 6) {
          await Future<void>.delayed(Duration(milliseconds: 50 * retries));
        } else {
          throw FileSystemException(
            '无法保存到输出文件夹',
            target,
            OSError('Windows 文件占用或权限错误', error),
          );
        }
      }
    } finally {
      if (await File(partial).exists()) await File(partial).delete();
      if (await staging.exists()) await staging.delete();
    }
    return {'location': target, 'name': p.basename(target)};
  }
}
