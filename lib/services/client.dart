import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/transfer_item.dart';
import 'storage.dart';

/// Phone (or any client) that connects to the desktop ShareServer.
class ShareClient {
  ShareClient({
    required this.baseUrl,
    required this.token,
    StorageService? storage,
    List<TransferItem> initialItems = const [],
  }) : _storage = storage ?? StorageService() {
    inbox.addAll(initialItems);
  }

  final String baseUrl;
  final String token;
  final StorageService _storage;

  WebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  final List<TransferItem> inbox = [];

  final _transferController = StreamController<TransferItem>.broadcast();
  final _receivedController = StreamController<TransferItem>.broadcast();
  Stream<TransferItem> get received => _receivedController.stream;

  final _statusController = StreamController<bool>.broadcast();

  Stream<TransferItem> get transfers => _transferController.stream;
  Stream<bool> get connectionStatus => _statusController.stream;

  bool connected = false;

  Uri get _root => Uri.parse(baseUrl);

  Future<bool> pair() async {
    final res = await http
        .post(
          _root.replace(path: '/pair'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'token': token}),
        )
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) return false;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return body['ok'] == true;
  }

  Future<bool> health() async {
    try {
      final res = await http
          .get(_root.replace(path: '/health'))
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> connectWs() async {
    await disconnectWs();
    final wsScheme = _root.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = _root.replace(scheme: wsScheme, path: '/ws');
    final authenticated = Completer<void>();
    _ws = WebSocketChannel.connect(wsUri);
    connected = false;

    _wsSub = _ws!.stream.listen(
      (message) async {
        if (message is! String) return;
        Map<String, dynamic> data;
        try {
          data = jsonDecode(message) as Map<String, dynamic>;
        } catch (_) {
          return;
        }

        switch (data['type']) {
          case 'auth_ok':
            connected = true;
            _statusController.add(true);
            if (!authenticated.isCompleted) authenticated.complete();
            final items = (data['inbox'] as List<dynamic>? ?? [])
                .cast<Map<String, dynamic>>()
                .map(TransferItem.fromJson)
                .toList();
            for (final item in items.reversed) {
              await _ingestRemote(item, fromHistory: true);
            }
          case 'auth_fail':
            connected = false;
            if (!authenticated.isCompleted) {
              authenticated.completeError(StateError('Pairing rejected'));
            }
            _statusController.add(false);
            await disconnectWs();
          case 'transfer':
            final raw = data['item'] as Map<String, dynamic>;
            final item = TransferItem.fromJson(raw);
            await _ingestRemote(item);
        }
      },
      onDone: () {
        connected = false;
        _statusController.add(false);
      },
      onError: (_) {
        connected = false;
        _statusController.add(false);
      },
    );

    _ws!.sink.add(jsonEncode({'type': 'auth', 'token': token}));
    await authenticated.future.timeout(const Duration(seconds: 5));
  }

  Future<void> disconnectWs() async {
    await _wsSub?.cancel();
    _wsSub = null;
    await _ws?.sink.close();
    _ws = null;
    connected = false;
    if (!_statusController.isClosed) {
      _statusController.add(false);
    }
  }

  Future<void> dispose() async {
    await disconnectWs();
    await _transferController.close();
    await _receivedController.close();
    await _statusController.close();
  }

  Future<TransferItem> sendText(String text) async {
    final res = await http.post(
      _root.replace(path: '/text'),
      headers: {'content-type': 'application/json', 'x-token': token},
      body: jsonEncode({'text': text}),
    );
    if (res.statusCode != 200) {
      throw HttpException('Failed to send text (${res.statusCode})');
    }
    final remote = TransferItem.fromJson(
      jsonDecode(res.body) as Map<String, dynamic>,
    );
    final item = remote.copyWith(direction: TransferDirection.outgoing);
    _addLocal(item);
    return item;
  }

  Future<TransferItem> sendFile(File file, {String? displayName}) async {
    final name = displayName ?? p.basename(file.path);
    final mime = lookupMimeType(file.path) ?? 'application/octet-stream';
    final uri = _root.replace(path: '/upload');

    final request = http.MultipartRequest('POST', uri)
      ..headers['x-token'] = token
      ..files.add(
        await http.MultipartFile.fromPath(
          'file',
          file.path,
          filename: name,
          contentType: MediaType.parse(mime),
        ),
      );

    final streamed = await request.send().timeout(const Duration(minutes: 5));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200) {
      throw HttpException('Upload failed (${streamed.statusCode}): $body');
    }

    final remote = TransferItem.fromJson(
      jsonDecode(body) as Map<String, dynamic>,
    );
    final localCopy = await _storage.copyIntoInbox(
      file.path,
      preferredName: name,
    );
    final item = remote.copyWith(
      localPath: localCopy.path,
      direction: TransferDirection.outgoing,
    );
    _addLocal(item);
    return item;
  }

  Future<File> downloadFile(TransferItem item) async {
    final response = await http
        .get(
          _root.replace(path: '/download/${item.id}'),
          headers: {'x-token': token},
        )
        .timeout(const Duration(minutes: 5));
    if (response.statusCode != 200) {
      throw HttpException(
        'File unavailable on the other device (${response.statusCode}).',
      );
    }
    return _storage.saveBytes(
      fileName: item.fileName ?? 'file.bin',
      bytes: response.bodyBytes,
    );
  }

  Future<void> _ingestRemote(
    TransferItem item, {
    bool fromHistory = false,
  }) async {
    if (inbox.any((e) => e.id == item.id)) return;

    TransferItem resolved = item.copyWith(
      clearLocalPath: true,
      direction: item.direction == TransferDirection.outgoing
          ? TransferDirection.incoming
          : TransferDirection.outgoing,
    );

    if (item.isMedia && item.id.isNotEmpty) {
      try {
        final saved = await downloadFile(item);
        resolved = resolved.copyWith(localPath: saved.path);
      } catch (_) {
        // Keep metadata even if download fails.
      }
    }

    if (!inbox.any((entry) => entry.id == item.id)) {
      _addLocal(resolved);
      if (!fromHistory &&
          resolved.direction == TransferDirection.incoming &&
          !_receivedController.isClosed) {
        _receivedController.add(resolved);
      }
    }
  }

  void _addLocal(TransferItem item, {bool notify = true}) {
    final existing = inbox.indexWhere((entry) => entry.id == item.id);
    if (existing >= 0) {
      inbox[existing] = item;
    } else {
      inbox.insert(0, item);
    }
    if (notify && !_transferController.isClosed) {
      _transferController.add(item);
    }
  }
}
