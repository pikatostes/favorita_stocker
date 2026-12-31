import 'package:flutter/material.dart';

import '../../app_design.dart';
import '../../notifications/notice_navigation.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_navigation.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/lazy_tab.dart';
import '../incidents.dart';
import '../venue_setup.dart';
import 'inventario.dart';
import 'calendario.dart';
import 'orders/orders_tab.dart';

/// Pestañas internas de la zona de administración.
enum AdminTab {
  calendar('Calendario'),
  inventory('Inventario'),
  orders('Pedidos'),
  incidents('Incidencias'),
  settings('Configuración');

  final String label;

  const AdminTab(this.label);
}

/// Zona de administración: agrupa Calendario, Inventario (catálogo y stock),
/// Pedidos a proveedores, Incidencias y la Configuración del local en una sola
/// pestaña principal, con pestañas internas.
class AdminScreen extends StatefulWidget {
  /// Aviso de stock que debe abrir directamente el Inventario.
  final NoticeTarget? notice;

  const AdminScreen({super.key, this.notice});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  int _lastNoticeSeq = 0;

  @override
  void initState() {
    super.initState();
    final notice = widget.notice;
    final openInventory = notice != null && notice.area == NoticeArea.inventory;
    if (openInventory) _lastNoticeSeq = notice.seq;
    _tabs = TabController(
      length: AdminTab.values.length,
      vsync: this,
      initialIndex:
          openInventory ? AdminTab.inventory.index : AdminTab.calendar.index,
    );
  }

  @override
  void didUpdateWidget(covariant AdminScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final notice = widget.notice;
    if (notice == null ||
        notice.area != NoticeArea.inventory ||
        notice.seq == _lastNoticeSeq) {
      return;
    }
    _lastNoticeSeq = notice.seq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tabs.animateTo(AdminTab.inventory.index);
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: AppVenueInSidebar.of(context)
              ? const Text('Administración')
              : const AppLogo(),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(kTextTabBarHeight),
            // En un móvil estrecho no caben todas: el difuminado indica que
            // hay más al deslizar.
            child: EdgeFade(
              child: TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                ),
                tabs: [
                  for (final tab in AdminTab.values) Tab(text: tab.label),
                ],
              ),
            ),
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            LazyTab(
              index: AdminTab.calendar.index,
              controller: _tabs,
              builder: (_) => const CalendarioScreen(embedded: true),
            ),
            LazyTab(
              index: AdminTab.inventory.index,
              controller: _tabs,
              builder: (_) => const InventarioScreen(embedded: true),
            ),
            LazyTab(
              index: AdminTab.orders.index,
              controller: _tabs,
              builder: (_) => const OrdersTab(),
            ),
            LazyTab(
              index: AdminTab.incidents.index,
              controller: _tabs,
              builder: (_) => const IncidentsScreen(embedded: true),
            ),
            LazyTab(
              index: AdminTab.settings.index,
              controller: _tabs,
              builder: (_) => const VenueSetupScreen(embedded: true),
            ),
          ],
        ),
      );
}
