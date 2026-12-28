import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models.dart';
import 'tag_field.dart';

const coverStyles = ['海报', '几何', '律动', '唱片'];
const coverPalettes = [
  ('墨绿', [0xff0f3d36, 0xfff3f2ee, 0xff7ccfbe, 0xffe3a47e]),
  ('纸白', [0xfff3f2ee, 0xff1c1d1b, 0xff006b5f, 0xffc9774e]),
  ('陶土', [0xffb5532e, 0xfffff6ec, 0xfff2c9a0, 0xff2b1a12]),
  ('夜蓝', [0xff14213d, 0xfff4f1de, 0xfffca311, 0xff5c7aea]),
  ('雾紫', [0xffc9c2e8, 0xff231f3a, 0xff5b4b9a, 0xfff6f1ff]),
  ('柠黄', [0xfff2d34f, 0xff1f1b0a, 0xffe4572e, 0xff1f1b0a]),
];

int coverSeed(String text) {
  var value = 2166136261;
  for (final unit in text.codeUnits) {
    value = ((value ^ unit) * 16777619) & 0x7fffffff;
  }
  return value;
}

class CoverRecipe {
  final int style, palette, seed;
  final String title, subtitle, caption;
  final bool showText;
  final int font, alignment;
  final double textScale, textOffset;
  const CoverRecipe({
    this.style = 0,
    this.palette = 0,
    required this.seed,
    required this.title,
    this.subtitle = '',
    this.caption = '',
    this.showText = true,
    this.font = 0,
    this.alignment = 0,
    this.textScale = 1,
    this.textOffset = 0,
  });
  Map<String, dynamic> toJson() => {
    'style': style,
    'palette': palette,
    'seed': seed,
    'title': title,
    'subtitle': subtitle,
    'caption': caption,
    'showText': showText,
    'font': font,
    'alignment': alignment,
    'textScale': textScale,
    'textOffset': textOffset,
  };
  factory CoverRecipe.fromJson(Map<String, dynamic> json) => CoverRecipe(
    style: (json['style'] as int).clamp(0, 3),
    palette: (json['palette'] as int).clamp(0, 5),
    seed: json['seed'] as int,
    title: json['title'] as String,
    subtitle: json['subtitle'] as String? ?? '',
    caption: json['caption'] as String? ?? '',
    showText: json['showText'] as bool? ?? true,
    font: (json['font'] as int? ?? 0).clamp(0, 2),
    alignment: (json['alignment'] as int? ?? 0).clamp(0, 2),
    textScale: (json['textScale'] as num? ?? 1).toDouble().clamp(.7, 1.3),
    textOffset: (json['textOffset'] as num? ?? 0).toDouble().clamp(-80, 80),
  );
}

class CoverPainter extends CustomPainter {
  final CoverRecipe recipe;
  const CoverPainter(this.recipe);
  String? get fontFamily => Platform.isWindows
      ? ['Microsoft YaHei UI', 'SimSun', 'Consolas'][recipe.font]
      : ['sans-serif', 'serif', 'monospace'][recipe.font];
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1024, size.height / 1024);
    canvas.clipRect(const Rect.fromLTWH(0, 0, 1024, 1024));
    final colors = coverPalettes[recipe.palette].$2.map(Color.new).toList();
    final background = colors[0];
    var ink = colors[1];
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return (math.max(x, y) + .05) / (math.min(x, y) + .05);
    }

    if (contrast(ink, background) < 4.5) {
      ink =
          contrast(Colors.black, background) >
              contrast(Colors.white, background)
          ? Colors.black
          : Colors.white;
    }
    final random = math.Random(recipe.seed);
    final paint = Paint();
    canvas.drawColor(background, BlendMode.src);
    void text(
      String value,
      Offset offset,
      double fontSize, {
      double width = 864,
      int lines = 2,
      bool bold = false,
    }) {
      if (!recipe.showText || value.isEmpty) return;
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: fontSize * recipe.textScale,
            height: 1.12,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            color: ink,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: [
          TextAlign.left,
          TextAlign.center,
          TextAlign.right,
        ][recipe.alignment],
        maxLines: lines,
        ellipsis: '…',
      )..layout(minWidth: width, maxWidth: width);
      painter.paint(
        canvas,
        Offset(
          offset.dx,
          (offset.dy + recipe.textOffset)
              .clamp(16, math.max(16, 1024 - painter.height - 16))
              .toDouble(),
        ),
      );
      painter.dispose();
    }

    switch (recipe.style) {
      case 0:
        final layout = recipe.seed % 3;
        var fontSize = 176.0;
        while (fontSize > 72) {
          final measure = TextPainter(
            text: TextSpan(
              text: recipe.title,
              style: TextStyle(
                fontFamily: fontFamily,
                fontSize: fontSize * recipe.textScale,
                height: 1.12,
                fontWeight: FontWeight.w600,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: 864);
          final fits = measure.height <= (layout == 1 ? 330 : 600);
          measure.dispose();
          if (fits) break;
          fontSize -= 8;
        }
        if (layout == 2) {
          canvas.drawRect(
            const Rect.fromLTWH(0, 690, 1024, 334),
            paint..color = colors[2].withValues(alpha: .18),
          );
        }
        canvas.drawRect(
          const Rect.fromLTWH(80, 743, 160, 8),
          paint..color = colors[2],
        );
        text(
          recipe.title,
          Offset(80, layout == 1 ? 390 : 100),
          fontSize,
          lines: 3,
          bold: true,
        );
        text(recipe.subtitle, const Offset(80, 775), 44);
        text(recipe.caption, const Offset(80, 890), 32, lines: 1);
      case 1:
        final cells = <int>{2 + random.nextInt(2)};
        final targetCount = 5 + random.nextInt(2);
        while (cells.length < targetCount) {
          final neighbors = <int>{};
          for (final cell in cells) {
            for (final next in [cell - 1, cell + 1, cell - 4, cell + 4]) {
              if (next >= 0 &&
                  next < 12 &&
                  next % 4 >= 1 &&
                  ((next % 4 - cell % 4).abs() +
                          (next ~/ 4 - cell ~/ 4).abs() ==
                      1) &&
                  !cells.contains(next)) {
                neighbors.add(next);
              }
            }
          }
          final candidates = neighbors.toList()..shuffle(random);
          cells.add(candidates.first);
        }
        var shapeIndex = 0;
        final shapes = [0, 1, 2, 3, 4, 4]..shuffle(random);
        for (final cell in cells) {
          final rect = Rect.fromLTWH(
            (cell % 4) * 256.0,
            (cell ~/ 4) * 256.0,
            256,
            256,
          );
          paint.color = [colors[2], colors[3], ink][shapeIndex % 3];
          canvas.save();
          canvas.clipRect(rect);
          switch (shapes[shapeIndex++]) {
            case 0:
              canvas.drawOval(rect, paint);
            case 1:
              canvas.drawRect(rect, paint);
            case 2:
              canvas.drawArc(
                rect,
                random.nextInt(4) * math.pi / 2,
                math.pi,
                true,
                paint,
              );
            case 3:
              final path = Path()
                ..moveTo(rect.left, rect.bottom)
                ..lineTo(rect.right, rect.bottom)
                ..lineTo(rect.center.dx, rect.top)
                ..close();
              canvas.drawPath(path, paint);
            case 4:
              final corner = random.nextInt(4);
              final centers = [
                rect.topLeft,
                rect.topRight,
                rect.bottomRight,
                rect.bottomLeft,
              ];
              canvas.drawArc(
                Rect.fromCircle(center: centers[corner], radius: 256),
                corner * math.pi / 2,
                math.pi / 2,
                true,
                paint,
              );
          }
          canvas.restore();
        }
        text(recipe.title, const Offset(80, 790), 56, lines: 1, bold: true);
        text(recipe.subtitle, const Offset(80, 862), 36, lines: 1);
        text(recipe.caption, const Offset(80, 922), 24, lines: 1);
      case 2:
        final f1 = 1 + random.nextDouble() * 3,
            f2 = 3 + random.nextDouble() * 5;
        final phase = random.nextDouble() * math.pi * 2;
        for (var i = 0; i < 40; i++) {
          final x = i / 39;
          final height =
              80 +
              560 *
                  ((math.sin(x * f1 * math.pi * 2 + phase) +
                              math.sin(x * f2 * math.pi * 2)) /
                          4 +
                      .5);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(78 + i * 22, 440 - height / 2, 12, height),
              const Radius.circular(6),
            ),
            paint..color = Color.lerp(colors[2], colors[3], x)!,
          );
        }
        text(recipe.title, const Offset(80, 790), 64, lines: 1, bold: true);
        text(recipe.subtitle, const Offset(80, 880), 40, lines: 1);
        text(recipe.caption, const Offset(80, 946), 24, lines: 1);
      case 3:
        final centers = [
          const Offset(512, 400),
          const Offset(1000, 490),
          const Offset(1020, 1020),
        ];
        final center = centers[recipe.seed % 3];
        final discRadius = recipe.seed % 3 == 0 ? 340.0 : 380.0;
        canvas.drawCircle(
          center,
          discRadius,
          paint..color = const Color(0xff181a19),
        );
        for (var radius = 160.0; radius < discRadius - 10; radius += 9) {
          canvas.drawCircle(
            center,
            radius,
            Paint()
              ..color = Colors.white.withValues(alpha: .12)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );
        }
        canvas.drawCircle(center, 148, paint..color = colors[2]);
        for (final radius in [148 * .62, 148 * .86]) {
          canvas.drawCircle(
            center,
            radius,
            Paint()
              ..color = background.withValues(alpha: .35)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3,
          );
        }
        canvas.drawCircle(center, 10, paint..color = background);
        text(recipe.title, const Offset(80, 790), 64, lines: 1, bold: true);
        text(recipe.subtitle, const Offset(80, 884), 40, lines: 1);
        text(recipe.caption, const Offset(80, 945), 24, lines: 1);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CoverPainter oldDelegate) => oldDelegate.recipe != recipe;
}

Future<Map<String, String>?> showCoverStudio(
  BuildContext context,
  List<MusicJob> jobs,
  Directory workspace,
) {
  final studio = CoverStudio(jobs: jobs, workspace: workspace);
  if (MediaQuery.sizeOf(context).width < 720) {
    return Navigator.of(
      context,
    ).push<Map<String, String>>(MaterialPageRoute(builder: (_) => studio));
  }
  return showDialog<Map<String, String>>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(width: 880, height: 600, child: studio),
    ),
  );
}

class CoverStudio extends StatefulWidget {
  final List<MusicJob> jobs;
  final Directory workspace;
  const CoverStudio({super.key, required this.jobs, required this.workspace});
  @override
  State<CoverStudio> createState() => _CoverStudioState();
}

class _CoverStudioState extends State<CoverStudio> {
  final title = TextEditingController(),
      subtitle = TextEditingController(),
      caption = TextEditingController();
  int style = 0, palette = 0, index = 0;
  int font = 0, alignment = 0;
  double textScale = 1, textOffset = 0;
  final textOverrides = <String, List<String>>{};
  late int seed;
  final previous = <int>[];
  bool showText = true, perSong = false, busy = false;
  String? error;
  bool get batch => widget.jobs.length > 1;
  String common(String Function(MusicJob) field) {
    final values = widget.jobs.map(field).toSet();
    return values.length == 1 ? values.single : '';
  }

  @override
  void initState() {
    super.initState();
    perSong = batch && common((j) => j.tags.album).isEmpty;
    seed = coverSeed(
      '${widget.jobs.first.tags.title}|${widget.jobs.first.tags.artist}',
    );
    defaults();
    if (!batch) restore();
  }

  Future<void> restore() async {
    final path = widget.jobs.first.coverPath;
    if (path == null) return;
    try {
      final saved = CoverRecipe.fromJson(
        jsonDecode(await File('$path.recipe.json').readAsString())
            as Map<String, dynamic>,
      );
      if (!mounted) return;
      setState(() {
        style = saved.style;
        palette = saved.palette;
        seed = saved.seed;
        title.text = saved.title;
        subtitle.text = saved.subtitle;
        caption.text = saved.caption;
        showText = saved.showText;
        font = saved.font;
        alignment = saved.alignment;
        textScale = saved.textScale;
        textOffset = saved.textOffset;
      });
    } catch (_) {
      /* Selected images have no recipe. */
    }
  }

  void defaults() {
    final job = widget.jobs[index];
    if (batch && perSong && textOverrides.containsKey(job.id)) {
      final values = textOverrides[job.id]!;
      title.text = values[0];
      subtitle.text = values[1];
      caption.text = values[2];
      return;
    }
    title.text = batch && !perSong
        ? common((j) => j.tags.album)
        : job.tags.title.isEmpty
        ? p.basenameWithoutExtension(job.originalName)
        : job.tags.title;
    subtitle.text = batch && !perSong
        ? common((j) => j.tags.albumArtist)
        : job.tags.artist;
    caption.text = batch && !perSong ? '' : job.tags.album;
  }

  CoverRecipe recipe({MusicJob? job, int? chosenStyle}) => CoverRecipe(
    style: chosenStyle ?? style,
    palette: palette,
    seed: batch && perSong
        ? seed ^ coverSeed((job ?? widget.jobs[index]).id)
        : seed,
    title: job == null
        ? title.text
        : job.tags.title.isEmpty
        ? p.basenameWithoutExtension(job.originalName)
        : textOverrides[job.id]?[0] ?? job.tags.title,
    subtitle: job == null
        ? subtitle.text
        : textOverrides[job.id]?[1] ?? job.tags.artist,
    caption: job == null
        ? caption.text
        : textOverrides[job.id]?[2] ?? job.tags.album,
    showText: showText,
    font: font,
    alignment: alignment,
    textScale: textScale,
    textOffset: textOffset,
  );
  @override
  void dispose() {
    title.dispose();
    subtitle.dispose();
    caption.dispose();
    super.dispose();
  }

  Future<void> apply() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = <String, String>{};
      final stamp = DateTime.now().microsecondsSinceEpoch;
      String? shared;
      for (final job in widget.jobs) {
        if (shared != null && !perSong) {
          result[job.id] = shared;
          continue;
        }
        final drawing = recipe(job: batch && perSong ? job : null);
        final recorder = ui.PictureRecorder();
        CoverPainter(drawing).paint(Canvas(recorder), const Size(1024, 1024));
        final picture = recorder.endRecording();
        final image = await picture.toImage(1024, 1024);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File(
          p.join(
            widget.workspace.path,
            'artwork',
            'studio_${stamp}_${result.length}.png',
          ),
        );
        await file.parent.create(recursive: true);
        await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
        await File(
          '${file.path}.recipe.json',
        ).writeAsString(jsonEncode(drawing.toJson()));
        image.dispose();
        picture.dispose();
        result[job.id] = file.path;
        shared = file.path;
      }
      if (mounted) Navigator.of(context).pop(result);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = '保存失败，请检查存储空间';
        });
      }
    }
  }

  Widget versions(bool compact) {
    final buttons = <Widget>[
      TextButton(
        onPressed: previous.isEmpty || busy
            ? null
            : () => setState(() => seed = previous.removeLast()),
        child: const Text('上一版'),
      ),
      TextButton.icon(
        onPressed: busy
            ? null
            : () => setState(() {
                previous.add(seed);
                if (previous.length > 10) previous.removeAt(0);
                seed = (seed + 104729) & 0x7fffffff;
              }),
        icon: const Icon(Icons.shuffle, size: 18),
        label: const Text('换一版'),
      ),
    ];
    return compact
        ? Column(mainAxisSize: MainAxisSize.min, children: buttons)
        : Wrap(alignment: WrapAlignment.center, children: buttons);
  }

  Widget preview({bool compact = false, double? edge}) {
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: CustomPaint(painter: CoverPainter(recipe())),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (batch && perSong)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: index == 0 || busy
                    ? null
                    : () => setState(() {
                        index--;
                        defaults();
                      }),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('第 ${index + 1} / ${widget.jobs.length} 首'),
              IconButton(
                onPressed: index == widget.jobs.length - 1 || busy
                    ? null
                    : () => setState(() {
                        index++;
                        defaults();
                      }),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        if (compact)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox.square(dimension: edge ?? 246, child: picture),
              const SizedBox(width: 16),
              SizedBox(width: 96, child: versions(true)),
            ],
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AspectRatio(aspectRatio: 1, child: picture),
          ),
        if (!compact) ...[
          const SizedBox(height: 8),
          versions(false),
          if (batch && perSong)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: gallery(),
            ),
        ],
      ],
    );
  }

  Widget gallery() => SizedBox(
    height: 96,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: widget.jobs.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => InkWell(
        onTap: busy
            ? null
            : () => setState(() {
                index = i;
                defaults();
              }),
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              Container(
                width: 76,
                height: 76,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  border: Border.all(
                    width: 2,
                    color: i == index
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: CustomPaint(
                  painter: CoverPainter(recipe(job: widget.jobs[i])),
                ),
              ),
              Text(
                widget.jobs[i].tags.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget controls(bool phone) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (phone && batch && perSong) gallery(),
      if (batch) ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('共用一张')),
            ButtonSegment(value: true, label: Text('每首一张')),
          ],
          selected: {perSong},
          onSelectionChanged: busy
              ? null
              : (value) => setState(() {
                  perSong = value.single;
                  defaults();
                }),
        ),
        const SizedBox(height: 20),
      ],
      const Text('风格'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List.generate(
          4,
          (i) => InkWell(
            onTap: busy
                ? null
                : () => setState(() {
                    style = i;
                    if (i == 0) showText = true;
                  }),
            borderRadius: BorderRadius.circular(8),
            child: Column(
              children: [
                Container(
                  width: 72,
                  height: 72,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      width: 2,
                      color: style == i
                          ? Theme.of(context).colorScheme.primary
                          : Colors.transparent,
                    ),
                  ),
                  child: CustomPaint(
                    painter: CoverPainter(recipe(chosenStyle: i)),
                  ),
                ),
                Text(coverStyles[i]),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      const Text('配色'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List.generate(
          6,
          (i) => Tooltip(
            message: coverPalettes[i].$1,
            child: InkWell(
              onTap: busy ? null : () => setState(() => palette = i),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 2,
                    color: palette == i
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        Color(coverPalettes[i].$2[0]),
                        Color(coverPalettes[i].$2[2]),
                      ],
                      stops: const [.5, .5],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (style != 0)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('显示文字'),
          value: showText,
          onChanged: busy || style == 0
              ? null
              : (value) => setState(() => showText = value),
        ),
      if (phone)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('封面文字'),
          subtitle: Text(
            [
              title.text,
              subtitle.text,
              caption.text,
            ].where((text) => text.isNotEmpty).join(' / '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          children: [textFields()],
        )
      else ...[
        const Text('封面文字'),
        const SizedBox(height: 8),
        textFields(),
      ],
      ExpansionTile(
        title: const Text('字体与排版'),
        tilePadding: EdgeInsets.zero,
        children: [
          DropdownButtonFormField<int>(
            key: ValueKey('cover-font-$font'),
            initialValue: font,
            decoration: const InputDecoration(
              prefixIcon: Padding(
                padding: EdgeInsets.all(12),
                child: Text('字体'),
              ),
            ),
            items: const [
              DropdownMenuItem(value: 0, child: Text('黑体')),
              DropdownMenuItem(value: 1, child: Text('宋体')),
              DropdownMenuItem(value: 2, child: Text('等宽')),
            ],
            onChanged: busy ? null : (v) => setState(() => font = v!),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < 3; i++)
                ChoiceChip(
                  label: Text(['左对齐', '居中', '右对齐'][i]),
                  selected: alignment == i,
                  onSelected: busy
                      ? null
                      : (_) => setState(() => alignment = i),
                ),
            ],
          ),
          Row(
            children: [
              const Text('字号'),
              Expanded(
                child: Slider(
                  value: textScale,
                  min: .7,
                  max: 1.3,
                  onChanged: busy
                      ? null
                      : (v) => setState(
                          () => textScale = (v - 1).abs() < .025 ? 1 : v,
                        ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              const Text('上下位置'),
              Expanded(
                child: Slider(
                  value: textOffset,
                  min: -80,
                  max: 80,
                  onChanged: busy
                      ? null
                      : (v) => setState(() => textOffset = v.abs() < 5 ? 0 : v),
                ),
              ),
            ],
          ),
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    font = 0;
                    alignment = 0;
                    textScale = 1;
                    textOffset = 0;
                  }),
            child: const Text('恢复默认'),
          ),
        ],
      ),
    ],
  );
  Widget textFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final entry in [
        (title, '主标题'),
        (subtitle, '副标题'),
        (caption, '小字'),
      ]) ...[
        TagField(
          controller: entry.$1,
          enabled: !busy && showText,
          label: entry.$2,
          hint: '留空不显示',
          onChanged: (_) => setState(() {
            if (batch && perSong) {
              textOverrides[widget.jobs[index].id] = [
                title.text,
                subtitle.text,
                caption.text,
              ];
            }
          }),
        ),
        const SizedBox(height: 8),
      ],
      const Text('不影响标签', style: TextStyle(fontSize: 12)),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 720;
    final invalid =
        style == 0 &&
        (batch && perSong
            ? widget.jobs.any(
                (job) =>
                    job.tags.title.isEmpty &&
                    p.basenameWithoutExtension(job.originalName).isEmpty,
              )
            : title.text.trim().isEmpty);
    final applyButton = FilledButton(
      onPressed: busy || invalid ? null : apply,
      child: Text(
        busy
            ? '正在制作…'
            : batch
            ? '用于所选 ${widget.jobs.length} 首'
            : '用作封面',
      ),
    );
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        automaticallyImplyLeading: phone,
        leading: phone
            ? BackButton(
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              )
            : null,
        title: const Text('制作封面'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  if (phone) {
                    final edge = math.min(
                      math.min(280.0, box.maxWidth - 144),
                      math.max(80.0, box.maxHeight * .45),
                    );
                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: preview(compact: true, edge: edge),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: controls(true),
                          ),
                        ),
                      ],
                    );
                  }
                  if (box.maxHeight < 360) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          preview(),
                          const SizedBox(height: 20),
                          controls(phone),
                        ],
                      ),
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: preview(),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: controls(false),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (error != null || invalid)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        error ?? '海报需要主标题',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      if (!phone) const Spacer(),
                      if (!phone)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: const Text('取消'),
                        ),
                      if (phone) Expanded(child: applyButton) else applyButton,
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
