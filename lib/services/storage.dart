import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/transfer_item.dart';

class StorageService {
  Directory? _inbox;
  Directory? _uploads;

  Future<Directory> inboxDir() async {
    if (_inbox != null) return _inbox!;
    final base = await getApplicationSupportDirectory();
    _inbox = Directory(p.join(base.path, 'inbox'));
    if (!await _inbox!.exists()) {
      await _inbox!.create(recursive: true);
    }
    return _inbox!;
  }

  Future<Directory> uploadsDir() async {
    if (_uploads != null) return _uploads!;
    final base = await getApplicationSupportDirectory();
    _uploads = Directory(p.join(base.path, 'uploads'));
    if (!await _uploads!.exists()) {
      await _uploads!.create(recursive: true);
    }
    return _uploads!;
  }

  Future<File> saveBytes({
    required String fileName,
    required List<int> bytes,
    bool toInbox = true,
  }) async {
    final dir = toInbox ? await inboxDir() : await uploadsDir();
    final safe = _sanitize(fileName);
    var target = File(p.join(dir.path, safe));
    if (await target.exists()) {
      final stem = p.basenameWithoutExtension(safe);
      final ext = p.extension(safe);
      target = File(
        p.join(
          dir.path,
          '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext',
        ),
      );
    }
    await target.writeAsBytes(bytes, flush: true);
    return target;
  }

  Future<File> copyIntoInbox(String sourcePath, {String? preferredName}) async {
    final dir = await inboxDir();
    final name = _sanitize(preferredName ?? p.basename(sourcePath));
    var target = File(p.join(dir.path, name));
    if (await target.exists()) {
      final stem = p.basenameWithoutExtension(name);
      final ext = p.extension(name);
      target = File(
        p.join(
          dir.path,
          '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext',
        ),
      );
    }
    return File(sourcePath).copy(target.path);
  }

  Future<List<TransferItem>> loadHistory() async {
    final file = File(
      p.join((await inboxDir()).path, '.cp-share-history.json'),
    );
    if (!await file.exists()) return [];
    final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;
    return decoded
        .map((entry) => TransferItem.fromJson(entry as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveHistory(List<TransferItem> items) async {
    final path = p.join((await inboxDir()).path, '.cp-share-history.json');
    final pending = File('$path.tmp');
    await pending.writeAsString(
      jsonEncode(items.map((item) => item.toJson()).toList()),
      flush: true,
    );
    await pending.rename(path);
  }

  String _sanitize(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^\w.\- ()+]'), '_');
    return cleaned.isEmpty || cleaned == '.' || cleaned == '..'
        ? 'file.bin'
        : cleaned;
  }
}
