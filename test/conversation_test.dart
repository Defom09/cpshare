import 'dart:io';

import 'package:cp_share/app.dart';
import 'package:cp_share/models/transfer_item.dart';
import 'package:cp_share/services/downloads.dart';
import 'package:cp_share/services/share_controller.dart';
import 'package:cp_share/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class ChatController extends ShareController {
  ChatController() {
    connectionState = ShareLinkState.online;
  }
  bool failSend = false;
  @override
  Future<bool> sendText(String text) async {
    if (failSend) {
      errorMessage = 'Connection lost. Try again.';
      notifyListeners();
      return false;
    }
    items.insert(
      0,
      TransferItem(
        id: 'sent',
        kind: TransferKind.text,
        direction: TransferDirection.outgoing,
        createdAt: DateTime.now(),
        text: text,
      ),
    );
    notifyListeners();
    return true;
  }
}

void main() {
  for (final width in [390.0, 1200.0]) {
    testWidgets('chat bubbles and message composer at $width', (tester) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = ChatController();
      addTearDown(controller.dispose);
      controller.items.addAll([
        TransferItem(
          id: 'out',
          kind: TransferKind.text,
          direction: TransferDirection.outgoing,
          createdAt: DateTime.now(),
          text: 'From this device',
        ),
        TransferItem(
          id: 'in',
          kind: TransferKind.text,
          direction: TransferDirection.incoming,
          createdAt: DateTime.now(),
          text: 'From the other device',
        ),
        TransferItem(
          id: 'file',
          kind: TransferKind.file,
          direction: TransferDirection.incoming,
          createdAt: DateTime.now(),
          fileName: 'project-notes.pdf',
          sizeBytes: 2345,
        ),
      ]);
      await tester.pumpWidget(CpShareApp(controller: controller));
      await tester.pumpAndSettle();
      expect(find.text('From this device'), findsOneWidget);
      expect(find.text('From the other device'), findsOneWidget);
      final outgoing = tester.getRect(find.byKey(const ValueKey('bubble-out')));
      final incoming = tester.getRect(find.byKey(const ValueKey('bubble-in')));
      expect(outgoing.right, greaterThan(incoming.right));
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.byType(MessageBubble), findsNWidgets(3));
      await tester.enterText(find.byType(TextField), 'A new message');
      controller.failSend = true;
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(
        find.text('A new message'),
        findsOneWidget,
        reason: 'Failed send keeps draft',
      );
      expect(controller.items.length, 3);
      controller.failSend = false;
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(controller.items.first.text, 'A new message');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test(
    'downloads copy actual bytes and never overwrite existing names',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'cp-download-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/source');
      await source.writeAsBytes([0, 1, 2, 255]);
      final downloads = DownloadService(
        downloadsDirectory: () async => directory,
      );
      final item = TransferItem(
        id: 'download',
        kind: TransferKind.file,
        direction: TransferDirection.incoming,
        createdAt: DateTime.now(),
        fileName: 'report.pdf',
        localPath: source.path,
      );
      final first = await downloads.save(item);
      final second = await downloads.save(item);
      expect(first, endsWith('/CP Share/report.pdf'));
      expect(second, endsWith('/CP Share/report (1).pdf'));
      expect(await File(first!).readAsBytes(), [0, 1, 2, 255]);
      expect(await File(second!).readAsBytes(), [0, 1, 2, 255]);
      expect(DownloadService.safeFileName('../report.pdf'), '.._report.pdf');
      expect(DownloadService.safeFileName('..'), 'file.bin');
      await source.delete();
      await expectLater(
        downloads.save(item),
        throwsA(isA<FileSystemException>()),
      );
    },
  );
}
