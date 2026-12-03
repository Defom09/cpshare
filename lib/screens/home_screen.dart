import 'dart:io';

import 'package:flutter/material.dart';

import '../services/share_controller.dart';
import 'conversation_screen.dart';
import 'pair_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final ShareController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  ShareController get c => widget.controller;
  int _inboxRequests = 0;
  bool _wasOnline = false;

  bool get _pairedPhone => !c.isHost && c.hasPairedDevice;

  @override
  void initState() {
    super.initState();
    if (_pairedPhone || c.isOnline) _index = 1;
    _wasOnline = c.isOnline;
    _inboxRequests = c.inboxRequests;
    c.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) c.initializeSystem();
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {
      if ((_pairedPhone || (c.isOnline && !_wasOnline)) && _index == 0) {
        _index = 1;
      }
      _wasOnline = c.isOnline;
      if (c.inboxRequests != _inboxRequests) {
        _inboxRequests = c.inboxRequests;
        _index = 1;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
        });
      }
    });
  }

  @override
  void dispose() {
    c.removeListener(_onControllerChanged);
    super.dispose();
  }

  Future<void> _showSettings() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AnimatedBuilder(
        animation: c,
        builder: (context, _) => AlertDialog(
          title: const Text('Connection & quick access'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    c.isOnline
                        ? 'Connected · Ready to share'
                        : 'Waiting for a connection',
                  ),
                  if (c.isHost) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                        showDialog<void>(
                          context: this.context,
                          builder: (context) => Dialog(
                            child: SizedBox(
                              width: 560,
                              height: 680,
                              child: Column(
                                children: [
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: IconButton(
                                      tooltip: 'Close pairing',
                                      icon: const Icon(Icons.close),
                                      onPressed: () => Navigator.pop(context),
                                    ),
                                  ),
                                  Expanded(child: PairScreen(controller: c)),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Pair another device'),
                    ),
                  ],
                  if (!c.isHost && c.pairing != null) ...[
                    const SizedBox(height: 8),
                    Text(c.pairing!.baseUrl),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await c.disconnectClient();
                        if (!mounted) return;
                        setState(() => _index = 0);
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      },
                      icon: const Icon(Icons.link_off),
                      label: const Text('Unpair device'),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () async {
                      final message = await c.system.addQuickAccess();
                      if (!mounted) return;
                      ScaffoldMessenger.of(
                        this.context,
                      ).showSnackBar(SnackBar(content: Text(message)));
                    },
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    label: const Text('Add to Quick Settings'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final message = await c.system.notificationSettings();
                      if (!mounted) return;
                      ScaffoldMessenger.of(
                        this.context,
                      ).showSnackBar(SnackBar(content: Text(message)));
                    },
                    icon: const Icon(Icons.notifications_outlined),
                    label: const Text('Notification settings'),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    c.isHost
                        ? 'Closing the window keeps CP Share ready to receive. Open it again from Quick Settings or your app launcher.'
                        : 'While paired, CP Share stays available in the background. Tap a received notification to open the conversation.',
                  ),
                  if (Platform.isLinux) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: c.system.quit,
                      child: const Text('Quit CP Share'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final hidePair = _pairedPhone || (c.isHost && c.isOnline);
        final pages = [
          hidePair ? const SizedBox.shrink() : PairScreen(controller: c),
          ConversationScreen(controller: c),
        ];
        return Scaffold(
          appBar: AppBar(
            title: const Text('CP Share'),
            actions: [
              IconButton(
                tooltip: 'Connection & quick access',
                onPressed: _showSettings,
                icon: const Icon(Icons.tune_rounded),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _StatusChip(controller: c),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final content = Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: IndexedStack(
                    index: hidePair ? 1 : _index,
                    children: pages,
                  ),
                ),
              );
              if (constraints.maxWidth < 760 || hidePair) return content;
              return Row(
                children: [
                  NavigationRail(
                    extended: constraints.maxWidth >= 1050,
                    minExtendedWidth: 210,
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    selectedIndex: _index,
                    onDestinationSelected: (i) => setState(() => _index = i),
                    leading: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Icon(Icons.devices_rounded, size: 32),
                    ),
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.qr_code_2),
                        label: Text('Pair devices'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.chat_bubble_outline_rounded),
                        label: Text('Chat'),
                      ),
                    ],
                  ),
                  Expanded(child: content),
                ],
              );
            },
          ),
          bottomNavigationBar:
              hidePair || MediaQuery.sizeOf(context).width >= 760
              ? null
              : NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.qr_code_2),
                      label: 'Pair',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.chat_bubble_outline_rounded),
                      label: 'Chat',
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.controller});

  final ShareController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = switch (controller.connectionState) {
      ShareLinkState.online => ('Connected', theme.colorScheme.primary),
      ShareLinkState.offline => (
        controller.isHost ? 'Waiting' : 'Offline',
        theme.colorScheme.tertiary,
      ),
      ShareLinkState.starting => ('Starting…', theme.colorScheme.outline),
      ShareLinkState.error => ('Error', theme.colorScheme.error),
      ShareLinkState.idle => ('Idle', theme.colorScheme.outline),
    };

    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(Icons.circle, size: 10, color: color),
      label: Text(label),
    );
  }
}
