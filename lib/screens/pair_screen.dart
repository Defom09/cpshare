import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/discovery.dart';
import '../services/share_controller.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.controller});

  final ShareController controller;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _hostCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  bool _scanning = false;
  bool _connecting = false;

  ShareController get c => widget.controller;

  @override
  void dispose() {
    _hostCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        if (c.isHost) {
          return _HostPairBody(controller: c);
        }
        return _scanning ? _buildScanner() : _buildClientForm();
      },
    );
  }

  Widget _buildClientForm() {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('Connect to PC', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'Scan the QR code shown on your Fedora desktop, or enter the address manually.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => setState(() => _scanning = true),
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan QR code'),
        ),
        const SizedBox(height: 32),
        Text('Manual pairing', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        TextField(
          controller: _hostCtrl,
          decoration: const InputDecoration(
            labelText: 'PC address',
            hintText: '192.168.1.10 or 192.168.1.10:8787',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _tokenCtrl,
          decoration: const InputDecoration(
            labelText: 'Token',
            border: OutlineInputBorder(),
          ),
          textCapitalization: TextCapitalization.characters,
        ),
        const SizedBox(height: 16),
        FilledButton.tonal(
          onPressed: _connecting ? null : _manualConnect,
          child: _connecting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Connect'),
        ),
        if (c.errorMessage != null) ...[
          const SizedBox(height: 16),
          Text(
            c.errorMessage!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
      ],
    );
  }

  Widget _buildScanner() {
    return Column(
      children: [
        AppBar(
          title: const Text('Scan QR'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _scanning = false),
          ),
        ),
        Expanded(
          child: MobileScanner(
            onDetect: (capture) async {
              if (_connecting) return;
              final barcodes = capture.barcodes;
              if (barcodes.isEmpty) return;
              final raw = barcodes.first.rawValue;
              if (raw == null) return;
              setState(() => _connecting = true);
              final ok = await c.connectFromQr(raw);
              if (!mounted) return;
              setState(() {
                _connecting = false;
                if (ok) _scanning = false;
              });
              if (ok && mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Paired with PC')));
              }
            },
          ),
        ),
      ],
    );
  }

  Future<void> _manualConnect() async {
    setState(() => _connecting = true);
    await c.connectManual(host: _hostCtrl.text, tokenValue: _tokenCtrl.text);
    if (mounted) setState(() => _connecting = false);
  }
}

class _HostPairBody extends StatelessWidget {
  const _HostPairBody({required this.controller});

  final ShareController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final payload = controller.pairing;
    final qrData = payload?.toQrString();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Your devices. Connected.',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Keep both devices on the same Wi‑Fi. Open CP Share on Android and scan this code.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 28),
        Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: qrData == null
                  ? SizedBox(
                      width: 220,
                      height: 220,
                      child: Center(
                        child: Text(
                          'No LAN IP found.\nCheck Wi‑Fi.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    )
                  : QrImageView(
                      data: qrData,
                      size: 220,
                      backgroundColor: Colors.white,
                    ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        if (payload != null) ...[
          _InfoRow(
            label: 'Address',
            value: payload.baseUrl,
            onCopy: () => _copy(context, payload.baseUrl),
          ),
          const SizedBox(height: 8),
          _InfoRow(
            label: 'Token',
            value: controller.token,
            onCopy: () => _copy(context, controller.token),
          ),
        ],
        const SizedBox(height: 20),
        Text(
          '${controller.connectionState == ShareLinkState.error ? 'Server unavailable' : 'Ready to pair · Port $kSharePort'}'
          '${controller.remoteClients > 0 ? ' · ${controller.remoteClients} phone connected' : ''}',
          style: theme.textTheme.bodySmall,
        ),
        if (controller.errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            controller.errorMessage!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: controller.refreshPairing,
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh IP'),
            ),
            OutlinedButton.icon(
              onPressed: controller.regenerateToken,
              icon: const Icon(Icons.vpn_key_outlined),
              label: const Text('New token'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _copy(BuildContext context, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Copied')));
    }
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(label, style: Theme.of(context).textTheme.labelLarge),
        ),
        Expanded(child: SelectableText(value)),
        IconButton(
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded, size: 18),
          tooltip: 'Copy',
        ),
      ],
    );
  }
}
