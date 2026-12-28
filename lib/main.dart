import 'package:flutter/material.dart';

import 'core/database/database_helper.dart';
import 'core/p2p/device_identity.dart';
import 'core/p2p/discovery_service.dart';
import 'core/p2p/p2p_server.dart';
import 'core/p2p/sync_engine.dart';
import 'core/theme/theme.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/debts/debts_screen.dart';
import 'features/debtors/debtors_screen.dart';
import 'features/groceries/groceries_screen.dart';
import 'features/inflows/inflows_screen.dart';
import 'features/investments/investments_screen.dart';
import 'features/sync/sync_dialog.dart';
import 'features/wardrobe/wardrobe_screen.dart';
import 'features/wishlist/wishlist_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Initialize Device Identity (UUID & Name)
  await DeviceIdentity.instance.initialize();

  // 2. Initialize Database & FFI on Linux / Desktop
  await DatabaseHelper.instance.database;

  // 3. Start P2P Embedded HTTP Server on port 41831
  await P2PServer.instance.start();

  // 4. Start Discovery Service on port 41830 (UDP broadcast + multicast + subnet scan)
  await DiscoveryService.instance.start();

  // 5. Initialize Sync Engine
  SyncEngine.instance.initialize();

  runApp(const FederalReserveApp());
}

class FederalReserveApp extends StatelessWidget {
  const FederalReserveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Federal Reserve',
      debugShowCheckedModeBanner: false,
      theme: VaultTheme.darkTheme,
      home: const FederalReserveHome(),
    );
  }
}

class FederalReserveHome extends StatefulWidget {
  const FederalReserveHome({super.key});

  @override
  State<FederalReserveHome> createState() => _FederalReserveHomeState();
}

class _FederalReserveHomeState extends State<FederalReserveHome> {
  int _currentIndex = 0;

  void _onNavigate(int index) {
    setState(() => _currentIndex = index);
  }

  @override
  void dispose() {
    DiscoveryService.instance.stop();
    P2PServer.instance.stop();
    SyncEngine.instance.disposeEngine();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      DashboardScreen(onNavigateToTab: _onNavigate),
      const InflowsScreen(),
      const GroceriesScreen(),
      const DebtorsScreen(),
      const DebtsScreen(),
      const WardrobeScreen(),
      const WishlistScreen(),
      const InvestmentsScreen(),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 800;

        if (isDesktop) {
          // Desktop Layout with persistent sidebar
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _currentIndex,
                  onDestinationSelected: _onNavigate,
                  backgroundColor: VaultTheme.surface,
                  indicatorColor: VaultTheme.emerald.withOpacity(0.2),
                  extended: constraints.maxWidth >= 1050,
                  minExtendedWidth: 210,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: VaultTheme.emerald.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.account_balance, color: VaultTheme.emerald, size: 24),
                        ),
                        if (constraints.maxWidth >= 1050) ...[
                          const SizedBox(width: 12),
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Federal Reserve',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: VaultTheme.textPrimary),
                              ),
                              Text(
                                'P2P Financial Vault',
                                style: TextStyle(fontSize: 10, color: VaultTheme.textSecondary),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(Icons.dashboard, color: VaultTheme.emerald),
                      label: Text('Vault Overview'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.savings_outlined),
                      selectedIcon: Icon(Icons.savings, color: VaultTheme.emerald),
                      label: Text('Inflows'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.shopping_cart_outlined),
                      selectedIcon: Icon(Icons.shopping_cart, color: VaultTheme.gold),
                      label: Text('Groceries'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.groups_outlined),
                      selectedIcon: Icon(Icons.groups, color: VaultTheme.blue),
                      label: Text('Debtors (Owed)'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.receipt_long_outlined),
                      selectedIcon: Icon(Icons.receipt_long, color: VaultTheme.danger),
                      label: Text('Debts (I Owe)'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.checkroom_outlined),
                      selectedIcon: Icon(Icons.checkroom, color: VaultTheme.purple),
                      label: Text('Wardrobe'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.favorite_border_outlined),
                      selectedIcon: Icon(Icons.favorite, color: VaultTheme.goldLight),
                      label: Text('Wishlist Targets'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.show_chart_outlined),
                      selectedIcon: Icon(Icons.show_chart, color: VaultTheme.emeraldLight),
                      label: Text('Investments'),
                    ),
                  ],
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: IconButton(
                          tooltip: 'P2P Mesh & Devices',
                          onPressed: () => showP2PSyncDialog(context),
                          icon: const CircleAvatar(
                            backgroundColor: VaultTheme.surfaceElevated,
                            child: Icon(Icons.hub_outlined, color: VaultTheme.emerald, size: 20),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(thickness: 1, width: 1, color: VaultTheme.border),
                Expanded(child: screens[_currentIndex]),
              ],
            ),
          );
        }

        // Mobile Layout with BottomNavigationBar
        return Scaffold(
          body: screens[_currentIndex],
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: VaultTheme.border, width: 1)),
            ),
            child: BottomNavigationBar(
              currentIndex: _currentIndex,
              onTap: _onNavigate,
              type: BottomNavigationBarType.fixed,
              backgroundColor: VaultTheme.surface,
              selectedItemColor: VaultTheme.emerald,
              unselectedItemColor: VaultTheme.textMuted,
              selectedFontSize: 11,
              unselectedFontSize: 10,
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.dashboard_outlined),
                  activeIcon: Icon(Icons.dashboard),
                  label: 'Vault',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.savings_outlined),
                  activeIcon: Icon(Icons.savings),
                  label: 'Inflows',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.shopping_cart_outlined),
                  activeIcon: Icon(Icons.shopping_cart),
                  label: 'Groceries',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.groups_outlined),
                  activeIcon: Icon(Icons.groups),
                  label: 'Debtors',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.receipt_long_outlined),
                  activeIcon: Icon(Icons.receipt_long),
                  label: 'Debts',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.checkroom_outlined),
                  activeIcon: Icon(Icons.checkroom),
                  label: 'Clothes',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.favorite_border_outlined),
                  activeIcon: Icon(Icons.favorite),
                  label: 'Wishlist',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.show_chart_outlined),
                  activeIcon: Icon(Icons.show_chart),
                  label: 'Invest',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
