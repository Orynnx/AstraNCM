import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'services/library_controller.dart';
import 'ui/theme.dart';
import 'ui/workspace_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'FFmpegKit Audio',
    ], await rootBundle.loadString('licenses/FFmpegKit-LGPL-3.0.txt'));
    yield LicenseEntryWithLineBreaks([
      'GNU GPL v3 (LGPL v3 incorporates GPL v3)',
    ], await rootBundle.loadString('licenses/GPL-3.0.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final path in manifest.listAssets().where(
      (path) => path.startsWith('licenses/native-'),
    )) {
      final name = path.split('/').skip(1).join('/');
      yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString(path));
    }
  });
  final controller = LibraryController();
  await controller.initialize();
  runApp(AstraApp(controller: controller));
}

class AstraApp extends StatelessWidget {
  final LibraryController controller;
  const AstraApp({super.key, required this.controller});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => MaterialApp(
      title: 'AstraNCM Dump',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      themeMode: switch (controller.settings.theme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      home: WorkspaceScreen(controller: controller),
    ),
  );
}
