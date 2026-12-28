import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

import '../constants/constants.dart';
import '../database/database_helper.dart';
import '../models/sync_event.dart';
import '../storage/blob_storage.dart';
import 'device_identity.dart';

class P2PServer {
  static final P2PServer instance = P2PServer._internal();
  HttpServer? _server;
  bool _isRunning = false;

  bool get isRunning => _isRunning;

  P2PServer._internal();

  Future<void> start() async {
    if (_isRunning) return;

    try {
      _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        AppConstants.p2pServerPort,
      );

      _isRunning = true;
      debugPrint('Federal Reserve P2P Server listening on port ${AppConstants.p2pServerPort}');

      _server?.listen((HttpRequest request) async {
        try {
          await _handleRequest(request);
        } catch (e) {
          debugPrint('Error handling P2P request: $e');
          try {
            request.response.statusCode = HttpStatus.internalServerError;
            request.response.write(jsonEncode({'error': e.toString()}));
            await request.response.close();
          } catch (_) {}
        }
      });
    } catch (e) {
      debugPrint('Failed to start P2PServer: $e');
    }
  }

  void stop() {
    _server?.close(force: true);
    _server = null;
    _isRunning = false;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;
    final method = request.method;

    // CORS Headers
    request.response.headers.set('Access-Control-Allow-Origin', '*');
    request.response.headers.set('Access-Control-Allow-Methods', 'GET, POST, HEAD, OPTIONS');
    request.response.headers.set('Access-Control-Allow-Headers', '*');

    if (method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      return;
    }

    // Ping endpoint
    if (method == 'GET' && path == '/api/v1/ping') {
      final latestTs = await DatabaseHelper.instance.getLatestSyncTimestamp();
      final identity = DeviceIdentity.instance;

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'device_id': identity.deviceId,
        'name': identity.deviceName,
        'platform': identity.platformName,
        'cluster_id': identity.clusterId,
        'latest_sync_ts': latestTs,
        'app_version': AppConstants.appVersion,
        'build_number': AppConstants.appBuildNumber,
      }));
      await request.response.close();
      return;
    }

    // Fetch sync events since timestamp
    if (method == 'GET' && path == '/api/v1/sync/events') {
      final sinceStr = request.uri.queryParameters['since'] ?? '0';
      final limitStr = request.uri.queryParameters['limit'] ?? '200';
      final since = int.tryParse(sinceStr) ?? 0;
      final limit = int.tryParse(limitStr) ?? 200;

      final events = await DatabaseHelper.instance.getEventsSince(
        timestamp: since,
        limit: limit,
      );

      final list = events.map((e) => e.toMap()).toList();
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(list));
      await request.response.close();
      return;
    }

    // Receive pushed sync events
    if (method == 'POST' && path == '/api/v1/sync/events') {
      final bodyStr = await utf8.decodeStream(request);
      final list = jsonDecode(bodyStr) as List<dynamic>;

      int appliedCount = 0;
      for (final item in list) {
        final event = SyncEvent.fromMap(item as Map<String, dynamic>);
        final applied = await DatabaseHelper.instance.applyRemoteEvent(event);
        if (applied) appliedCount++;
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'applied_count': appliedCount}));
      await request.response.close();
      return;
    }

    // Download content-addressable blob (picture/receipt)
    if (method == 'GET' && path == '/api/v1/blobs/download') {
      final hash = request.uri.queryParameters['hash'] ?? '';
      if (hash.isEmpty) {
        request.response.statusCode = HttpStatus.badRequest;
        request.response.write(jsonEncode({'error': 'Missing hash parameter'}));
        await request.response.close();
        return;
      }

      final file = await BlobStorage.instance.getBlobFile(hash);
      if (file == null || !await file.exists()) {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write(jsonEncode({'error': 'Blob not found'}));
        await request.response.close();
        return;
      }

      final length = await file.length();
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.binary;
      request.response.headers.contentLength = length;
      await request.response.addStream(file.openRead());
      await request.response.close();
      return;
    }

    // Check blob existence
    if ((method == 'HEAD' || method == 'GET') && path == '/api/v1/blobs/check') {
      final hash = request.uri.queryParameters['hash'] ?? '';
      final has = await BlobStorage.instance.hasBlob(hash);
      request.response.statusCode = has ? HttpStatus.ok : HttpStatus.notFound;
      await request.response.close();
      return;
    }

    // Upload blob
    if (method == 'POST' && path == '/api/v1/blobs/upload') {
      final expectedHash = request.headers.value('X-File-Hash') ?? '';
      final bytesBuilder = BytesBuilder();

      await for (final chunk in request) {
        bytesBuilder.add(chunk);
      }

      final bytes = bytesBuilder.toBytes();
      final result = await BlobStorage.instance.storeBytes(bytes, knownHash: expectedHash.isNotEmpty ? expectedHash : null);

      request.response.statusCode = HttpStatus.created;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'hash': result.hash,
        'size': result.size,
      }));
      await request.response.close();
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    request.response.write(jsonEncode({'error': 'Endpoint not found'}));
    await request.response.close();
  }
}
