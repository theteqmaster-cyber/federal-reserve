import 'package:flutter/material.dart';

import '../p2p/discovery_service.dart';
import '../p2p/sync_engine.dart';
import '../theme/theme.dart';
import '../../features/sync/sync_dialog.dart';

class P2PSyncPill extends StatelessWidget {
  const P2PSyncPill({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([DiscoveryService.instance, SyncEngine.instance]),
      builder: (context, _) {
        final onlinePeers = DiscoveryService.instance.onlinePeers;
        final isSyncing = SyncEngine.instance.isSyncing;
        final isTurbo = DiscoveryService.instance.isTurboScanning;

        Color pillColor;
        Color textColor;
        IconData icon;
        String text;

        if (isSyncing) {
          pillColor = VaultTheme.blue.withOpacity(0.15);
          textColor = VaultTheme.blue;
          icon = Icons.sync;
          text = 'Syncing...';
        } else if (onlinePeers.isNotEmpty) {
          pillColor = VaultTheme.emerald.withOpacity(0.15);
          textColor = VaultTheme.emerald;
          icon = Icons.wifi_tethering;
          text = '${onlinePeers.length} Peer${onlinePeers.length > 1 ? "s" : ""}';
        } else if (isTurbo) {
          pillColor = VaultTheme.gold.withOpacity(0.15);
          textColor = VaultTheme.gold;
          icon = Icons.radar;
          text = 'Turbo Scan';
        } else {
          pillColor = VaultTheme.surfaceElevated;
          textColor = VaultTheme.textMuted;
          icon = Icons.cloud_off_outlined;
          text = 'Mesh Standby';
        }

        return InkWell(
          onTap: () => showP2PSyncDialog(context),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: pillColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: textColor.withOpacity(0.3), width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSyncing)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: textColor),
                  )
                else
                  Icon(icon, size: 14, color: textColor),
                const SizedBox(width: 6),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
