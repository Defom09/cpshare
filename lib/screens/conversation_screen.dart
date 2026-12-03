import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/transfer_item.dart';
import '../services/share_controller.dart';
import '../widgets/message_bubble.dart';

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.controller});
  final ShareController controller;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  bool _dragging = false;
  bool _picking = false;
  int _count = 0;
  bool _newMessages = false;
  ShareController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _count = c.items.length;
    c.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    if (c.items.length > _count) {
      final follow =
          !_scroll.hasClients ||
          _scroll.offset < 120 ||
          c.items.first.direction == TransferDirection.outgoing;
      if (follow) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _latest());
      } else {
        _newMessages = true;
      }
    }
    _count = c.items.length;
    setState(() {});
  }

  void _latest() {
    if (!mounted || !_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
    if (_newMessages) setState(() => _newMessages = false);
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!c.isOnline || c.busy || _draft.text.trim().isEmpty) return;
    final text = _draft.text;
    if (await c.sendText(text) && mounted && _draft.text == text) {
      _draft.clear();
    }
  }

  Future<void> _pick(bool images) async {
    setState(() => _picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: images ? FileType.image : FileType.any,
      );
      if (result == null) return;
      for (final file in result.files) {
        if (file.path == null) {
          throw StateError('This file is not available on the device.');
        }
        if (!await c.sendFile(File(file.path!), displayName: file.name)) break;
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not attach file: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canSend = c.isOnline && !c.busy && !_picking;
    final content = Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(alpha: .4),
              ),
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  c.isHost ? Icons.phone_android : Icons.computer,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Conversation',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      c.isOnline
                          ? (c.isHost
                                ? 'Your phone · Connected'
                                : 'Your PC · Connected')
                          : 'Connect your devices to send messages',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (Platform.isLinux)
                Tooltip(
                  message: 'Drop files anywhere in the conversation',
                  child: Icon(
                    Icons.wifi_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: c.items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.forum_outlined,
                                size: 52,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(height: 20),
                              Text(
                                'Start a conversation',
                                style: theme.textTheme.titleLarge,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Text, photos and files. All in one place.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                        itemCount: c.items.length,
                        itemBuilder: (context, index) {
                          final item = c.items[index];
                          final previous = index + 1 < c.items.length
                              ? c.items[index + 1]
                              : null;
                          final showDate =
                              previous == null ||
                              !_sameDay(item.createdAt, previous.createdAt);
                          return Column(
                            key: ValueKey(item.id),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showDate)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  child: Center(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color:
                                            theme.colorScheme.surfaceContainer,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 6,
                                        ),
                                        child: Text(
                                          _dateLabel(item.createdAt),
                                          style: theme.textTheme.labelSmall,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              MessageBubble(item: item, controller: c),
                            ],
                          );
                        },
                      ),
              ),
              if (_newMessages)
                Positioned(
                  bottom: 12,
                  right: 16,
                  child: FilledButton.tonalIcon(
                    onPressed: _latest,
                    icon: const Icon(Icons.arrow_downward, size: 18),
                    label: const Text('New messages'),
                  ),
                ),
              if (_dragging)
                Positioned.fill(
                  child: ColoredBox(
                    color: theme.colorScheme.surface.withValues(alpha: .95),
                    child: Center(
                      child: Text(
                        canSend
                            ? 'Drop to send'
                            : 'Connect a device before sending',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (c.errorMessage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.errorMessage!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
                IconButton(
                  onPressed: c.clearError,
                  tooltip: 'Dismiss error',
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
        if (c.busy) const LinearProgressIndicator(minHeight: 2),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                PopupMenuButton<bool>(
                  tooltip: 'Attach',
                  enabled: canSend,
                  onSelected: _pick,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: true,
                      child: ListTile(
                        leading: Icon(Icons.image_outlined),
                        title: Text('Send image'),
                      ),
                    ),
                    PopupMenuItem(
                      value: false,
                      child: ListTile(
                        leading: Icon(Icons.attach_file),
                        title: Text('Send file'),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        control: true,
                      ): _send,
                    },
                    child: TextField(
                      controller: _draft,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Message',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _draft,
                  builder: (_, value, _) => IconButton.filled(
                    onPressed: canSend && value.text.trim().isNotEmpty
                        ? _send
                        : null,
                    tooltip: 'Send message',
                    icon: const Icon(Icons.send_rounded),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    if (!Platform.isLinux && !Platform.isWindows && !Platform.isMacOS) {
      return content;
    }
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) async {
        setState(() => _dragging = false);
        if (!canSend) return;
        for (final file in details.files) {
          if (!await c.sendFile(File(file.path))) break;
        }
      },
      child: content,
    );
  }

  bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal(), y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  String _dateLabel(DateTime date) {
    final now = DateTime.now();
    if (_sameDay(date, now)) return 'Today';
    if (_sameDay(date, DateTime(now.year, now.month, now.day - 1))) {
      return 'Yesterday';
    }
    return MaterialLocalizations.of(context).formatMediumDate(date.toLocal());
  }
}
