import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

import '../constants/constants.dart';
import '../models/peer_device.dart';
import '../models/sync_event.dart';
import '../storage/blob_storage.dart';

class P2PClient {
  static final P2PClient instance = P2PClient._internal();

  P2PClient._internal();

  /// Pings peer to verify live connectivity and obtain latest sync state
  Future<Map<String, dynamic>?> ping(PeerDevice peer) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/ping');
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 4));

      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        return jsonDecode(body) as Map<String, dynamic>;
      }
    } catch (_) {
      // Peer unreachable
    } finally {
      client.close(force: true);
    }
    return null;
  }

  /// Fetches sync events from remote peer created after [sinceTimestamp]
  Future<List<SyncEvent>> fetchEvents(PeerDevice peer, int sinceTimestamp) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse(
        'http://${peer.ip}:${peer.port}/api/v1/sync/events?since=$sinceTimestamp&limit=500',
      );
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 15));

      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        final list = jsonDecode(body) as List<dynamic>;
        return list.map((item) => SyncEvent.fromMap(item as Map<String, dynamic>)).toList();
      }
    } catch (e) {
      debugPrint('Error fetching events from ${peer.name}: $e');
    } finally {
      client.close(force: true);
    }
    return [];
  }

  /// Pushes local sync events to remote peer
  Future<bool> pushEvents(PeerDevice peer, List<SyncEvent> events) async {
    if (events.isEmpty) return true;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/sync/events');
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;

      final body = jsonEncode(events.map((e) => e.toMap()).toList());
      request.write(body);

      final response = await request.close().timeout(const Duration(seconds: 15));
      return response.statusCode == HttpStatus.ok;
    } catch (e) {
      debugPrint('Error pushing events to ${peer.name}: $e');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads a picture blob from a peer by hash and saves into Content-Addressable Storage
  Future<bool> downloadBlob(
    PeerDevice peer,
    String hash, {
    void Function(double progress)? onProgress,
  }) async {
    if (hash.isEmpty) return false;

    // Skip if we already have it locally
    if (await BlobStorage.instance.hasBlob(hash)) {
      return true;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/blobs/download?hash=$hash');
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 60));

      if (response.statusCode != HttpStatus.ok) {
        return false;
      }

      final contentLength = response.contentLength;
      int receivedBytes = 0;
      final bytesBuilder = BytesBuilder();

      await for (final chunk in response) {
        bytesBuilder.add(chunk);
        receivedBytes += chunk.length;
        if (contentLength > 0 && onProgress != null) {
          onProgress((receivedBytes / contentLength).clamp(0.0, 1.0));
        }
      }

      final bytes = bytesBuilder.toBytes();
      final result = await BlobStorage.instance.storeBytes(bytes, knownHash: hash);
      return result.hash == hash;
    } catch (e) {
      debugPrint('Error downloading blob $hash from ${peer.name}: $e');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Uploads a local picture blob to a peer
  Future<bool> uploadBlob(PeerDevice peer, String hash) async {
    if (hash.isEmpty) return false;

    final file = await BlobStorage.instance.getBlobFile(hash);
    if (file == null || !await file.exists()) return false;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/blobs/upload');
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.binary;
      request.headers.set('X-File-Hash', hash);
      request.headers.contentLength = await file.length();

      await request.addStream(file.openRead());
      final response = await request.close().timeout(const Duration(seconds: 60));
      return response.statusCode == HttpStatus.created;
    } catch (e) {
      debugPrint('Error uploading blob $hash to ${peer.name}: $e');
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
