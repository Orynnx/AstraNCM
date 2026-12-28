import 'dart:io';
import 'package:astra_ncm/main.dart';
import 'package:astra_ncm/models.dart';
import 'package:astra_ncm/services/library_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'controller_actions_test.dart' as fixture;

void main() {
  testWidgets(
    'single NCM conversion overrides tags-only and leaves other songs pending',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = fixture.FakeEngine();
      final c = LibraryController()
        ..workspace = Directory.systemTemp
        ..engine = engine;
      addTearDown(c.dispose);
      c.jobs.addAll([fixture.job('one'), fixture.job('two')]);
      c.settings.tagsOnly = true;
      await tester.pumpWidget(AstraApp(controller: c));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, '转换'));
      await tester.pumpAndSettle();
      expect(engine.calls, ['one']);
      expect(c.settings.tagsOnly, isFalse);
      expect(c.jobs.first.status, JobStatus.complete);
      expect(c.jobs.last.status, JobStatus.ready);
      expect(tester.takeException(), isNull);
    },
  );
}
