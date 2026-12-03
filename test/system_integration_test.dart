import 'package:cp_share/app.dart';
import 'package:cp_share/models/transfer_item.dart';
import 'package:cp_share/services/share_controller.dart';
import 'package:cp_share/services/system_integration.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PhoneController extends ShareController {
  PhoneController() {
    role = AppRole.client;
  }
  void pairForTest() {
    hasPairedDevice = true;
    pairing = const PairingPayload(
      baseUrl: 'http://127.0.0.1:8787',
      token: 'TEST',
    );
    connectionState = ShareLinkState.online;
    notifyListeners();
  }
}

class DesktopController extends ShareController {
  void setConnected(bool connected) {
    role = AppRole.host;
    remoteClients = connected ? 1 : 0;
    connectionState = connected
        ? ShareLinkState.online
        : ShareLinkState.offline;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemIntegration.channel, (call) async {
          calls.add(call);
          return call.method == 'initialize' ? false : null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemIntegration.channel, null);
  });

  testWidgets('desktop hides pairing when connected and keeps it in settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = DesktopController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(CpShareApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    controller.setConnected(true);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('Your devices. Connected.'), findsNothing);
    expect(find.text('Conversation'), findsOneWidget);
    await tester.tap(find.byTooltip('Connection & quick access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pair another device'));
    await tester.pumpAndSettle();
    expect(find.text('Your devices. Connected.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close pairing'));
    await tester.pumpAndSettle();
    controller.setConnected(false);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('only incoming transfers create notifications', () async {
    final system = SystemIntegration();
    final incoming = TransferItem(
      id: 'new-text',
      kind: TransferKind.text,
      direction: TransferDirection.incoming,
      createdAt: DateTime.now(),
      text: 'Hello phone',
    );
    await system.showReceived(
      incoming.copyWith(direction: TransferDirection.outgoing),
    );
    expect(calls, isEmpty);
    await system.showReceived(incoming);
    expect(calls.single.method, 'notify');
    expect(calls.single.arguments['body'], 'Hello phone');
    expect(calls.single.arguments['title'], 'Text received');
  });

  test('notification failures do not interrupt transfers', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemIntegration.channel, (_) async {
          throw PlatformException(
            code: 'denied',
            message: 'Notifications disabled',
          );
        });
    final system = SystemIntegration();
    await system.showReceived(
      TransferItem(
        id: 'file',
        kind: TransferKind.file,
        direction: TransferDirection.incoming,
        createdAt: DateTime.now(),
        fileName: 'photo.jpg',
      ),
    );
    expect(system.lastError, 'Notifications disabled');
  });

  testWidgets(
    'pairing hides form, notification opens inbox, unpair restores form',
    (tester) async {
      tester.view.physicalSize = const Size(390, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = PhoneController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(CpShareApp(controller: controller));
      await tester.pumpAndSettle();
      expect(find.text('Connect to PC'), findsOneWidget);
      controller.pairForTest();
      await tester.pumpAndSettle();
      expect(find.text('Connect to PC'), findsNothing);
      expect(find.byType(NavigationDestination), findsNothing);
      expect(find.text('Conversation'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byTooltip('Connection & quick access'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      controller.system.onOpenInbox!();
      await tester.pumpAndSettle();
      expect(find.text('Conversation'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byTooltip('Connection & quick access'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpair device'));
      await tester.pumpAndSettle();
      expect(find.text('Connect to PC'), findsOneWidget);
      expect(find.byType(NavigationDestination), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
