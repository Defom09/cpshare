import 'dart:convert';
import 'dart:io';

import 'package:cp_share/models/transfer_item.dart';
import 'package:cp_share/services/client.dart';
import 'package:cp_share/services/server.dart';
import 'package:cp_share/services/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class TestStorage extends StorageService {
  TestStorage(this.directory);
  final Directory directory;
  @override
  Future<Directory> inboxDir() async => directory;
  @override
  Future<Directory> uploadsDir() async => directory;
}

void main() {
  test('pairing, history, bidirectional text and multipart files', () async {
    final directory = await Directory.systemTemp.createTemp('cp-share-test');
    final server = ShareServer(
      token: 'TEST1234',
      port: 0,
      storage: TestStorage(directory),
    );
    await server.start();
    final url = 'http://127.0.0.1:${server.boundPort}';
    final client = ShareClient(
      baseUrl: url,
      token: 'TEST1234',
      storage: TestStorage(directory),
    );
    final receivedAlerts = <TransferItem>[];
    final alertSubscription = client.received.listen(receivedAlerts.add);
    addTearDown(() async {
      await alertSubscription.cancel();
      await client.dispose();
      await server.dispose();
      await directory.delete(recursive: true);
    });
    expect((await http.get(Uri.parse('$url/inbox'))).statusCode, 403);
    final wrong = ShareClient(baseUrl: url, token: 'wrong');
    expect(await wrong.pair(), false);
    await wrong.dispose();
    await server.sendText('Before connection');
    final history = client.transfers.first;
    expect(await client.pair(), true);
    await client.connectWs();
    expect(client.connected, true);
    expect((await history).text, 'Before connection');
    expect(
      receivedAlerts,
      isEmpty,
      reason: 'History must not trigger new notifications',
    );
    final incoming = client.transfers.firstWhere(
      (item) => item.text == 'From desktop',
    );
    await server.sendText('From desktop');
    expect((await incoming).direction, TransferDirection.incoming);
    await client.sendText('From phone');
    expect(server.inbox.first.text, 'From phone');
    expect(client.inbox.where((item) => item.text == 'From phone').length, 1);
    expect(client.inbox.first.direction, TransferDirection.outgoing);
    expect(receivedAlerts.map((item) => item.text), ['From desktop']);
    final file = File('${directory.path}/sample.txt');
    await file.writeAsString('File transfer content');
    final uploaded = await client
        .sendFile(file)
        .timeout(const Duration(seconds: 10));
    expect(uploaded.fileName, 'sample.txt');
    final inboxResponse = await http.get(
      Uri.parse('$url/inbox'),
      headers: {'X-Token': 'TEST1234'},
    );
    final remoteItems =
        (jsonDecode(inboxResponse.body) as Map<String, dynamic>)['items']
            as List;
    expect(
      remoteItems.every((item) => !(item as Map).containsKey('localPath')),
      isTrue,
      reason:
          'Network metadata must not disclose private host filesystem paths',
    );
    expect(
      server.inbox.first.toJson()['localPath'],
      isNotNull,
      reason: 'Local history must retain attachment paths',
    );
    expect(
      await File(server.inbox.first.localPath!).readAsString(),
      'File transfer content',
    );
    final received = client.transfers.firstWhere(
      (item) => item.fileName == 'desktop.txt',
    );
    await server.sendFile(file, displayName: 'desktop.txt');
    final downloaded = await received.timeout(const Duration(seconds: 10));
    expect(
      await File(downloaded.localPath!).readAsString(),
      'File transfer content',
    );
  });
}
