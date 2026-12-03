import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import '../models/transfer_item.dart';
import '../services/share_controller.dart';

class MessageBubble extends StatefulWidget {
  const MessageBubble({
    super.key,
    required this.item,
    required this.controller,
  });
  final TransferItem item;
  final ShareController controller;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  bool _working = false;
  String? _savedTo;

  Future<void> _perform(Future<void> Function() action) async {
    setState(() => _working = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not complete action: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _download() => _perform(() async {
    final destination = await widget.controller.downloadItem(widget.item);
    if (!mounted || destination == null) return;
    setState(() => _savedTo = destination);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Saved to $destination')));
  });

  Future<void> _open() => _perform(() async {
    final item = await widget.controller.ensureLocalFile(widget.item);
    if (!mounted) return;
    if (item.kind == TransferKind.image) {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              title: Text(item.fileName ?? 'Image'),
              leading: IconButton(
                tooltip: 'Close preview',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            body: Center(
              child: InteractiveViewer(
                minScale: .5,
                maxScale: 5,
                child: Image.file(
                  File(item.localPath!),
                  errorBuilder: (_, _, _) =>
                      const Text('Image preview unavailable.'),
                ),
              ),
            ),
          ),
        ),
      );
    } else if (Platform.isLinux) {
      final result = await Process.run('xdg-open', [item.localPath!]);
      if (result.exitCode != 0) {
        throw StateError(
          'No application could open this file. Download it to open manually.',
        );
      }
    } else {
      final result = await OpenFilex.open(item.localPath!);
      if (result.type != ResultType.done) throw StateError(result.message);
    }
  });

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final outgoing = item.direction == TransferDirection.outgoing;
    final theme = Theme.of(context);
    final color = outgoing ? const Color(0xFF193C35) : const Color(0xFF1B2530);
    final time = TimeOfDay.fromDateTime(
      item.createdAt.toLocal(),
    ).format(context);
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(540, constraints.maxWidth * .88),
          ),
          child: Container(
            key: ValueKey('bubble-${item.id}'),
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 6),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(outgoing ? 18 : 4),
                bottomRight: Radius.circular(outgoing ? 4 : 18),
              ),
              border: Border.all(color: Colors.white.withValues(alpha: .04)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.kind == TransferKind.text)
                  SelectableText(
                    item.text ?? '',
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                  )
                else ...[
                  if (item.kind == TransferKind.image &&
                      item.localPath != null) ...[
                    Semantics(
                      label: 'Preview ${item.fileName ?? 'image'}',
                      button: true,
                      child: InkWell(
                        onTap: _working ? null : _open,
                        borderRadius: BorderRadius.circular(12),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            File(item.localPath!),
                            width: 320,
                            height: 210,
                            fit: BoxFit.cover,
                            cacheWidth: 800,
                            errorBuilder: (_, _, _) => const SizedBox(
                              width: 260,
                              height: 120,
                              child: Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  size: 40,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.kind == TransferKind.image
                            ? Icons.image_outlined
                            : Icons.description_outlined,
                        color: theme.colorScheme.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.fileName ?? 'File',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (item.sizeBytes != null)
                              Text(
                                _size(item.sizeBytes!),
                                style: theme.textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: _working ? null : _download,
                        icon: Icon(
                          _savedTo == null
                              ? Icons.download_rounded
                              : Icons.download_done_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _savedTo == null ? 'Download' : 'Download again',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _working ? null : _open,
                        icon: Icon(
                          item.kind == TransferKind.image
                              ? Icons.zoom_in
                              : Icons.open_in_new,
                          size: 18,
                        ),
                        label: Text(
                          item.kind == TransferKind.image ? 'View' : 'Open',
                        ),
                      ),
                    ],
                  ),
                  if (_working)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: LinearProgressIndicator(),
                    ),
                ],
                Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      '${outgoing ? 'Sent' : 'Received'} · $time',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: const Color(0xFFB0C0C3),
                      ),
                    ),
                    if (outgoing) ...[
                      const SizedBox(width: 5),
                      const Icon(
                        Icons.check,
                        size: 14,
                        color: Color(0xFF85E0C3),
                      ),
                    ],
                    if (item.kind == TransferKind.text)
                      IconButton(
                        tooltip: 'Copy message',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.copy_rounded, size: 14),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: item.text ?? ''),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Message copied')),
                            );
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
