import 'dart:io';

import 'package:cp_share/models/transfer_item.dart';
import 'package:cp_share/services/server.dart';
import 'package:cp_share/services/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class HistoryStorage extends StorageService {
  HistoryStorage(this.directory);
  final Directory directory;
  @override
  Future<Directory> inboxDir() async => directory;
}

void main() {
  test(
    'restored conversation retains downloadable files after restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('cp-history-test');
      addTearDown(() => dir.delete(recursive: true));
      final storage = HistoryStorage(dir);
      final file = await storage.saveBytes(
        fileName: 'notes.txt',
        bytes: [65, 66, 67],
      );
      final item = TransferItem(
        id: 'saved-file',
        kind: TransferKind.file,
        direction: TransferDirection.outgoing,
        createdAt: DateTime.now(),
        fileName: 'notes.txt',
        localPath: file.path,
        sizeBytes: 3,
      );
      await storage.saveHistory([item]);
      final restored = await HistoryStorage(dir).loadHistory();
      expect(restored.single.fileName, 'notes.txt');
      expect(restored.single.localPath, file.path);
      final server = ShareServer(token: 'TEST', port: 0, storage: storage)
        ..restoreHistory(restored);
      await server.start();
      addTearDown(server.dispose);
      final response = await http.get(
        Uri.parse('http://127.0.0.1:${server.boundPort}/download/saved-file'),
        headers: {'X-Token': 'TEST'},
      );
      expect(response.statusCode, 200);
      expect(response.bodyBytes, [65, 66, 67]);
    },
  );
}
