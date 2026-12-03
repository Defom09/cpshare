import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/share_controller.dart';
import '../widgets/drop_zone.dart';

class SendScreen extends StatefulWidget {
  const SendScreen({super.key, required this.controller});

  final ShareController controller;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  final _textCtrl = TextEditingController();

  ShareController get c => widget.controller;

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop =
        Platform.isLinux || Platform.isWindows || Platform.isMacOS;

    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Send something.',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              c.isHost
                  ? 'Send text or files to your paired phone.'
                  : 'Send text or files to your PC.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            if (!c.isOnline) ...[
              const ListTile(
                leading: Icon(Icons.link_off_rounded),
                title: Text('Pair a device to start sharing'),
                subtitle: Text('Both devices need to be on the same Wi-Fi.'),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _textCtrl,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Text',
                hintText: 'Type or paste something…',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: !c.isOnline || c.busy ? null : _sendText,
                icon: const Icon(Icons.send_rounded),
                label: const Text('Send text'),
              ),
            ),
            const SizedBox(height: 28),
            if (isDesktop)
              DropZone(
                onPaths: (paths) async {
                  for (final path in paths) {
                    if (!await c.sendFile(File(path))) return;
                  }
                  if (!mounted) return;
                  final messenger = ScaffoldMessenger.of(this.context);
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        paths.length == 1
                            ? 'Sent ${paths.first.split(Platform.pathSeparator).last}'
                            : 'Sent ${paths.length} files',
                      ),
                    ),
                  );
                },
              )
            else
              const SizedBox.shrink(),
            if (isDesktop) const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: !c.isOnline || c.busy
                      ? null
                      : () => _pick(imagesOnly: true),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('Send image'),
                ),
                FilledButton.tonalIcon(
                  onPressed: !c.isOnline || c.busy
                      ? null
                      : () => _pick(imagesOnly: false),
                  icon: const Icon(Icons.attach_file),
                  label: const Text('Send file'),
                ),
              ],
            ),
            if (c.busy) ...[
              const SizedBox(height: 20),
              const LinearProgressIndicator(),
            ],
            if (c.errorMessage != null) ...[
              const SizedBox(height: 16),
              Text(
                c.errorMessage!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _sendText() async {
    final text = _textCtrl.text;
    final sent = await c.sendText(text);
    if (!mounted) return;
    if (sent) {
      _textCtrl.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Text sent')));
    }
  }

  Future<void> _pick({required bool imagesOnly}) async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: imagesOnly ? FileType.image : FileType.any,
      withData: false,
    );
    if (result == null) return;
    for (final f in result.files) {
      if (f.path == null) continue;
      if (!await c.sendFile(File(f.path!), displayName: f.name)) return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.files.length == 1
              ? 'Sent ${result.files.first.name}'
              : 'Sent ${result.files.length} files',
        ),
      ),
    );
  }
}
