import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../models/debt_model.dart';
import '../models/debtor_model.dart';
import '../models/grocery_model.dart';
import '../models/inflow_model.dart';
import '../models/investment_model.dart';
import '../models/sync_event.dart';
import '../models/wardrobe_model.dart';
import '../models/wishlist_model.dart';
import '../storage/app_storage.dart';

class NetWorthSummary {
  final double totalInflows;
  final double totalReceivables; // Money owed to me (debtors)
  final double totalLiabilities; // Money I owe (debts)
  final double totalInvestments; // Current value of investments

  NetWorthSummary({
    required this.totalInflows,
    required this.totalReceivables,
    required this.totalLiabilities,
    required this.totalInvestments,
  });

  double get netWorth => (totalInflows + totalReceivables + totalInvestments) - totalLiabilities;
  double get netReceivablesMinusLiabilities => totalReceivables - totalLiabilities;
}

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._internal();
  static Database? _database;
  static bool _initializedFfi = false;

  DatabaseHelper._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    if ((Platform.isLinux || Platform.isWindows || Platform.isMacOS) && !_initializedFfi) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      _initializedFfi = true;
    }

    final dbFile = await AppStorage.instance.dbFile;
    return await openDatabase(
      dbFile.path,
      version: 1,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA journal_mode = WAL;');
        await db.rawQuery('PRAGMA busy_timeout = 10000;');
        await db.rawQuery('PRAGMA synchronous = NORMAL;');
      },
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // 1. Inflows (Income)
    await db.execute('''
      CREATE TABLE inflows (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        amount REAL NOT NULL,
        category TEXT NOT NULL,
        source TEXT,
        payment_method TEXT,
        notes TEXT,
        receipt_hash TEXT,
        date INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 2. Grocery Shopping Checklist
    await db.execute('''
      CREATE TABLE grocery_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        quantity REAL DEFAULT 1.0,
        unit TEXT DEFAULT 'items',
        estimated_price REAL DEFAULT 0.0,
        actual_price REAL DEFAULT 0.0,
        is_bought INTEGER DEFAULT 0,
        store_tag TEXT,
        photo_hash TEXT,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 3. Debtors (Money Owed to Me)
    await db.execute('''
      CREATE TABLE debtors (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT,
        total_lent REAL NOT NULL,
        date_lent INTEGER NOT NULL,
        expected_due_date INTEGER,
        notes TEXT,
        agreement_hash TEXT,
        status TEXT DEFAULT 'active',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE debtor_payments (
        id TEXT PRIMARY KEY,
        debtor_id TEXT NOT NULL,
        amount REAL NOT NULL,
        payment_date INTEGER NOT NULL,
        payment_method TEXT,
        notes TEXT,
        receipt_hash TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 4. Creditors & Debts (Money I Owe)
    await db.execute('''
      CREATE TABLE debts (
        id TEXT PRIMARY KEY,
        creditor_name TEXT NOT NULL,
        total_borrowed REAL NOT NULL,
        borrow_date INTEGER NOT NULL,
        due_date INTEGER,
        priority TEXT DEFAULT 'Medium Priority',
        notes TEXT,
        agreement_hash TEXT,
        status TEXT DEFAULT 'active',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE debt_payments (
        id TEXT PRIMARY KEY,
        debt_id TEXT NOT NULL,
        amount REAL NOT NULL,
        payment_date INTEGER NOT NULL,
        payment_method TEXT,
        notes TEXT,
        receipt_hash TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 5. Wardrobe / Clothes Tracker
    await db.execute('''
      CREATE TABLE wardrobe_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        price REAL NOT NULL,
        purchase_date INTEGER NOT NULL,
        store_or_brand TEXT,
        photo_hash TEXT,
        wear_count INTEGER DEFAULT 0,
        condition TEXT DEFAULT 'new',
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 6. Wishlist / Spending Targets
    await db.execute('''
      CREATE TABLE wishlist_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        target_price REAL NOT NULL,
        saved_amount REAL DEFAULT 0.0,
        category TEXT DEFAULT 'General',
        priority TEXT DEFAULT 'Desire / Want',
        target_date INTEGER,
        photo_hash TEXT,
        url_or_store TEXT,
        cool_off_start INTEGER NOT NULL,
        status TEXT DEFAULT 'planning',
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 7. Investment Portfolio
    await db.execute('''
      CREATE TABLE investments (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        asset_class TEXT NOT NULL,
        initial_cost REAL NOT NULL,
        current_value REAL NOT NULL,
        purchase_date INTEGER NOT NULL,
        document_hash TEXT,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 8. P2P Sync Journal
    await db.execute('''
      CREATE TABLE sync_events (
        id TEXT PRIMARY KEY,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload TEXT NOT NULL,
        origin_device_id TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        seq_num INTEGER NOT NULL
      )
    ''');

    // 9. Known Devices
    await db.execute('''
      CREATE TABLE devices (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        platform TEXT,
        last_sync_time INTEGER,
        last_seq_num INTEGER DEFAULT 0
      )
    ''');

    // Performance indexes
    await db.execute('CREATE INDEX idx_inflows_date ON inflows(date)');
    await db.execute('CREATE INDEX idx_grocery_bought ON grocery_items(is_bought)');
    await db.execute('CREATE INDEX idx_debtor_payments_id ON debtor_payments(debtor_id)');
    await db.execute('CREATE INDEX idx_debt_payments_id ON debt_payments(debt_id)');
    await db.execute('CREATE INDEX idx_wardrobe_cat ON wardrobe_items(category)');
    await db.execute('CREATE INDEX idx_wishlist_prio ON wishlist_items(priority)');
    await db.execute('CREATE INDEX idx_investments_class ON investments(asset_class)');
    await db.execute('CREATE INDEX idx_sync_time ON sync_events(timestamp)');
    await db.execute('CREATE INDEX idx_sync_seq ON sync_events(seq_num)');
  }

  // --- Sequence Number Generator ---
  Future<int> getNextSeqNum([DatabaseExecutor? executor]) async {
    final exec = executor ?? await database;
    final res = await exec.rawQuery('SELECT MAX(seq_num) as max_seq FROM sync_events');
    int maxSeq = res.first['max_seq'] as int? ?? 0;
    return maxSeq + 1;
  }

  // --- Record Sync Event ---
  Future<void> recordSyncEvent({
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    required String originDeviceId,
    Transaction? txn,
  }) async {
    final nextSeq = await getNextSeqNum(txn);
    final event = SyncEvent(
      id: const Uuid().v4(),
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: payload,
      originDeviceId: originDeviceId,
      timestamp: DateTime.now().toUtc().millisecondsSinceEpoch,
      seqNum: nextSeq,
    );

    if (txn != null) {
      await txn.insert('sync_events', event.toMap());
    } else {
      final db = await database;
      await db.insert('sync_events', event.toMap());
    }
  }

  // --- Inflows CRUD ---
  Future<List<InflowItem>> getAllInflows() async {
    final db = await database;
    final maps = await db.query('inflows', where: 'is_deleted = 0', orderBy: 'date DESC');
    return maps.map((m) => InflowItem.fromMap(m)).toList();
  }

  Future<InflowItem?> getInflowById(String id) async {
    final db = await database;
    final maps = await db.query('inflows', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return InflowItem.fromMap(maps.first);
  }

  Future<void> insertInflow(InflowItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('inflows', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'inflow',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateInflow(InflowItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('inflows', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'inflow',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> deleteInflow(String id, String originDeviceId) async {
    final item = await getInflowById(id);
    if (item == null) return;
    final deletedItem = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateInflow(deletedItem, originDeviceId);
  }

  // --- Grocery Items CRUD ---
  Future<List<GroceryItem>> getAllGroceryItems() async {
    final db = await database;
    final maps = await db.query('grocery_items', where: 'is_deleted = 0', orderBy: 'is_bought ASC, created_at DESC');
    return maps.map((m) => GroceryItem.fromMap(m)).toList();
  }

  Future<GroceryItem?> getGroceryItemById(String id) async {
    final db = await database;
    final maps = await db.query('grocery_items', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return GroceryItem.fromMap(maps.first);
  }

  Future<void> insertGroceryItem(GroceryItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('grocery_items', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'grocery_item',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateGroceryItem(GroceryItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('grocery_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'grocery_item',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> toggleGroceryBought(String id, bool isBought, double actualPrice, String originDeviceId) async {
    final item = await getGroceryItemById(id);
    if (item == null) return;
    final updated = item.copyWith(
      isBought: isBought,
      actualPrice: actualPrice > 0 ? actualPrice : item.estimatedPrice,
      updatedAt: DateTime.now(),
    );
    await updateGroceryItem(updated, originDeviceId);
  }

  Future<void> deleteGroceryItem(String id, String originDeviceId) async {
    final item = await getGroceryItemById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateGroceryItem(deleted, originDeviceId);
  }

  // --- Debtors CRUD ---
  Future<List<Debtor>> getAllDebtors() async {
    final db = await database;
    final maps = await db.query('debtors', where: 'is_deleted = 0', orderBy: 'date_lent DESC');
    return maps.map((m) => Debtor.fromMap(m)).toList();
  }

  Future<Debtor?> getDebtorById(String id) async {
    final db = await database;
    final maps = await db.query('debtors', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Debtor.fromMap(maps.first);
  }

  Future<List<DebtorPayment>> getPaymentsForDebtor(String debtorId) async {
    final db = await database;
    final maps = await db.query(
      'debtor_payments',
      where: 'debtor_id = ? AND is_deleted = 0',
      whereArgs: [debtorId],
      orderBy: 'payment_date DESC',
    );
    return maps.map((m) => DebtorPayment.fromMap(m)).toList();
  }

  Future<double> getDebtorPaidTotal(String debtorId) async {
    final payments = await getPaymentsForDebtor(debtorId);
    return payments.fold<double>(0.0, (double sum, p) => sum + p.amount);
  }

  Future<void> insertDebtor(Debtor item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debtors', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debtor',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateDebtor(Debtor item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('debtors', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'debtor',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> deleteDebtor(String id, String originDeviceId) async {
    final item = await getDebtorById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateDebtor(deleted, originDeviceId);
  }

  Future<void> insertDebtorPayment(DebtorPayment payment, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debtor_payments', payment.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debtor_payment',
        entityId: payment.id,
        operation: 'insert',
        payload: payment.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  // --- Creditor Debts CRUD ---
  Future<List<CreditorDebt>> getAllDebts() async {
    final db = await database;
    final maps = await db.query('debts', where: 'is_deleted = 0', orderBy: 'borrow_date DESC');
    return maps.map((m) => CreditorDebt.fromMap(m)).toList();
  }

  Future<CreditorDebt?> getDebtById(String id) async {
    final db = await database;
    final maps = await db.query('debts', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return CreditorDebt.fromMap(maps.first);
  }

  Future<List<DebtPayment>> getPaymentsForDebt(String debtId) async {
    final db = await database;
    final maps = await db.query(
      'debt_payments',
      where: 'debt_id = ? AND is_deleted = 0',
      whereArgs: [debtId],
      orderBy: 'payment_date DESC',
    );
    return maps.map((m) => DebtPayment.fromMap(m)).toList();
  }

  Future<double> getDebtPaidTotal(String debtId) async {
    final payments = await getPaymentsForDebt(debtId);
    return payments.fold<double>(0.0, (double sum, p) => sum + p.amount);
  }

  Future<void> insertDebt(CreditorDebt item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debts', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debt',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateDebt(CreditorDebt item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('debts', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'debt',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> deleteDebt(String id, String originDeviceId) async {
    final item = await getDebtById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateDebt(deleted, originDeviceId);
  }

  Future<void> insertDebtPayment(DebtPayment payment, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debt_payments', payment.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debt_payment',
        entityId: payment.id,
        operation: 'insert',
        payload: payment.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  // --- Wardrobe CRUD ---
  Future<List<WardrobeItem>> getAllWardrobeItems() async {
    final db = await database;
    final maps = await db.query('wardrobe_items', where: 'is_deleted = 0', orderBy: 'purchase_date DESC');
    return maps.map((m) => WardrobeItem.fromMap(m)).toList();
  }

  Future<WardrobeItem?> getWardrobeItemById(String id) async {
    final db = await database;
    final maps = await db.query('wardrobe_items', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return WardrobeItem.fromMap(maps.first);
  }

  Future<void> insertWardrobeItem(WardrobeItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('wardrobe_items', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'wardrobe_item',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateWardrobeItem(WardrobeItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('wardrobe_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'wardrobe_item',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> incrementWardrobeWear(String id, String originDeviceId) async {
    final item = await getWardrobeItemById(id);
    if (item == null) return;
    final updated = item.copyWith(
      wearCount: item.wearCount + 1,
      updatedAt: DateTime.now(),
    );
    await updateWardrobeItem(updated, originDeviceId);
  }

  Future<void> deleteWardrobeItem(String id, String originDeviceId) async {
    final item = await getWardrobeItemById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateWardrobeItem(deleted, originDeviceId);
  }

  // --- Wishlist CRUD ---
  Future<List<WishlistItem>> getAllWishlistItems() async {
    final db = await database;
    final maps = await db.query('wishlist_items', where: 'is_deleted = 0', orderBy: 'cool_off_start DESC');
    return maps.map((m) => WishlistItem.fromMap(m)).toList();
  }

  Future<WishlistItem?> getWishlistItemById(String id) async {
    final db = await database;
    final maps = await db.query('wishlist_items', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return WishlistItem.fromMap(maps.first);
  }

  Future<void> insertWishlistItem(WishlistItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('wishlist_items', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'wishlist_item',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateWishlistItem(WishlistItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('wishlist_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'wishlist_item',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateWishlistSavings(String id, double newSavedAmount, String originDeviceId) async {
    final item = await getWishlistItemById(id);
    if (item == null) return;
    final updated = item.copyWith(
      savedAmount: newSavedAmount,
      updatedAt: DateTime.now(),
    );
    await updateWishlistItem(updated, originDeviceId);
  }

  Future<void> deleteWishlistItem(String id, String originDeviceId) async {
    final item = await getWishlistItemById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateWishlistItem(deleted, originDeviceId);
  }

  // --- Investments CRUD ---
  Future<List<InvestmentAsset>> getAllInvestments() async {
    final db = await database;
    final maps = await db.query('investments', where: 'is_deleted = 0', orderBy: 'current_value DESC');
    return maps.map((m) => InvestmentAsset.fromMap(m)).toList();
  }

  Future<InvestmentAsset?> getInvestmentById(String id) async {
    final db = await database;
    final maps = await db.query('investments', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return InvestmentAsset.fromMap(maps.first);
  }

  Future<void> insertInvestment(InvestmentAsset item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('investments', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'investment',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateInvestment(InvestmentAsset item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('investments', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'investment',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateInvestmentValuation(String id, double newValuation, String originDeviceId) async {
    final item = await getInvestmentById(id);
    if (item == null) return;
    final updated = item.copyWith(
      currentValue: newValuation,
      updatedAt: DateTime.now(),
    );
    await updateInvestment(updated, originDeviceId);
  }

  Future<void> deleteInvestment(String id, String originDeviceId) async {
    final item = await getInvestmentById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateInvestment(deleted, originDeviceId);
  }

  // --- Net Worth Summary Calculation ---
  Future<NetWorthSummary> calculateNetWorth() async {
    final db = await database;

    // 1. Inflows
    final inflowRes = await db.rawQuery('SELECT SUM(amount) as total FROM inflows WHERE is_deleted = 0');
    final totalInflows = (inflowRes.first['total'] as num?)?.toDouble() ?? 0.0;

    // 2. Debtors (Money owed to me)
    final debtors = await getAllDebtors();
    double totalReceivables = 0.0;
    for (final d in debtors) {
      final paid = await getDebtorPaidTotal(d.id);
      final remaining = (d.totalLent - paid).clamp(0.0, double.infinity);
      totalReceivables += remaining;
    }

    // 3. Creditors / Debts (Money I owe)
    final debts = await getAllDebts();
    double totalLiabilities = 0.0;
    for (final d in debts) {
      final paid = await getDebtPaidTotal(d.id);
      final remaining = (d.totalBorrowed - paid).clamp(0.0, double.infinity);
      totalLiabilities += remaining;
    }

    // 4. Investments
    final investRes = await db.rawQuery('SELECT SUM(current_value) as total FROM investments WHERE is_deleted = 0');
    final totalInvestments = (investRes.first['total'] as num?)?.toDouble() ?? 0.0;

    return NetWorthSummary(
      totalInflows: totalInflows,
      totalReceivables: totalReceivables,
      totalLiabilities: totalLiabilities,
      totalInvestments: totalInvestments,
    );
  }

  // --- Sync Journal Methods ---
  Future<int> getLatestSyncTimestamp() async {
    final db = await database;
    final res = await db.rawQuery('SELECT MAX(timestamp) as max_ts FROM sync_events');
    return res.first['max_ts'] as int? ?? 0;
  }

  Future<List<SyncEvent>> getEventsSince({int timestamp = 0, int limit = 200}) async {
    final db = await database;
    final maps = await db.query(
      'sync_events',
      where: 'timestamp > ?',
      whereArgs: [timestamp],
      orderBy: 'seq_num ASC',
      limit: limit,
    );
    return maps.map((m) => SyncEvent.fromMap(m)).toList();
  }

  // --- Apply Remote Event (Last-Write-Wins Conflict Resolution) ---
  Future<bool> applyRemoteEvent(SyncEvent event) async {
    final db = await database;

    // Record to sync journal so we never duplicate processing
    await db.insert(
      'sync_events',
      event.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    switch (event.entityType) {
      case 'inflow':
        final local = await getInflowById(event.entityId);
        final remote = InflowItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('inflows', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'grocery_item':
        final local = await getGroceryItemById(event.entityId);
        final remote = GroceryItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('grocery_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'debtor':
        final local = await getDebtorById(event.entityId);
        final remote = Debtor.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('debtors', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'debtor_payment':
        final maps = await db.query('debtor_payments', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = DebtorPayment.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('debtor_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = DebtorPayment.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('debtor_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'debt':
        final local = await getDebtById(event.entityId);
        final remote = CreditorDebt.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('debts', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'debt_payment':
        final maps = await db.query('debt_payments', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = DebtPayment.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('debt_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = DebtPayment.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('debt_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'wardrobe_item':
        final local = await getWardrobeItemById(event.entityId);
        final remote = WardrobeItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('wardrobe_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'wishlist_item':
        final local = await getWishlistItemById(event.entityId);
        final remote = WishlistItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('wishlist_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'investment':
        final local = await getInvestmentById(event.entityId);
        final remote = InvestmentAsset.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('investments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;
    }

    return false;
  }
}
