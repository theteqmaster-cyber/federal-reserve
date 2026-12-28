import 'dart:io';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

import '../constants/constants.dart';

class AppStorage {
  static final AppStorage instance = AppStorage._internal();
  Directory? _rootDir;

  AppStorage._internal();

  /// Gets the dedicated user-accessible Federal Reserve directory:
  /// On Linux: ~/FederalReserve/
  /// On Android: App document storage
  Future<Directory> get rootDir async {
    if (_rootDir != null) return _rootDir!;

    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (home != null) {
        final dir = Directory(join(home, 'FederalReserve'));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        _rootDir = dir;
        return dir;
      }
    }

    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory(join(docDir.path, 'FederalReserve'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _rootDir = dir;
    return dir;
  }

  /// Path to federal_reserve.db
  Future<File> get dbFile async {
    final root = await rootDir;
    return File(join(root.path, AppConstants.dbName));
  }

  /// Folder for content-addressable picture blobs (receipts, clothes, wishlist, etc.)
  Future<Directory> get blobsDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, AppConstants.blobsDirName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Folder for financial reports & grocery list exports: ~/FederalReserve/reports/
  Future<Directory> get reportsDir async {
    final root = await rootDir;
    final dir = Directory(join(root.path, 'reports'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}
