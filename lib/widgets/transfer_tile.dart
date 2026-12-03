import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import '../models/transfer_item.dart';

class TransferTile extends StatelessWidget {
  const TransferTile({super.key, required this.item});

  final TransferItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isOut = item.direction == TransferDirection.outgoing;
    final icon = switch (item.kind) {
      TransferKind.text => Icons.short_text_rounded,
      TransferKind.image => Icons.image_outlined,
      TransferKind.file => Icons.insert_drive_file_outlined,
    };

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: isOut
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.secondaryContainer,
        child: Icon(icon, size: 20),
      ),
      title: Text(
        item.kind == TransferKind.text
            ? (item.text ?? '')
            : (item.fileName ?? 'File'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          isOut ? 'Sent' : 'Received',
          _time(item.createdAt),
          if (item.sizeBytes != null) _size(item.sizeBytes!),
        ].join(' · '),
      ),
      trailing: item.kind == TransferKind.text
          ? IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: item.text ?? ''));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied to clipboard')),
                  );
                }
              },
            )
          : IconButton(
              tooltip: 'Open',
              icon: const Icon(Icons.open_in_new_rounded),
              onPressed: item.localPath == null
                  ? null
                  : () => OpenFilex.open(item.localPath!),
            ),
      onTap: () {
        if (item.kind == TransferKind.text) {
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Text'),
              content: SelectableText(item.text ?? ''),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
                FilledButton(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: item.text ?? ''),
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Copy'),
                ),
              ],
            ),
          );
        } else if (item.localPath != null &&
            File(item.localPath!).existsSync()) {
          OpenFilex.open(item.localPath!);
        }
      },
    );
  }

  String _time(DateTime dt) {
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
