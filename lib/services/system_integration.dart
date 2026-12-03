import 'package:flutter/services.dart';

import '../models/transfer_item.dart';

/// Native notifications and quick access. Failures never interrupt transfers.
class SystemIntegration {
  static const channel = MethodChannel('local.cpshare/system');
  void Function()? onOpenInbox;
  String? lastError;

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      lastError = null;
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      lastError = error.message ?? 'System integration unavailable.';
      return null;
    }
  }

  Future<void> initialize() async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'openInbox') onOpenInbox?.call();
    });
    if (await _invoke<bool>('initialize') == true) onOpenInbox?.call();
  }

  Future<void> showReceived(TransferItem item) async {
    if (item.direction != TransferDirection.incoming) return;
    final title = switch (item.kind) {
      TransferKind.text => 'Text received',
      TransferKind.image => 'Image received',
      TransferKind.file => 'File received',
    };
    final body = item.kind == TransferKind.text
        ? item.text ?? ''
        : item.fileName ?? 'New file';
    await _invoke<void>('notify', {
      'id': item.id,
      'title': title,
      'body': body.length > 180 ? '${body.substring(0, 180)}…' : body,
    });
  }

  Future<void> setConnection({
    required bool paired,
    required bool online,
  }) async {
    await _invoke<void>('connection', {'paired': paired, 'online': online});
  }

  Future<String> addQuickAccess() async =>
      await _invoke<String>('addQuickAccess') ??
      lastError ??
      'Quick access is unavailable on this device.';

  Future<String> notificationSettings() async =>
      await _invoke<String>('notificationSettings') ??
      lastError ??
      'Manage CP Share notifications in your system settings.';

  Future<void> quit() => _invoke<void>('quit');
}
