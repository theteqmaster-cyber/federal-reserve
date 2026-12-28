import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/constants.dart';
import '../database/database_helper.dart';
import '../models/peer_device.dart';
import '../storage/blob_storage.dart';
import 'device_identity.dart';
import 'discovery_service.dart';
import 'p2p_client.dart';

enum SyncStatus { idle, syncing, success, error }

class SyncEngine extends ChangeNotifier {
  static final SyncEngine instance = SyncEngine._internal();
  SyncStatus _status = SyncStatus.idle;
  String _statusMessage = 'Ready';
  DateTime? _lastSyncTime;
  final Set<String> _activeSyncPeers = {};
  Timer? _periodicSyncTimer;

  SyncStatus get status => _status;
  String get statusMessage => _statusMessage;
  DateTime? get lastSyncTime => _lastSyncTime;
  bool get isSyncing => _status == SyncStatus.syncing;

  SyncEngine._internal();

  void initialize() {
    // Listen to newly discovered peers
    DiscoveryService.instance.addListener(_onPeersChanged);

    // Periodic sync attempt every 15 seconds if peers are online
    _periodicSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      syncWithAllOnlinePeers();
    });
  }

  void disposeEngine() {
    _periodicSyncTimer?.cancel();
    DiscoveryService.instance.removeListener(_onPeersChanged);
  }

  void _onPeersChanged() {
    final online = DiscoveryService.instance.onlinePeers;
    if (online.isNotEmpty && _status != SyncStatus.syncing) {
      syncWithAllOnlinePeers();
    }
  }

  Future<void> syncWithAllOnlinePeers() async {
    final online = DiscoveryService.instance.onlinePeers;
    if (online.isEmpty) return;

    for (final peer in online) {
      if (!_activeSyncPeers.contains(peer.id)) {
        await syncWithPeer(peer);
      }
    }
  }

  Future<void> syncWithPeer(PeerDevice peer) async {
    if (_activeSyncPeers.contains(peer.id)) return;
    _activeSyncPeers.add(peer.id);

    _status = SyncStatus.syncing;
    _statusMessage = 'Syncing with ${peer.name}...';
    notifyListeners();

    try {
      // 1. Handshake & check peer's latest sync state
      final pingRes = await P2PClient.instance.ping(peer);
      if (pingRes == null) {
        _activeSyncPeers.remove(peer.id);
        _status = SyncStatus.idle;
        notifyListeners();
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final String watermarkKey = 'sync_watermark_${peer.id}';
      final int lastSyncedFromPeer = prefs.getInt(watermarkKey) ?? 0;

      // 2. Fetch remote events from peer since OUR last sync with THIS peer
      final remoteEvents = await P2PClient.instance.fetchEvents(peer, lastSyncedFromPeer);
      int appliedCount = 0;
      int maxReceivedTs = lastSyncedFromPeer;

      for (final event in remoteEvents) {
        final applied = await DatabaseHelper.instance.applyRemoteEvent(event);
        if (applied) appliedCount++;
        if (event.timestamp > maxReceivedTs) {
          maxReceivedTs = event.timestamp;
        }
      }

      if (maxReceivedTs > lastSyncedFromPeer) {
        await prefs.setInt(watermarkKey, maxReceivedTs);
      }

      // 3. Push our local events to peer that are newer than what we've pushed
      final String peerSentWatermarkKey = 'sync_pushed_watermark_${peer.id}';
      final int lastPushedToPeer = prefs.getInt(peerSentWatermarkKey) ?? 0;

      final myEventsToSend = await DatabaseHelper.instance.getEventsSince(timestamp: lastPushedToPeer);
      if (myEventsToSend.isNotEmpty) {
        // Filter out events that originally came from this peer to avoid echo loops
        final filtered = myEventsToSend.where((e) => e.originDeviceId != peer.id).toList();
        if (filtered.isNotEmpty) {
          await P2PClient.instance.pushEvents(peer, filtered);
          int maxPushedTs = lastPushedToPeer;
          for (final ev in filtered) {
            if (ev.timestamp > maxPushedTs) {
              maxPushedTs = ev.timestamp;
            }
          }
          await prefs.setInt(peerSentWatermarkKey, maxPushedTs);
        }
      }

      // 4. Check for missing pictures / CAS blobs and auto-download them
      await _checkAndSyncMissingBlobs(peer);

      _lastSyncTime = DateTime.now();
      _status = SyncStatus.success;
      _statusMessage = 'Synced with ${peer.name} ($appliedCount updates)';
      notifyListeners();
    } catch (e) {
      debugPrint('Sync failed with ${peer.name}: $e');
      _status = SyncStatus.error;
      _statusMessage = 'Sync error with ${peer.name}';
      notifyListeners();
    } finally {
      _activeSyncPeers.remove(peer.id);
      Future.delayed(const Duration(seconds: 4), () {
        if (_status != SyncStatus.syncing) {
          _status = SyncStatus.idle;
          notifyListeners();
        }
      });
    }
  }

  Future<void> _checkAndSyncMissingBlobs(PeerDevice peer) async {
    final prefs = await SharedPreferences.getInstance();
    final autoSync = prefs.getBool(AppConstants.prefAutoSyncBlobs) ?? true;
    if (!autoSync) return;

    // Collect all referenced image hashes across all tables
    final Set<String> allReferencedHashes = {};

    // 1. Inflows
    final inflows = await DatabaseHelper.instance.getAllInflows();
    for (final i in inflows) {
      if (i.receiptHash.isNotEmpty) allReferencedHashes.add(i.receiptHash);
    }

    // 2. Groceries
    final groceries = await DatabaseHelper.instance.getAllGroceryItems();
    for (final g in groceries) {
      if (g.photoHash.isNotEmpty) allReferencedHashes.add(g.photoHash);
    }

    // 3. Wardrobe
    final clothes = await DatabaseHelper.instance.getAllWardrobeItems();
    for (final c in clothes) {
      if (c.photoHash.isNotEmpty) allReferencedHashes.add(c.photoHash);
    }

    // 4. Wishlist
    final wishlist = await DatabaseHelper.instance.getAllWishlistItems();
    for (final w in wishlist) {
      if (w.photoHash.isNotEmpty) allReferencedHashes.add(w.photoHash);
    }

    // 5. Investments
    final investments = await DatabaseHelper.instance.getAllInvestments();
    for (final inv in investments) {
      if (inv.documentHash.isNotEmpty) allReferencedHashes.add(inv.documentHash);
    }

    // 6. Debtors
    final debtors = await DatabaseHelper.instance.getAllDebtors();
    for (final d in debtors) {
      if (d.agreementHash.isNotEmpty) allReferencedHashes.add(d.agreementHash);
    }

    // Download any missing blobs
    for (final hash in allReferencedHashes) {
      final hasLocally = await BlobStorage.instance.hasBlob(hash);
      if (!hasLocally) {
        _statusMessage = 'Downloading photo attachment...';
        notifyListeners();

        await P2PClient.instance.downloadBlob(peer, hash);
      }
    }
  }
}
