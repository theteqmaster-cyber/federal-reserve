import 'package:flutter/material.dart';

import '../../core/constants/constants.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/discovery_service.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';

void showP2PSyncDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (ctx) => const P2PSyncDialog(),
  );
}

class P2PSyncDialog extends StatefulWidget {
  const P2PSyncDialog({super.key});

  @override
  State<P2PSyncDialog> createState() => _P2PSyncDialogState();
}

class _P2PSyncDialogState extends State<P2PSyncDialog> {
  final TextEditingController _ipController = TextEditingController();
  bool _isConnectingManual = false;

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  Future<void> _manualConnect() async {
    final ip = _ipController.text.trim();
    if (ip.isEmpty) return;

    setState(() => _isConnectingManual = true);
    final success = await DiscoveryService.instance.manuallyConnectPeer(ip);
    setState(() => _isConnectingManual = false);

    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Connected to peer at $ip!')),
        );
        _ipController.clear();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not reach peer at $ip:${AppConstants.p2pServerPort}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: VaultTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: VaultTheme.border),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: VaultTheme.emerald.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.hub_outlined, color: VaultTheme.emerald, size: 20),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'P2P Sync Engine',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: VaultTheme.textPrimary),
                      ),
                    ],
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: VaultTheme.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Local Device Identity Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: VaultTheme.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: VaultTheme.border),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: VaultTheme.emerald.withOpacity(0.2),
                      child: Icon(
                        DeviceIdentity.instance.platformName == 'android'
                            ? Icons.phone_android
                            : Icons.laptop_mac,
                        color: VaultTheme.emerald,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            DeviceIdentity.instance.deviceName,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          Text(
                            'Platform: ${DeviceIdentity.instance.platformName.toUpperCase()} • Port: ${AppConstants.p2pServerPort}',
                            style: const TextStyle(color: VaultTheme.textSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Actions: Turbo Scan & Sync
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        DiscoveryService.instance.triggerTurboScan();
                        SyncEngine.instance.syncWithAllOnlinePeers();
                      },
                      icon: const Icon(Icons.radar, size: 18),
                      label: const Text('Turbo Scan & Sync'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Manual IP Connect
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ipController,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        hintText: 'Enter peer IP (e.g. 192.168.1.50)',
                        isDense: true,
                        prefixIcon: Icon(Icons.cable, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _isConnectingManual ? null : _manualConnect,
                    child: _isConnectingManual
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Connect'),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              const Text(
                'Discovered Peers',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: VaultTheme.textSecondary),
              ),
              const SizedBox(height: 8),

              // Peer List
              Expanded(
                child: AnimatedBuilder(
                  animation: DiscoveryService.instance,
                  builder: (context, _) {
                    final allPeers = DiscoveryService.instance.allPeers;

                    if (allPeers.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.wifi_find, size: 40, color: VaultTheme.textMuted.withOpacity(0.5)),
                            const SizedBox(height: 12),
                            const Text(
                              'Scanning local Wi-Fi mesh...',
                              style: TextStyle(color: VaultTheme.textMuted, fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Open Federal Reserve on your phone and laptop on the same network',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: VaultTheme.textMuted, fontSize: 11),
                            ),
                          ],
                        ),
                      );
                    }

                    return ListView.separated(
                      itemCount: allPeers.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final peer = allPeers[index];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: VaultTheme.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: peer.isOnline ? VaultTheme.emerald.withOpacity(0.5) : VaultTheme.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: peer.isOnline
                                    ? VaultTheme.emerald.withOpacity(0.2)
                                    : VaultTheme.surfaceHighlight,
                                child: Icon(
                                  peer.platform == 'android' ? Icons.phone_android : Icons.laptop,
                                  color: peer.isOnline ? VaultTheme.emerald : VaultTheme.textMuted,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          peer.name,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: peer.isOnline ? VaultTheme.emerald : VaultTheme.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      '${peer.ip}:${peer.port} • ${peer.isOnline ? "Online" : "Last seen recently"}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: peer.isOnline ? VaultTheme.textSecondary : VaultTheme.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Sync with this peer',
                                onPressed: peer.isOnline ? () => SyncEngine.instance.syncWithPeer(peer) : null,
                                icon: const Icon(Icons.sync, size: 20, color: VaultTheme.emerald),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),

              // Sync Status message at bottom
              AnimatedBuilder(
                animation: SyncEngine.instance,
                builder: (context, _) {
                  return Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: VaultTheme.background,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, size: 14, color: VaultTheme.textSecondary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            SyncEngine.instance.statusMessage,
                            style: const TextStyle(fontSize: 11, color: VaultTheme.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
