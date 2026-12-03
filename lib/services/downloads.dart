import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/transfer_item.dart';
import 'system_integration.dart';

class DownloadService {
  DownloadService({Future<Directory?> Function()? downloadsDirectory})
    : _downloadsDirectory = downloadsDirectory ?? getDownloadsDirectory;

  final Future<Directory?> Function() _downloadsDirectory;

  Future<String?> save(TransferItem item) async {
    final source = File(item.localPath ?? '');
    if (item.localPath == null || !await source.exists()) {
      throw const FileSystemException(
        'File is unavailable. Reconnect and try again.',
      );
    }
    final name = safeFileName(item.fileName ?? p.basename(source.path));
    if (Platform.isAndroid) {
      try {
        return await SystemIntegration.channel
            .invokeMethod<String>('saveDownload', {
              'path': source.path,
              'name': name,
              'mime': item.mimeType ?? 'application/octet-stream',
            });
      } on PlatformException catch (error) {
        if (error.code != 'legacy_storage') rethrow;
        // Older Android versions use the system's Save As dialog.
        return FilePicker.platform.saveFile(
          dialogTitle: 'Save download',
          fileName: name,
          bytes: await source.readAsBytes(),
        );
      }
    }
    final base = await _downloadsDirectory();
    if (base == null) {
      throw const FileSystemException('Downloads folder unavailable.');
    }
    final directory = Directory(p.join(base.path, 'CP Share'));
    await directory.create(recursive: true);
    var destination = File(p.join(directory.path, name));
    var suffix = 1;
    while (await destination.exists()) {
      destination = File(
        p.join(
          directory.path,
          '${p.basenameWithoutExtension(name)} (${suffix++})${p.extension(name)}',
        ),
      );
    }
    await source.copy(destination.path);
    return destination.path;
  }

  static String safeFileName(String value) {
    final name = value.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_').trim();
    return name.isEmpty || name == '.' || name == '..' ? 'file.bin' : name;
  }
}
