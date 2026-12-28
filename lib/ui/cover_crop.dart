import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

Rect coverCropRect(Size size, double zoom, double x, double y) {
  final edge = math.min(size.width, size.height) / zoom;
  return Rect.fromLTWH(
    (size.width - edge) * x,
    (size.height - edge) * y,
    edge,
    edge,
  );
}

Future<String?> cropCover(
  BuildContext context,
  String source,
  Directory workspace, {
  int? count,
}) {
  final child = CoverCrop(source: source, workspace: workspace, count: count);
  if (MediaQuery.sizeOf(context).width < 720) {
    return Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => child),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (_) =>
        Dialog(child: SizedBox(width: 580, height: 700, child: child)),
  );
}

class CoverCrop extends StatefulWidget {
  final int? count;
  final String source;
  final Directory workspace;
  const CoverCrop({
    super.key,
    required this.source,
    required this.workspace,
    this.count,
  });
  @override
  State<CoverCrop> createState() => _CoverCropState();
}

class _CoverCropState extends State<CoverCrop> {
  ui.Image? image;
  String? error;
  double zoom = 1, x = .5, y = .5;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final file = File(widget.source);
      if (await file.length() > 12 * 1024 * 1024) {
        throw const FormatException('图片不能超过 12 MB');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        await file.readAsBytes(),
      );
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final ratio = math.min(
        1.0,
        2048 / math.max(descriptor.width, descriptor.height),
      );
      final codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * ratio).round(),
        targetHeight: (descriptor.height * ratio).round(),
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => image = frame.image);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : '无法读取图片，请换一张 JPG 或 PNG',
        );
      }
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (image == null) return;
    setState(() => busy = true);
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(Colors.white, BlendMode.src);
      _CropPainter(image!, zoom, x, y).paint(canvas, const Size(1024, 1024));
      final picture = recorder.endRecording();
      final output = await picture.toImage(1024, 1024);
      final bytes = await output.toByteData(format: ui.ImageByteFormat.png);
      final file = File(
        p.join(
          widget.workspace.path,
          'artwork',
          'crop_${DateTime.now().microsecondsSinceEpoch}.png',
        ),
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
      output.dispose();
      picture.dispose();
      if (mounted) Navigator.pop(context, file.path);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = '保存失败，请检查存储空间';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('裁切封面')),
    body: Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text('拖动或缩放，选取方形区域'),
                const SizedBox(height: 12),
                if (image != null)
                  GestureDetector(
                    onPanUpdate: busy
                        ? null
                        : (d) => setState(() {
                            x = (x - d.delta.dx / 200).clamp(0, 1);
                            y = (y - d.delta.dy / 200).clamp(0, 1);
                          }),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: CustomPaint(
                          painter: _CropPainter(image!, zoom, x, y),
                        ),
                      ),
                    ),
                  )
                else if (error == null)
                  const CircularProgressIndicator(),
                if (error != null) Text(error!),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('缩放'),
                    Expanded(
                      child: Slider(
                        value: zoom,
                        min: 1,
                        max: 4,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => zoom = v),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text('水平'),
                    Expanded(
                      child: Slider(
                        value: x,
                        onChanged:
                            busy ||
                                image == null ||
                                image!.width <=
                                    math.min(image!.width, image!.height) / zoom
                            ? null
                            : (v) => setState(() => x = v),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text('垂直'),
                    Expanded(
                      child: Slider(
                        value: y,
                        onChanged:
                            busy ||
                                image == null ||
                                image!.height <=
                                    math.min(image!.width, image!.height) / zoom
                            ? null
                            : (v) => setState(() => y = v),
                      ),
                    ),
                  ],
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          zoom = 1;
                          x = y = .5;
                        }),
                  child: const Text('恢复默认'),
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: image == null || busy ? null : save,
                child: Text(
                  busy
                      ? '正在保存…'
                      : widget.count == null
                      ? '用作封面'
                      : '用于所选 ${widget.count} 首',
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _CropPainter extends CustomPainter {
  final ui.Image image;
  final double zoom, x, y;
  _CropPainter(this.image, this.zoom, this.x, this.y);
  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    image,
    coverCropRect(
      Size(image.width.toDouble(), image.height.toDouble()),
      zoom,
      x,
      y,
    ),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.high,
  );
  @override
  bool shouldRepaint(_CropPainter old) =>
      image != old.image || zoom != old.zoom || x != old.x || y != old.y;
}
