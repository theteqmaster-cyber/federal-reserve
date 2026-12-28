import 'package:flutter/material.dart';

class AppConstants {
  // P2P Network Configuration
  // Dedicated ports for Federal Reserve to prevent conflict with Zwanane
  static const int discoveryPort = 41830;
  static const int p2pServerPort = 41831;
  static const Duration discoveryInterval = Duration(seconds: 3);
  static const Duration peerTimeout = Duration(seconds: 35);
  static const Duration tcpHealthCheckInterval = Duration(seconds: 10);
  static const String multicastAddress = '239.255.255.250';
  static const String defaultClusterId = 'federal_reserve_vault_cluster';

  // App Metadata
  static const String appName = 'Federal Reserve';
  static const String appVersion = '1.0.0';
  static const int appBuildNumber = 1;

  // Storage
  static const String dbName = 'federal_reserve.db';
  static const String blobsDirName = 'blobs';
  static const String prefCachedPeerIps = 'pref_cached_peer_ips';

  // Shared Preferences Keys
  static const String prefDeviceId = 'pref_device_id';
  static const String prefDeviceName = 'pref_device_name';
  static const String prefClusterKey = 'pref_cluster_key';
  static const String prefAutoSyncBlobs = 'pref_auto_sync_blobs';
  static const String prefCurrencySymbol = 'pref_currency_symbol';
  static const String prefDefaultCurrency = '\$';

  // Supported Image Extensions for Receipts / Photos
  static const List<String> imageExtensions = [
    'jpg', 'jpeg', 'png', 'webp', 'gif'
  ];

  // Domain Categories
  static const List<String> inflowCategories = [
    'Salary & Wages',
    'Freelance / Gig',
    'Business Revenue',
    'Debt Repayment Received',
    'Gift / Allowance',
    'Dividends / Yield',
    'Asset Sale',
    'Other Inflow',
  ];

  static const List<String> groceryCategories = [
    'Fresh Produce',
    'Dairy & Eggs',
    'Meat & Poultry',
    'Pantry & Staples',
    'Bakery & Grains',
    'Frozen Foods',
    'Beverages',
    'Snacks & Treats',
    'Household & Cleaning',
    'Toiletries & Personal',
    'Other Groceries',
  ];

  static const List<String> wardrobeCategories = [
    'T-Shirts & Tops',
    'Pants & Jeans',
    'Suits & Formalwear',
    'Hoodies & Sweaters',
    'Jackets & Outerwear',
    'Shoes & Sneakers',
    'Activewear / Gym',
    'Underwear & Socks',
    'Accessories & Belts',
    'Watches & Jewelry',
    'Other Clothing',
  ];

  static const List<String> wishlistPriorities = [
    'Essential Need',
    'Productivity / Career',
    'Desire / Want',
    'Luxury Goal',
  ];

  static const List<String> investmentAssetClasses = [
    'Equities & Stocks',
    'Crypto & Digital Assets',
    'Real Estate & Land',
    'Agriculture & Livestock',
    'Money Market & T-Bills',
    'Business Equity',
    'Precious Metals',
    'Foreign Exchange / Forex',
    'Other Investment',
  ];

  static const List<String> debtPriorities = [
    'Urgent / Overdue',
    'High Priority',
    'Medium Priority',
    'Low Priority',
  ];
}
