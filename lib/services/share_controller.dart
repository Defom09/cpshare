import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transfer_item.dart';
import 'client.dart';
import 'discovery.dart';
import 'downloads.dart';
import 'server.dart';
import 'storage.dart';
import 'system_integration.dart';

enum AppRole { host, client }

enum ShareLinkState { idle, starting, online, offline, error }

/// Coordinates host server (desktop) or client (phone) modes.
class ShareController extends ChangeNotifier {
  ShareController({
    DiscoveryService? discovery,
    StorageService? storage,
    SystemIntegration? system,
    DownloadService? downloads,
  }) : _discovery = discovery ?? DiscoveryService(),
       _storage = storage ?? StorageService(),
       system = system ?? SystemIntegration(),
       downloads = downloads ?? DownloadService();

  final SystemIntegration system;
  final DownloadService downloads;
  int inboxRequests = 0;
  bool hasPairedDevice = false;
  Timer? _reconnectTimer;
  bool _disposed = false;
  StreamSubscription? _receivedSub;

  Future<void> initializeSystem() async {
    system.onOpenInbox = () {
      if (_disposed) return;
      inboxRequests++;
      notifyListeners();
    };
    await system.initialize();
    _syncSystem();
  }

  void _syncSystem() {
    if (_disposed) return;
    unawaited(
      system.setConnection(
        paired: !isHost && hasPairedDevice,
        online: isOnline,
      ),
    );
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (_disposed || isHost || !hasPairedDevice || pairing == null) return;
    _reconnectTimer = Timer(const Duration(seconds: 5), () async {
      if (_disposed || isOnline || pairing == null) return;
      await connectAsClient(pairing!);
    });
  }

  final DiscoveryService _discovery;
  final StorageService _storage;

  ShareServer? _server;
  ShareClient? _client;
  StreamSubscription? _transferSub;
  StreamSubscription? _statusSub;

  AppRole role = Platform.isAndroid ? AppRole.client : AppRole.host;
  ShareLinkState connectionState = ShareLinkState.idle;
  String? errorMessage;
  String token = DiscoveryService.generateToken();
  PairingPayload? pairing;
  int remoteClients = 0;
  bool busy = false;

  final List<TransferItem> items = [];
  Future<void> _historyWrite = Future<void>.value();

  void _saveHistory() {
    final snapshot = List<TransferItem>.of(items);
    _historyWrite = _historyWrite
        .then((_) => _storage.saveHistory(snapshot))
        .catchError((Object error) {
          debugPrint('Could not save conversation: $error');
        });
  }

  bool get isHost => role == AppRole.host;
  bool get isOnline => connectionState == ShareLinkState.online;

  Future<void> bootstrap() async {
    try {
      items.addAll(await _storage.loadHistory());
    } catch (error) {
      debugPrint('Could not restore conversation: $error');
    }
    final prefs = await SharedPreferences.getInstance();
    final savedToken = prefs.getString('host_token');
    if (savedToken != null && savedToken.isNotEmpty) {
      token = savedToken;
    } else if (isHost) {
      await prefs.setString('host_token', token);
    }

    final savedUrl = prefs.getString('client_url');
    final savedClientToken = prefs.getString('client_token');
    if (!isHost && savedUrl != null && savedClientToken != null) {
      hasPairedDevice = true;
      pairing = PairingPayload(baseUrl: savedUrl, token: savedClientToken);
      await connectAsClient(pairing!);
      return;
    }

    if (isHost) {
      await startHost();
    }
  }

  Future<void> startHost() async {
    role = AppRole.host;
    connectionState = ShareLinkState.starting;
    errorMessage = null;
    notifyListeners();

    await _teardownClient();
    await _teardownServer();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('host_token', token);

    pairing = await _discovery.buildPayload(token);
    _server = ShareServer(token: token, storage: _storage)
      ..restoreHistory(items);

    try {
      await _server!.start();
      _transferSub = _server!.transfers.listen(_onTransfer);
      _statusSub = _server!.connectionChanges.listen((count) {
        remoteClients = count;
        connectionState = count > 0
            ? ShareLinkState.online
            : ShareLinkState.offline;
        notifyListeners();
      });
      connectionState = ShareLinkState.offline;
      remoteClients = 0;
      notifyListeners();
    } catch (e) {
      connectionState = ShareLinkState.error;
      errorMessage = 'Could not start server on port $kSharePort: $e';
      notifyListeners();
    }
  }

  Future<void> refreshPairing() async {
    if (!isHost) return;
    pairing = await _discovery.buildPayload(token);
    notifyListeners();
  }

  Future<void> regenerateToken() async {
    if (!isHost) return;
    token = DiscoveryService.generateToken();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('host_token', token);
    await startHost();
  }

  Future<bool> connectAsClient(PairingPayload payload) async {
    _reconnectTimer?.cancel();
    role = AppRole.client;
    connectionState = ShareLinkState.starting;
    errorMessage = null;
    pairing = payload;
    notifyListeners();

    await _teardownServer();
    await _teardownClient();

    _client = ShareClient(
      baseUrl: payload.baseUrl,
      token: payload.token,
      storage: _storage,
      initialItems: items,
    );

    try {
      final ok = await _client!.pair();
      if (!ok) {
        connectionState = ShareLinkState.error;
        errorMessage = 'Pairing rejected — check the token.';
        notifyListeners();
        return false;
      }
      _receivedSub = _client!.received.listen(
        (item) => system.showReceived(item),
      );
      _transferSub = _client!.transfers.listen(_onTransfer);
      _statusSub = _client!.connectionStatus.listen((online) {
        if (online) hasPairedDevice = true;
        connectionState = online
            ? ShareLinkState.online
            : ShareLinkState.offline;
        _syncSystem();
        if (!online) _scheduleReconnect();
        notifyListeners();
      });

      await _client!.connectWs();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('client_url', payload.baseUrl);
      await prefs.setString('client_token', payload.token);

      connectionState = _client!.connected
          ? ShareLinkState.online
          : ShareLinkState.offline;
      notifyListeners();
      return true;
    } catch (e) {
      connectionState = ShareLinkState.error;
      errorMessage = 'Could not connect to ${payload.baseUrl}: $e';
      _scheduleReconnect();
      notifyListeners();
      return false;
    }
  }

  Future<bool> connectFromQr(String raw) async {
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final payload = PairingPayload.fromJson(json);
      return connectAsClient(payload);
    } catch (e) {
      errorMessage = 'Invalid QR code.';
      connectionState = ShareLinkState.error;
      notifyListeners();
      return false;
    }
  }

  Future<bool> connectManual({
    required String host,
    required String tokenValue,
    int port = kSharePort,
  }) async {
    try {
      final value = host.trim();
      if (value.isEmpty || tokenValue.trim().isEmpty) {
        throw const FormatException('Enter the PC address and token.');
      }
      final uri = Uri.parse(value.contains('://') ? value : 'http://$value');
      if (!['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          (uri.path.isNotEmpty && uri.path != '/')) {
        throw const FormatException('Enter a valid PC address.');
      }
      final base = Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : port,
      ).toString();
      return connectAsClient(
        PairingPayload(baseUrl: base, token: tokenValue.trim()),
      );
    } on FormatException catch (error) {
      errorMessage = error.message;
      notifyListeners();
      return false;
    }
  }

  Future<void> disconnectClient() async {
    _reconnectTimer?.cancel();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('client_url');
    await prefs.remove('client_token');
    await _teardownClient();
    pairing = null;
    hasPairedDevice = false;
    connectionState = ShareLinkState.idle;
    _syncSystem();
    notifyListeners();
  }

  Future<bool> sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || busy) return false;
    busy = true;
    errorMessage = null;
    notifyListeners();
    try {
      if (!isOnline) throw StateError('Pair a device before sending.');
      if (isHost) {
        await _server?.sendText(trimmed);
      } else {
        await _client?.sendText(trimmed);
      }
      return true;
    } catch (e) {
      errorMessage = 'Send failed: $e';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> sendFile(File file, {String? displayName}) async {
    if (busy) return false;
    busy = true;
    errorMessage = null;
    notifyListeners();
    try {
      if (!isOnline) throw StateError('Pair a device before sending.');
      if (isHost) {
        await _server?.sendFile(file, displayName: displayName);
      } else {
        await _client?.sendFile(file, displayName: displayName);
      }
      return true;
    } catch (e) {
      errorMessage = 'File send failed: $e';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<TransferItem> ensureLocalFile(TransferItem item) async {
    if (item.localPath != null && await File(item.localPath!).exists()) {
      return item;
    }
    if (isHost || _client == null || !isOnline) {
      throw const FileSystemException(
        'File unavailable. Reconnect to the sending device.',
      );
    }
    final file = await _client!.downloadFile(item);
    final updated = item.copyWith(localPath: file.path);
    final index = items.indexWhere((entry) => entry.id == item.id);
    if (index >= 0) {
      items[index] = updated;
      _saveHistory();
    }
    if (!_disposed) notifyListeners();
    return updated;
  }

  Future<String?> downloadItem(TransferItem item) async =>
      downloads.save(await ensureLocalFile(item));

  void clearError() {
    errorMessage = null;
    notifyListeners();
  }

  void _onTransfer(TransferItem item) {
    if (items.any((e) => e.id == item.id)) return;
    items.insert(0, item);
    _saveHistory();
    if (isHost) unawaited(system.showReceived(item));
    notifyListeners();
  }

  Future<void> _teardownServer() async {
    await _transferSub?.cancel();
    await _statusSub?.cancel();
    _transferSub = null;
    _statusSub = null;
    await _server?.dispose();
    _server = null;
  }

  Future<void> _teardownClient() async {
    await _receivedSub?.cancel();
    _receivedSub = null;
    await _transferSub?.cancel();
    await _statusSub?.cancel();
    _transferSub = null;
    _statusSub = null;
    await _client?.dispose();
    _client = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    system.onOpenInbox = null;
    // Fire-and-forget teardown; ChangeNotifier.dispose is sync.
    _teardownServer();
    _teardownClient();
    super.dispose();
  }
}
