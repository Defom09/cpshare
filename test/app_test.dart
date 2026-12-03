import 'package:cp_share/app.dart';
import 'package:cp_share/services/share_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final width in [390.0, 1200.0]) {
    testWidgets('dark navigation and draft persistence at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = ShareController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(CpShareApp(controller: controller));
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.dark,
      );
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Keep this draft');
      final send = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.send_rounded),
      );
      expect(send.onPressed, isNull);
      await tester.tap(find.text(width >= 760 ? 'Pair devices' : 'Pair').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      expect(find.text('Keep this draft'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  test('offline send reports failure', () async {
    final controller = ShareController();
    expect(await controller.sendText('hello'), false);
    expect(controller.errorMessage, contains('Pair a device'));
    expect(controller.busy, false);
    controller.dispose();
  });
}
