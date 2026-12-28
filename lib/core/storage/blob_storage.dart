import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart';

import 'app_storage.dart';

class BlobStorageResult {
  final String hash;
  final int size;
  final String path;

  BlobStorageResult({
    required this.hash,
    required this.size,
    required this.path,
  });
}

class BlobStorage {
  static final BlobStorage instance = BlobStorage._internal();

  BlobStorage._internal();

  Future<Directory> get blobsDirectory async {
    return await AppStorage.instance.blobsDir;
  }

  /// Calculates SHA-256 hash of a file
  Future<String> calculateFileHash(File file) async {
    final stream = file.openRead();
    final digest = await sha256.bind(stream).first;
    return digest.toString();
  }

  /// Calculates SHA-256 hash of raw bytes
  String calculateBytesHash(List<int> bytes) {
    return sha256.convert(bytes).toString();
  }

  /// Stores a file into Content-Addressable Storage. Deduplicates if identical hash exists.
  Future<BlobStorageResult> storeFile(File sourceFile) async {
    final dir = await blobsDirectory;
    final hash = await calculateFileHash(sourceFile);
    final targetPath = join(dir.path, hash);
    final targetFile = File(targetPath);

    if (await targetFile.exists()) {
      final size = await targetFile.length();
      return BlobStorageResult(hash: hash, size: size, path: targetPath);
    }

    await sourceFile.copy(targetPath);
    final size = await targetFile.length();
    return BlobStorageResult(hash: hash, size: size, path: targetPath);
  }

  /// Stores raw bytes directly into storage with known or calculated hash.
  Future<BlobStorageResult> storeBytes(Uint8List bytes, {String? knownHash}) async {
    final dir = await blobsDirectory;
    final hash = knownHash ?? calculateBytesHash(bytes);
    final targetPath = join(dir.path, hash);
    final targetFile = File(targetPath);

    if (!await targetFile.exists()) {
      await targetFile.writeAsBytes(bytes, flush: true);
    }

    return BlobStorageResult(
      hash: hash,
      size: bytes.length,
      path: targetPath,
    );
  }

  /// Checks if a blob exists locally and is non-empty
  Future<bool> hasBlob(String hash) async {
    if (hash.isEmpty) return false;
    final dir = await blobsDirectory;
    final file = File(join(dir.path, hash));
    if (!await file.exists()) return false;
    final len = await file.length();
    return len > 0;
  }

  /// Gets the local File handle for a blob
  Future<File?> getBlobFile(String hash) async {
    if (hash.isEmpty) return null;
    final dir = await blobsDirectory;
    final file = File(join(dir.path, hash));
    if (await file.exists()) {
      return file;
    }
    return null;
  }

  /// Opens a byte stream for a blob for network transfer
  Future<Stream<List<int>>?> getBlobStream(String hash) async {
    final file = await getBlobFile(hash);
    if (file == null) return null;
    return file.openRead();
  }

  /// Deletes a blob if no longer referenced
  Future<void> deleteBlob(String hash) async {
    if (hash.isEmpty) return null;
    final dir = await blobsDirectory;
    final file = File(join(dir.path, hash));
    if (await file.exists()) {
      await file.delete();
    }
  }
}
