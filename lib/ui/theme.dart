import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';

const accent = Color(0xff006b5f);
const warmOrange = Color(0xff855300);

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xff121413) : const Color(0xfff3f2ee);
  final surface = dark ? const Color(0xff1a1d1b) : const Color(0xfffcfcfa);
  final field = dark ? const Color(0xff242826) : const Color(0xffeceae5);
  final outline = dark ? const Color(0xff454b47) : const Color(0xffd2cfc8);
  final separator = dark ? const Color(0xff2e3330) : const Color(0xffe4e2dc);
  final ink = dark ? const Color(0xffe7e5df) : const Color(0xff1c1d1b);
  final secondaryInk = dark ? const Color(0xffb3b1aa) : const Color(0xff585a55);
  final captionInk = dark ? const Color(0xff989690) : const Color(0xff656761);
  final primary = dark ? const Color(0xff7ccfbe) : accent;
  final onPrimary = dark ? const Color(0xff00382f) : Colors.white;
  final primaryContainer = dark
      ? const Color(0xff1d423a)
      : const Color(0xffdce9e2);
  final onPrimaryContainer = dark
      ? const Color(0xffbde8dc)
      : const Color(0xff0a3f37);
  final warning = dark ? const Color(0xffe8be6a) : const Color(0xff855300);
  final warningContainer = dark
      ? const Color(0xff463307)
      : const Color(0xfff6ecd4);
  final error = dark ? const Color(0xfff2b8b5) : const Color(0xffb3261e);
  final errorContainer = dark
      ? const Color(0xff5c1d19)
      : const Color(0xfff9e4e0);
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
      .copyWith(
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: primaryContainer,
        onPrimaryContainer: onPrimaryContainer,
        secondary: primary,
        onSecondary: onPrimary,
        secondaryContainer: primaryContainer,
        onSecondaryContainer: onPrimaryContainer,
        tertiary: warning,
        onTertiary: dark ? const Color(0xff463307) : Colors.white,
        tertiaryContainer: warningContainer,
        onTertiaryContainer: warning,
        error: error,
        onError: dark ? const Color(0xff5c1d19) : Colors.white,
        errorContainer: errorContainer,
        onErrorContainer: error,
        surface: surface,
        onSurface: ink,
        onSurfaceVariant: secondaryInk,
        surfaceDim: background,
        surfaceBright: surface,
        surfaceContainerLowest: surface,
        surfaceContainerLow: background,
        surfaceContainer: field,
        surfaceContainerHigh: field,
        surfaceContainerHighest: separator,
        surfaceTint: Colors.transparent,
        outline: outline,
        outlineVariant: separator,
      );
  TextStyle type(
    double size,
    double lineHeight, {
    bool strong = false,
    Color? color,
  }) => TextStyle(
    fontFamily: Platform.isWindows ? 'Microsoft YaHei UI' : null,
    fontSize: size,
    height: lineHeight / size,
    fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
    color: color ?? ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    fontFamily: Platform.isWindows ? 'Microsoft YaHei UI' : null,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    iconTheme: IconThemeData(size: 24, color: secondaryInk),
    textTheme: TextTheme(
      headlineLarge: type(24, 32, strong: true),
      headlineMedium: type(24, 32, strong: true),
      headlineSmall: type(20, 28, strong: true),
      titleLarge: type(20, 28, strong: true),
      titleMedium: type(16, 24, strong: true),
      titleSmall: type(15, 22, strong: true),
      bodyLarge: type(15, 22),
      bodyMedium: type(14, 22),
      bodySmall: type(13, 18, color: secondaryInk),
      labelLarge: type(14, 20, strong: true),
      labelMedium: type(12, 16, color: captionInk),
      labelSmall: type(10.5, 14, strong: true, color: captionInk),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      labelStyle: type(12, 16, color: captionInk),
      hintStyle: type(15, 22, color: captionInk),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => type(
          16,
          64 / 3,
          color: states.contains(WidgetState.focused) ? primary : captionInk,
        ),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: buttonShape,
        textStyle: type(14, 20, strong: true),
        elevation: 0,
        animationDuration: const Duration(milliseconds: 120),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 40),
        foregroundColor: ink,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        side: BorderSide(color: outline),
        shape: buttonShape,
        textStyle: type(14, 20, strong: true),
        animationDuration: const Duration(milliseconds: 120),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: type(14, 20, strong: true),
        animationDuration: const Duration(milliseconds: 120),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: separator),
      ),
    ),
    dividerTheme: DividerThemeData(color: separator, thickness: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: primaryContainer,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => type(
          12,
          16,
          color: states.contains(WidgetState.selected)
              ? onPrimaryContainer
              : secondaryInk,
        ),
      ),
      elevation: 0,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      indicatorColor: primaryContainer,
      selectedIconTheme: IconThemeData(color: onPrimaryContainer, size: 24),
      unselectedIconTheme: IconThemeData(color: secondaryInk, size: 24),
      selectedLabelTextStyle: type(12, 16, color: onPrimaryContainer),
      unselectedLabelTextStyle: type(12, 16, color: secondaryInk),
      labelType: NavigationRailLabelType.all,
      minWidth: 80,
      elevation: 0,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: type(20, 28, strong: true),
      toolbarHeight: 56,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: type(20, 28, strong: true),
      contentTextStyle: type(14, 22),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      showDragHandle: true,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: type(14, 22),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: primary,
      linearTrackColor: primaryContainer,
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: type(14, 22),
      subtitleTextStyle: type(12, 16, color: captionInk),
      iconColor: secondaryInk,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 88),
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 500),
    ),
  );
}

class AlbumArt extends StatelessWidget {
  final String? path;
  final String title;
  final double size;
  const AlbumArt({super.key, this.path, this.title = '', this.size = 64});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size <= 48 ? 8 : 12),
    child: SizedBox.square(
      dimension: size,
      child: path != null
          ? Image.file(
              File(path!),
              fit: BoxFit.cover,
              cacheWidth: (size * 2).toInt(),
              errorBuilder: (_, _, _) => _fallback(context),
            )
          : _fallback(context),
    ),
  );
  Widget _fallback(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: Center(
      child: Icon(
        Icons.music_note_rounded,
        size: size * .26,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class RecordPainter extends CustomPainter {
  final int seed;
  RecordPainter(this.seed);
  @override
  void paint(Canvas canvas, Size size) {
    final palettes = [
      [const Color(0xff234c48), const Color(0xff62ac92)],
      [const Color(0xff805747), const Color(0xffe4b48d)],
      [const Color(0xff414e6b), const Color(0xffaaa8ce)],
    ];
    final colors = palettes[seed.abs() % palettes.length];
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ).createShader(Offset.zero & size),
    );
    final center = Offset(size.width * .56, size.height * .56);
    for (var i = 1; i <= 13; i++) {
      canvas.drawCircle(
        center,
        size.width * (i / 26),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i % 4 == 0 ? 2 : .7
          ..color = Colors.white.withValues(alpha: .13),
      );
    }
    canvas.drawCircle(
      Offset(size.width * .18, size.height * .17),
      size.width * .055,
      Paint()..color = const Color(0xfff0c59f),
    );
  }

  @override
  bool shouldRepaint(RecordPainter oldDelegate) => oldDelegate.seed != seed;
}

class HeroArt extends StatelessWidget {
  const HeroArt({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 230,
    height: 166,
    child: CustomPaint(painter: _HeroPainter()),
  );
}

class _HeroPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.translate(30, 18);
    c.rotate(-.13);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 125, 133),
        const Radius.circular(12),
      ),
      Paint()..color = const Color(0xffc7d6b4),
    );
    c.drawCircle(
      const Offset(63, 57),
      36,
      Paint()..color = const Color(0xffe4ebd9),
    );
    for (var i = 0; i < 12; i++) {
      c.drawLine(
        Offset(16 + i * 8, 108 - math.sin(i * .8).abs() * 17),
        Offset(16 + i * 8, 117),
        Paint()
          ..color = const Color(0xff507a61)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
    c.restore();
    final center = Offset(s.width * .69, s.height * .55);
    c.drawShadow(
      Path()..addOval(Rect.fromCircle(center: center, radius: 63)),
      Colors.black.withValues(alpha: .35),
      10,
      false,
    );
    c.drawCircle(center, 63, Paint()..color = const Color(0xff213a37));
    for (var i = 26; i < 61; i += 4) {
      c.drawCircle(
        center,
        i.toDouble(),
        Paint()
          ..color = const Color(0xff44615a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7,
      );
    }
    c.drawCircle(center, 23, Paint()..color = const Color(0xffe5b08a));
    c.drawCircle(center, 5, Paint()..color = const Color(0xff213a37));
    c.drawCircle(
      const Offset(194, 22),
      5,
      Paint()..color = const Color(0xffe5b08a),
    );
  }

  @override
  bool shouldRepaint(_HeroPainter oldDelegate) => false;
}

class Surface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 16,
  });
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}
