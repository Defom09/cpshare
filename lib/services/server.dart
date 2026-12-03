import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/transfer_item.dart';
import 'discovery.dart';
import 'storage.dart';

typedef TransferListener = void Function(TransferItem item);
typedef ConnectionListener = void Function(int clientCount);

/// Local HTTP + WebSocket server that runs on the Fedora desktop.
class ShareServer {
  ShareServer({
    required this.token,
    StorageService? storage,
    this.port = kSharePort,
  }) : _storage = storage ?? StorageService();

  final String token;
  final int port;
  final StorageService _storage;
  final _uuid = const Uuid();

  HttpServer? _http;
  final List<WebSocketChannel> _sockets = [];
  final List<TransferItem> inbox = [];
  final Map<String, File> _files = {};

  final _transferController = StreamController<TransferItem>.broadcast();
  final _connectionController = StreamController<int>.broadcast();

  Stream<TransferItem> get transfers => _transferController.stream;
  Stream<int> get connectionChanges => _connectionController.stream;

  int get boundPort => _http?.port ?? port;

  bool get isRunning => _http != null;
  int get clientCount => _sockets.length;
  String get baseUrl => 'http://0.0.0.0:$port';

  void restoreHistory(List<TransferItem> items) {
    inbox
      ..clear()
      ..addAll(items);
    _files.clear();
    for (final item in items) {
      if (item.isMedia && item.localPath != null) {
        _files[item.id] = File(item.localPath!);
      }
    }
  }

  Future<void> start() async {
    if (_http != null) return;

    final router = Router()
      ..get('/health', _health)
      ..post('/pair', _pair)
      ..get('/inbox', _listInbox)
      ..post('/text', _postText)
      ..post('/upload', _upload)
      ..get('/download/<id>', _download)
      ..get('/ws', webSocketHandler(_onSocket));

    final handler = const Pipeline()
        .addMiddleware(_cors)
        .addHandler(router.call);

    _http = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  }

  Future<void> stop() async {
    for (final s in List<WebSocketChannel>.from(_sockets)) {
      await s.sink.close();
    }
    _sockets.clear();
    await _http?.close(force: true);
    _http = null;
    _connectionController.add(0);
  }

  Future<void> dispose() async {
    await stop();
    await _transferController.close();
    await _connectionController.close();
  }

  /// Host UI sends text to connected phones (and local inbox).
  Future<TransferItem> sendText(String text) async {
    final item = TransferItem(
      id: _uuid.v4(),
      kind: TransferKind.text,
      direction: TransferDirection.outgoing,
      createdAt: DateTime.now(),
      text: text,
    );
    _add(item);
    _broadcast({
      'type': 'transfer',
      'item': item.toJson(includeLocalPath: false),
    });
    return item;
  }

  /// Host UI sends a local file to connected phones.
  Future<TransferItem> sendFile(File file, {String? displayName}) async {
    final name = displayName ?? p.basename(file.path);
    final mime = lookupMimeType(file.path) ?? 'application/octet-stream';
    final bytes = await file.readAsBytes();
    final saved = await _storage.saveBytes(
      fileName: name,
      bytes: bytes,
      toInbox: false,
    );
    final kind = mime.startsWith('image/')
        ? TransferKind.image
        : TransferKind.file;
    final item = TransferItem(
      id: _uuid.v4(),
      kind: kind,
      direction: TransferDirection.outgoing,
      createdAt: DateTime.now(),
      fileName: name,
      mimeType: mime,
      localPath: saved.path,
      sizeBytes: bytes.length,
    );
    _files[item.id] = saved;
    _add(item);
    _broadcast({
      'type': 'transfer',
      'item': item.toJson(includeLocalPath: false),
    });
    return item;
  }

  Middleware get _cors => (inner) {
    return (request) async {
      if (request.method == 'OPTIONS') {
        return Response.ok('', headers: _corsHeaders);
      }
      final response = await inner(request);
      return response.change(headers: _corsHeaders);
    };
  };

  Map<String, String> get _corsHeaders => {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers':
        'Origin, Content-Type, Authorization, X-Token, X-Filename',
  };

  bool _authorized(Request request) {
    final header =
        request.headers['x-token'] ??
        request.headers['authorization']?.replaceFirst('Bearer ', '');
    if (header == token) return true;
    final q = request.url.queryParameters['token'];
    return q == token;
  }

  Response _health(Request request) {
    return Response.ok(
      jsonEncode({'ok': true, 'clients': clientCount, 'name': 'cp_share'}),
      headers: {'content-type': 'application/json'},
    );
  }

  Future<Response> _pair(Request request) async {
    final body =
        jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    final offered = body['token'] as String?;
    if (offered != token) {
      return Response.forbidden(
        jsonEncode({'ok': false, 'error': 'invalid token'}),
        headers: {'content-type': 'application/json'},
      );
    }
    return Response.ok(
      jsonEncode({'ok': true, 'port': port, 'message': 'paired'}),
      headers: {'content-type': 'application/json'},
    );
  }

  Response _listInbox(Request request) {
    if (!_authorized(request)) {
      return Response.forbidden('unauthorized');
    }
    return Response.ok(
      jsonEncode({
        'items': inbox.map((e) => e.toJson(includeLocalPath: false)).toList(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  Future<Response> _postText(Request request) async {
    if (!_authorized(request)) {
      return Response.forbidden('unauthorized');
    }
    final body =
        jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    final text = (body['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) {
      return Response.badRequest(body: 'empty text');
    }
    final item = TransferItem(
      id: _uuid.v4(),
      kind: TransferKind.text,
      direction: TransferDirection.incoming,
      createdAt: DateTime.now(),
      text: text,
    );
    _add(item);
    _broadcast({
      'type': 'transfer',
      'item': item.toJson(includeLocalPath: false),
    });
    return Response.ok(
      jsonEncode(item.toJson(includeLocalPath: false)),
      headers: {'content-type': 'application/json'},
    );
  }

  Future<Response> _upload(Request request) async {
    if (!_authorized(request)) {
      return Response.forbidden('unauthorized');
    }

    final contentType = request.headers['content-type'];
    if (contentType == null || !contentType.contains('multipart/form-data')) {
      // Fallback: raw body with X-Filename
      final fileName = request.headers['x-filename'] ?? 'upload.bin';
      final bytes = await request.read().expand((c) => c).toList();
      return _storeUpload(fileName, bytes, request.headers['content-type']);
    }

    final boundary = MediaType.parse(contentType).parameters['boundary'];
    if (boundary == null) {
      return Response.badRequest(body: 'missing boundary');
    }

    final transformer = MimeMultipartTransformer(boundary);
    final parts = transformer.bind(request.read());

    String? fileName;
    List<int>? bytes;
    String? partMime;

    await for (final part in parts) {
      final disposition = part.headers['content-disposition'];
      if (disposition == null) {
        await part.drain<void>();
        continue;
      }
      final nameMatch = RegExp(r'name="([^"]+)"').firstMatch(disposition);
      final filenameMatch = RegExp(
        r'filename="([^"]+)"',
      ).firstMatch(disposition);
      final field = nameMatch?.group(1);
      if (filenameMatch != null || field == 'file') {
        fileName = filenameMatch?.group(1) ?? 'upload.bin';
        partMime = part.headers['content-type'];
        bytes = await part.expand((c) => c).toList();
      } else {
        await part.drain<void>();
      }
    }

    if (bytes == null || fileName == null) {
      return Response.badRequest(body: 'no file part');
    }
    return _storeUpload(fileName, bytes, partMime);
  }

  Future<Response> _storeUpload(
    String fileName,
    List<int> bytes,
    String? mimeHint,
  ) async {
    final mime =
        mimeHint ??
        lookupMimeType(fileName, headerBytes: bytes) ??
        'application/octet-stream';
    final saved = await _storage.saveBytes(fileName: fileName, bytes: bytes);
    final kind = mime.startsWith('image/')
        ? TransferKind.image
        : TransferKind.file;
    final item = TransferItem(
      id: _uuid.v4(),
      kind: kind,
      direction: TransferDirection.incoming,
      createdAt: DateTime.now(),
      fileName: fileName,
      mimeType: mime,
      localPath: saved.path,
      sizeBytes: bytes.length,
    );
    _files[item.id] = saved;
    _add(item);
    _broadcast({
      'type': 'transfer',
      'item': item.toJson(includeLocalPath: false),
    });
    return Response.ok(
      jsonEncode(item.toJson(includeLocalPath: false)),
      headers: {'content-type': 'application/json'},
    );
  }

  Future<Response> _download(Request request, String id) async {
    if (!_authorized(request)) {
      return Response.forbidden('unauthorized');
    }
    final file = _files[id];
    if (file == null || !await file.exists()) {
      // Try inbox item path
      final item = inbox.cast<TransferItem?>().firstWhere(
        (e) => e?.id == id,
        orElse: () => null,
      );
      if (item?.localPath == null) {
        return Response.notFound('not found');
      }
      final f = File(item!.localPath!);
      if (!await f.exists()) return Response.notFound('not found');
      final bytes = await f.readAsBytes();
      return Response.ok(
        bytes,
        headers: {
          'content-type': item.mimeType ?? 'application/octet-stream',
          'content-disposition':
              'attachment; filename="${item.fileName ?? p.basename(f.path)}"',
        },
      );
    }
    final item = inbox.cast<TransferItem?>().firstWhere(
      (e) => e?.id == id,
      orElse: () => null,
    );
    final bytes = await file.readAsBytes();
    return Response.ok(
      bytes,
      headers: {
        'content-type': item?.mimeType ?? 'application/octet-stream',
        'content-disposition':
            'attachment; filename="${item?.fileName ?? p.basename(file.path)}"',
      },
    );
  }

  void _onSocket(WebSocketChannel socket, String? protocol) {
    // Token is validated via query on upgrade path — shelf_web_socket
    // doesn't give us the request here easily, so we wait for an auth message.
    var authed = false;
    late final StreamSubscription sub;

    sub = socket.stream.listen(
      (message) async {
        if (message is! String) return;
        Map<String, dynamic> data;
        try {
          data = jsonDecode(message) as Map<String, dynamic>;
        } catch (_) {
          return;
        }

        if (!authed) {
          if (data['type'] == 'auth' && data['token'] == token) {
            authed = true;
            _sockets.add(socket);
            if (!_connectionController.isClosed) {
              _connectionController.add(clientCount);
            }
            socket.sink.add(
              jsonEncode({
                'type': 'auth_ok',
                'inbox': inbox
                    .map((e) => e.toJson(includeLocalPath: false))
                    .toList(),
              }),
            );
          } else {
            socket.sink.add(
              jsonEncode({'type': 'auth_fail', 'error': 'invalid token'}),
            );
            await socket.sink.close();
          }
          return;
        }

        if (data['type'] == 'text') {
          final text = (data['text'] as String?)?.trim() ?? '';
          if (text.isEmpty) return;
          final item = TransferItem(
            id: _uuid.v4(),
            kind: TransferKind.text,
            direction: TransferDirection.incoming,
            createdAt: DateTime.now(),
            text: text,
          );
          _add(item);
          _broadcast({
            'type': 'transfer',
            'item': item.toJson(includeLocalPath: false),
          });
        }
      },
      onDone: () {
        _sockets.remove(socket);
        if (!_connectionController.isClosed) {
          _connectionController.add(clientCount);
        }
        sub.cancel();
      },
      onError: (_) {
        _sockets.remove(socket);
        if (!_connectionController.isClosed) {
          _connectionController.add(clientCount);
        }
        sub.cancel();
      },
    );
  }

  void _add(TransferItem item) {
    inbox.insert(0, item);
    if (!_transferController.isClosed) {
      _transferController.add(item);
    }
  }

  void _broadcast(Map<String, dynamic> message) {
    final encoded = jsonEncode(message);
    for (final s in List<WebSocketChannel>.from(_sockets)) {
      try {
        s.sink.add(encoded);
      } catch (_) {
        _sockets.remove(s);
      }
    }
    if (!_connectionController.isClosed) {
      _connectionController.add(clientCount);
    }
  }
}
