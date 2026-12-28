import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/constants.dart';
import '../models/peer_device.dart';
import 'device_identity.dart';

class DiscoveryService extends ChangeNotifier {
  static final DiscoveryService instance = DiscoveryService._internal();

  DiscoveryService._internal();

  RawDatagramSocket? _socket;
  Timer? _broadcastTimer;
  Timer? _cleanupTimer;
  Timer? _subnetProbeTimer;

  final Map<String, PeerDevice> _peers = {};
  final Set<String> _cachedPeerIps = {};
  bool _isRunning = false;
  bool _isTurboScanning = false;
  bool _isSubnetProbing = false;
  Timer? _turboTimer;

  bool get isRunning => _isRunning;
  bool get isTurboScanning => _isTurboScanning;
  List<PeerDevice> get onlinePeers => _peers.values.where((p) => p.isOnline).toList();
  List<PeerDevice> get allPeers => _peers.values.toList();

  /// High-speed discovery burst: sends beacons every 300ms for 5 seconds
  /// and initiates an immediate active subnet probe.
  void triggerTurboScan() {
    _turboTimer?.cancel();
    _broadcastPresence();
    triggerSubnetScan();

    _isTurboScanning = true;
    notifyListeners();

    int burstCount = 0;
    _turboTimer = Timer.periodic(const Duration(milliseconds: 300), (timer) {
      _broadcastPresence();
      burstCount++;
      if (burstCount >= 16) {
        timer.cancel();
        _isTurboScanning = false;
        notifyListeners();
      }
    });
  }

  Future<void> start() async {
    if (_isRunning) return;

    await _loadCachedPeerIps();

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        AppConstants.discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      _socket?.broadcastEnabled = true;

      // Join UDP Multicast group for routers that filter standard broadcast
      try {
        _socket?.multicastLoopback = false;
        _socket?.joinMulticast(InternetAddress(AppConstants.multicastAddress));
      } catch (e) {
        debugPrint('Multicast join note: $e');
      }

      _socket?.listen(
        (RawSocketEvent event) {
          if (event == RawSocketEvent.read) {
            _handleIncomingPacket();
          }
        },
        onError: (e) {
          debugPrint('Discovery socket error: $e');
        },
      );

      _isRunning = true;

      // Start periodic beacon
      _broadcastTimer = Timer.periodic(AppConstants.discoveryInterval, (_) {
        _broadcastPresence();
      });

      // Peer health check & cleanup timer (checks every 5s)
      _cleanupTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        _cleanupStalePeers();
      });

      // Background self-healing subnet prober when in standby (every 25s)
      _subnetProbeTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        if (onlinePeers.isEmpty) {
          triggerSubnetScan();
        }
      });

      // Immediate first broadcast and quick probe of cached peers
      _broadcastPresence();
      _probeCachedPeers();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to start DiscoveryService: $e');
    }
  }

  void stop() {
    _turboTimer?.cancel();
    _broadcastTimer?.cancel();
    _cleanupTimer?.cancel();
    _subnetProbeTimer?.cancel();
    _socket?.close();
    _socket = null;
    _isRunning = false;
    _peers.clear();
    notifyListeners();
  }

  /// Sends discovery beacons via:
  /// 1. Global broadcast (255.255.255.255)
  /// 2. Multicast group (239.255.255.250)
  /// 3. Directed subnet broadcast (x.x.x.255 for each active interface)
  /// 4. Direct unicast UDP to known peer IPs
  Future<void> _broadcastPresence() async {
    if (_socket == null) return;

    try {
      final identity = DeviceIdentity.instance;
      final payload = jsonEncode({
        'cluster_id': identity.clusterId,
        'device_id': identity.deviceId,
        'name': identity.deviceName,
        'platform': identity.platformName,
        'app_version': AppConstants.appVersion,
        'build_number': AppConstants.appBuildNumber,
        'tcp_port': AppConstants.p2pServerPort,
        'timestamp': DateTime.now().toUtc().millisecondsSinceEpoch,
      });

      final data = utf8.encode(payload);

      // 1. Global broadcast
      try {
        _socket?.send(data, InternetAddress('255.255.255.255'), AppConstants.discoveryPort);
      } catch (_) {}

      // 2. Multicast
      try {
        _socket?.send(data, InternetAddress(AppConstants.multicastAddress), AppConstants.discoveryPort);
      } catch (_) {}

      // 3. Subnet directed broadcasts for active network interfaces
      try {
        final interfaces = await NetworkInterface.list();
        for (final iface in interfaces) {
          for (final addr in iface.addresses) {
            if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
              final parts = addr.address.split('.');
              if (parts.length == 4) {
                final subnetBrd = '${parts[0]}.${parts[1]}.${parts[2]}.255';
                try {
                  _socket?.send(data, InternetAddress(subnetBrd), AppConstants.discoveryPort);
                } catch (_) {}
              }
            }
          }
        }
      } catch (_) {}

      // 4. Direct unicast to known/cached peer IPs
      for (final peerIp in _cachedPeerIps) {
        try {
          _socket?.send(data, InternetAddress(peerIp), AppConstants.discoveryPort);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('Error broadcasting presence: $e');
    }
  }

  void _handleIncomingPacket() {
    final datagram = _socket?.receive();
    if (datagram == null) return;

    try {
      final raw = utf8.decode(datagram.data);
      final map = jsonDecode(raw) as Map<String, dynamic>;

      final identity = DeviceIdentity.instance;
      final clusterId = map['cluster_id'] as String? ?? '';
      final deviceId = map['device_id'] as String? ?? '';

      // Ignore if different cluster or own device
      if (clusterId != identity.clusterId || deviceId == identity.deviceId) {
        return;
      }

      final senderIp = datagram.address.address;
      final tcpPort = map['tcp_port'] as int? ?? AppConstants.p2pServerPort;
      final name = map['name'] as String? ?? 'Peer $deviceId';
      final platform = map['platform'] as String? ?? 'unknown';
      final appVersion = map['app_version'] as String? ?? AppConstants.appVersion;
      final buildNumber = map['build_number'] as int? ?? AppConstants.appBuildNumber;

      _registerOrUpdatePeer(
        deviceId: deviceId,
        name: name,
        platform: platform,
        ip: senderIp,
        port: tcpPort,
        clusterId: clusterId,
        appVersion: appVersion,
        buildNumber: buildNumber,
      );
    } catch (e) {
      debugPrint('Error parsing incoming discovery packet: $e');
    }
  }

  void _registerOrUpdatePeer({
    required String deviceId,
    required String name,
    required String platform,
    required String ip,
    required int port,
    required String clusterId,
    required String appVersion,
    required int buildNumber,
  }) {
    final existing = _peers[deviceId];
    if (existing != null) {
      existing.lastSeen = DateTime.now();
      existing.isOnline = true;
      existing.appVersion = appVersion;
      existing.buildNumber = buildNumber;
      if (existing.ip != ip || existing.port != port) {
        _peers[deviceId] = existing.copyWith(ip: ip, port: port);
      }
    } else {
      _peers[deviceId] = PeerDevice(
        id: deviceId,
        name: name,
        platform: platform,
        ip: ip,
        port: port,
        clusterId: clusterId,
        appVersion: appVersion,
        buildNumber: buildNumber,
        lastSeen: DateTime.now(),
        isOnline: true,
      );
    }

    _rememberPeerIp(ip);
    notifyListeners();
  }

  /// Active Subnet Probing: Solves router client isolation & dropped UDP broadcasts.
  /// Probes local /24 subnet addresses via quick async TCP requests on port 41831 (/api/v1/ping).
  Future<void> triggerSubnetScan() async {
    if (_isSubnetProbing) return;
    _isSubnetProbing = true;

    try {
      await _probeCachedPeers();

      final interfaces = await NetworkInterface.list();
      final List<String> localIps = [];

      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            localIps.add(addr.address);
          }
        }
      }

      for (final localIp in localIps) {
        final parts = localIp.split('.');
        if (parts.length != 4) continue;
        final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
        final ownLastOctet = int.tryParse(parts[3]) ?? -1;

        // Probe /24 subnet in chunks of 24 concurrent probes
        const int chunkSize = 24;
        final List<int> hostOctets = List.generate(254, (i) => i + 1)
            .where((i) => i != ownLastOctet)
            .toList();

        for (int i = 0; i < hostOctets.length; i += chunkSize) {
          final end = (i + chunkSize < hostOctets.length) ? i + chunkSize : hostOctets.length;
          final chunk = hostOctets.sublist(i, end);

          await Future.wait(
            chunk.map((octet) => _probeHost('$prefix.$octet')),
            eagerError: false,
          );
        }
      }
    } catch (e) {
      debugPrint('Subnet probe error: $e');
    } finally {
      _isSubnetProbing = false;
    }
  }

  Future<void> _probeCachedPeers() async {
    for (final ip in _cachedPeerIps.toList()) {
      await _probeHost(ip);
    }
  }

  Future<void> _probeHost(String ip) async {
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 350);
    try {
      final uri = Uri.parse('http://$ip:${AppConstants.p2pServerPort}/api/v1/ping');
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(const Duration(milliseconds: 500));

      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        final map = jsonDecode(body) as Map<String, dynamic>;

        final identity = DeviceIdentity.instance;
        final clusterId = map['cluster_id'] as String? ?? '';
        final deviceId = map['device_id'] as String? ?? '';

        if (clusterId == identity.clusterId && deviceId.isNotEmpty && deviceId != identity.deviceId) {
          _registerOrUpdatePeer(
            deviceId: deviceId,
            name: map['name'] as String? ?? 'Peer $deviceId',
            platform: map['platform'] as String? ?? 'unknown',
            ip: ip,
            port: AppConstants.p2pServerPort,
            clusterId: clusterId,
            appVersion: map['app_version'] as String? ?? AppConstants.appVersion,
            buildNumber: map['build_number'] as int? ?? AppConstants.appBuildNumber,
          );

          // Direct unicast UDP beacon so they add us immediately too
          final payload = jsonEncode({
            'cluster_id': identity.clusterId,
            'device_id': identity.deviceId,
            'name': identity.deviceName,
            'platform': identity.platformName,
            'app_version': AppConstants.appVersion,
            'build_number': AppConstants.appBuildNumber,
            'tcp_port': AppConstants.p2pServerPort,
            'timestamp': DateTime.now().toUtc().millisecondsSinceEpoch,
          });
          try {
            _socket?.send(utf8.encode(payload), InternetAddress(ip), AppConstants.discoveryPort);
          } catch (_) {}
        }
      }
    } catch (_) {
      // Host unreachable or not a peer
    } finally {
      client.close(force: true);
    }
  }

  void _cleanupStalePeers() {
    final now = DateTime.now();
    bool changed = false;

    for (final peer in _peers.values) {
      if (peer.isOnline && now.difference(peer.lastSeen) > AppConstants.peerTimeout) {
        peer.isOnline = false;
        changed = true;
      }
    }

    if (changed) {
      notifyListeners();
    }
  }

  Future<void> _loadCachedPeerIps() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(AppConstants.prefCachedPeerIps) ?? [];
      _cachedPeerIps.addAll(list);
    } catch (_) {}
  }

  Future<void> _rememberPeerIp(String ip) async {
    if (ip == '127.0.0.1' || ip.isEmpty) return;
    if (_cachedPeerIps.add(ip)) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(AppConstants.prefCachedPeerIps, _cachedPeerIps.toList());
      } catch (_) {}
    }
  }

  /// Manually connect to a peer by IP (e.g. if user types IP into connect dialog)
  Future<bool> manuallyConnectPeer(String ip) async {
    _rememberPeerIp(ip);
    await _probeHost(ip);
    final found = _peers.values.any((p) => p.ip == ip && p.isOnline);
    return found;
  }
}
