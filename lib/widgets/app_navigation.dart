import 'package:flutter/material.dart';

import '../app_design.dart';
import '../shifts.dart';
import '../venue_setup.dart';
import 'app_logo.dart';
import 'retro_art.dart';
import 'user_avatar.dart';

/// Grupo al que pertenece un destino del menú principal.
enum AppNavGroup {
  operation('Operación'),
  management('Administración'),
  account('Cuenta');

  final String label;

  const AppNavGroup(this.label);
}

/// Un destino de la navegación principal.
class AppDestination {
  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final AppNavGroup group;

  const AppDestination({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.group,
  });
}

/// Distribución de la navegación derivada únicamente del ancho disponible.
enum AppNavigationMode { bottomBar, rail, sidebar }

AppNavigationMode appNavigationModeForWidth(double width) {
  if (width < AppBreakpoints.mobileMax) return AppNavigationMode.bottomBar;
  if (width < AppBreakpoints.desktopMin) return AppNavigationMode.rail;
  return AppNavigationMode.sidebar;
}

/// Colores del menú lateral: rojo de rótulo de día y azul noche de noche. En
/// modo legacy es una superficie clara más.
({Color background, Color foreground}) _signColors(ThemeData theme) {
  final scheme = theme.colorScheme;
  if (theme.legacyUi) {
    return (
      background: scheme.surfaceContainerLowest,
      foreground: scheme.onSurfaceVariant,
    );
  }
  return scheme.brightness == Brightness.light
      ? (background: scheme.primary, foreground: scheme.onPrimary)
      : (background: scheme.surfaceContainerLow, foreground: scheme.onSurface);
}

/// Peso del texto de un destino del menú.
FontWeight _itemWeight(ThemeData theme, {required bool selected}) =>
    theme.legacyUi
        ? (selected ? FontWeight.w700 : FontWeight.w500)
        : (selected ? FontWeight.w800 : FontWeight.w600);

/// Indica al contenido si el menú lateral ya muestra el logotipo del local,
/// para no repetirlo en la barra superior.
class AppVenueInSidebar extends InheritedWidget {
  final bool visible;

  const AppVenueInSidebar({
    super.key,
    required this.visible,
    required super.child,
  });

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AppVenueInSidebar>()
          ?.visible ??
      false;

  @override
  bool updateShouldNotify(AppVenueInSidebar oldWidget) =>
      visible != oldWidget.visible;
}

/// Armazón común de la aplicación.
///
/// - Menos de 600 px: barra inferior con cinco destinos e indicador claro.
/// - 600–1023 px: rail lateral compacto con iconos y etiquetas.
/// - 1024 px o más: sidebar vertical, agrupado y colapsable, con el perfil y
///   las opciones secundarias en la parte inferior.
class AppNavigationShell extends StatefulWidget {
  final List<AppDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget child;
  final AppUser? user;
  final VoidCallback? onAccount;
  final Future<void> Function()? onLogout;

  const AppNavigationShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.child,
    this.user,
    this.onAccount,
    this.onLogout,
  });

  @override
  State<AppNavigationShell> createState() => _AppNavigationShellState();
}

class _AppNavigationShellState extends State<AppNavigationShell> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final mode = appNavigationModeForWidth(constraints.maxWidth);
          final bottomBar = mode == AppNavigationMode.bottomBar;
          final theme = Theme.of(context);
          final lineWidth = theme.legacyUi ? 1.0 : AppCartoon.border;
          // El contenido vive siempre en la misma posición del árbol (el
          // último hijo del Row), aunque cambie el tipo de navegación. Así el
          // giro del móvil no desmonta la pestaña abierta y conserva su estado
          // (la lista a medio rellenar, el scroll, etc.).
          return Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!bottomBar) ...[
                  _buildSidebar(context, mode),
                  VerticalDivider(
                    width: lineWidth,
                    thickness: lineWidth,
                    color: theme.legacyUi
                        ? theme.colorScheme.outlineVariant
                        : theme.colorScheme.shadow,
                  ),
                ],
                Expanded(
                  key: const ValueKey('app-navigation-content'),
                  child: SafeArea(
                    bottom: !bottomBar,
                    child: AppVenueInSidebar(
                      visible: mode == AppNavigationMode.sidebar && _expanded,
                      child: widget.child,
                    ),
                  ),
                ),
              ],
            ),
            bottomNavigationBar: bottomBar ? _buildBottomBar(context) : null,
          );
        },
      );

  Widget _buildBottomBar(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      // Por delante: la barra es opaca y taparía el contorno.
      position: theme.legacyUi
          ? DecorationPosition.background
          : DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: theme.legacyUi ? theme.colorScheme.surfaceContainerLow : null,
        border: Border(
          top: BorderSide(
            color: theme.legacyUi
                ? theme.colorScheme.outlineVariant
                : theme.colorScheme.shadow,
            width: theme.legacyUi ? 1 : AppCartoon.border,
          ),
        ),
      ),
      child: _BottomBarBase(
        child: NavigationBar(
          selectedIndex: widget.selectedIndex,
          onDestinationSelected: widget.onSelected,
          destinations: [
            for (final destination in widget.destinations)
              NavigationDestination(
                icon: Icon(destination.icon),
                selectedIcon: Icon(destination.selectedIcon),
                label: destination.label,
                tooltip: destination.label,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar(
    BuildContext context,
    AppNavigationMode mode,
  ) {
    final theme = Theme.of(context);
    final isSidebar = mode == AppNavigationMode.sidebar;
    final expanded = isSidebar && _expanded;
    final width = isSidebar
        ? (expanded
            ? AppBreakpoints.sidebarWidth
            : AppBreakpoints.sidebarCollapsedWidth)
        : AppBreakpoints.railWidth;

    final accountIndex = widget.destinations
        .indexWhere((destination) => destination.group == AppNavGroup.account);
    final mainDestinations = isSidebar
        ? [
            for (var i = 0; i < widget.destinations.length; i++)
              if (i != accountIndex)
                (index: i, destination: widget.destinations[i]),
          ]
        : [
            for (var i = 0; i < widget.destinations.length; i++)
              (index: i, destination: widget.destinations[i]),
          ];

    return SizedBox(
      width: width,
      child: Material(
        color: _signColors(theme).background,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SidebarHeader(
                expanded: expanded,
                rail: !isSidebar,
                onToggle: isSidebar
                    ? () => setState(() => _expanded = !_expanded)
                    : null,
              ),
              if (!theme.legacyUi) const CheckerStrip(),
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.symmetric(
                    horizontal: expanded ? AppSpacing.md : AppSpacing.sm,
                  ),
                  children: [
                    if (expanded)
                      for (var i = 0; i < mainDestinations.length; i++) ...[
                        if (i == 0 ||
                            mainDestinations[i].destination.group !=
                                mainDestinations[i - 1].destination.group)
                          _GroupLabel(
                            label: mainDestinations[i].destination.group.label,
                          ),
                        _SidebarItem(
                          destination: mainDestinations[i].destination,
                          selected:
                              mainDestinations[i].index == widget.selectedIndex,
                          expanded: true,
                          onTap: () => widget.onSelected(
                            mainDestinations[i].index,
                          ),
                        ),
                      ]
                    else
                      for (final item in mainDestinations)
                        _RailItem(
                          destination: item.destination,
                          selected: item.index == widget.selectedIndex,
                          onTap: () => widget.onSelected(item.index),
                        ),
                  ],
                ),
              ),
              if (isSidebar) ...[
                if (theme.legacyUi)
                  const Divider(height: 1)
                else
                  Divider(
                    height: AppCartoon.borderThin,
                    thickness: AppCartoon.borderThin,
                    color: theme.colorScheme.shadow,
                  ),
                _ProfileFooter(
                  user: widget.user,
                  expanded: expanded,
                  accountSelected:
                      accountIndex >= 0 && accountIndex == widget.selectedIndex,
                  onAccount: widget.onAccount,
                  onLogout: widget.onLogout,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }
}

/// El destino activo se destaca como una etiqueta mostaza con contorno.
ShapeBorder _itemShape(ThemeData theme, {required bool selected}) =>
    RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.md),
      side: selected && !theme.legacyUi
          ? BorderSide(
              color: theme.colorScheme.shadow,
              width: AppCartoon.borderThin,
            )
          : BorderSide.none,
    );

class _SidebarHeader extends StatelessWidget {
  final bool expanded;
  final bool rail;
  final VoidCallback? onToggle;

  const _SidebarHeader({
    required this.expanded,
    required this.rail,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        expanded ? AppSpacing.lg : AppSpacing.sm,
        AppSpacing.lg,
        expanded ? AppSpacing.sm : AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          if (expanded)
            Expanded(child: AppLogo(height: theme.legacyUi ? 30 : 44))
          else
            Expanded(
              child: Center(
                child: Tooltip(
                  message: venueSetup.value.name ?? appName,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      shape:
                          theme.legacyUi ? BoxShape.rectangle : BoxShape.circle,
                      borderRadius: theme.legacyUi
                          ? BorderRadius.circular(AppRadii.md)
                          : null,
                      border: theme.legacyUi
                          ? null
                          : Border.all(
                              color: theme.colorScheme.shadow,
                              width: AppCartoon.borderThin,
                            ),
                    ),
                    child: Icon(
                      Icons.local_bar,
                      size: 21,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
            ),
          if (onToggle != null)
            IconButton(
              tooltip: expanded ? 'Contraer menú' : 'Expandir menú',
              onPressed: onToggle,
              icon: Icon(
                expanded ? Icons.menu_open : Icons.menu,
                size: 20,
                color: _signColors(theme).foreground,
              ),
            ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String label;

  const _GroupLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: _signColors(theme).foreground,
          fontWeight: theme.legacyUi ? FontWeight.w700 : FontWeight.w800,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final AppDestination destination;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!expanded) {
      return _RailItem(
        destination: destination,
        selected: selected,
        onTap: onTap,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color:
            selected ? theme.colorScheme.primaryContainer : Colors.transparent,
        shape: _itemShape(theme, selected: selected),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 11,
            ),
            child: Row(
              children: [
                Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  size: 21,
                  color: selected
                      ? theme.colorScheme.onPrimaryContainer
                      : _signColors(theme).foreground,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: selected
                          ? theme.colorScheme.onPrimaryContainer
                          : _signColors(theme).foreground,
                      fontWeight: _itemWeight(theme, selected: selected),
                    ),
                  ),
                ),
                if (selected && theme.legacyUi)
                  Container(
                    width: 4,
                    height: 18,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                  )
                else if (selected)
                  Icon(
                    Icons.star_rounded,
                    size: 18,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _RailItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: destination.label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: selected
              ? theme.colorScheme.primaryContainer
              : Colors.transparent,
          shape: _itemShape(theme, selected: selected),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.sm,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 22,
                    color: selected
                        ? theme.colorScheme.onPrimaryContainer
                        : _signColors(theme).foreground,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: selected
                          ? theme.colorScheme.onPrimaryContainer
                          : _signColors(theme).foreground,
                      fontWeight: _itemWeight(theme, selected: selected),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileFooter extends StatelessWidget {
  final AppUser? user;
  final bool expanded;
  final bool accountSelected;
  final VoidCallback? onAccount;
  final Future<void> Function()? onLogout;

  const _ProfileFooter({
    required this.user,
    required this.expanded,
    required this.accountSelected,
    this.onAccount,
    this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = user?.fullName.trim().isNotEmpty == true
        ? user!.fullName.trim()
        : 'Mi cuenta';
    final role = user?.jobPosition == null
        ? (user?.role.label ?? 'Sin sesión')
        : '${user!.jobPosition!.label} · ${user!.effectiveFloor.label}';

    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        child: Column(
          children: [
            Tooltip(
              message: name,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onAccount,
                child: UserAvatar(
                  user: user,
                  radius: 20,
                  backgroundColor: accountSelected
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.surfaceContainerHigh,
                  foregroundColor: accountSelected
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (onLogout != null)
              IconButton(
                tooltip: 'Cerrar sesión',
                onPressed: () => onLogout!(),
                icon: Icon(
                  Icons.logout,
                  size: 19,
                  color: _signColors(theme).foreground,
                ),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: accountSelected
                ? theme.colorScheme.primaryContainer
                : Colors.transparent,
            shape: _itemShape(theme, selected: accountSelected),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onAccount,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  children: [
                    UserAvatar(
                      user: user,
                      radius: 19,
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      foregroundColor: theme.colorScheme.onSurface,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: accountSelected
                                  ? theme.colorScheme.onPrimaryContainer
                                  : theme.legacyUi
                                      ? theme.colorScheme.onSurface
                                      : _signColors(theme).foreground,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            role,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accountSelected
                                  ? theme.colorScheme.onPrimaryContainer
                                      .withValues(
                                      alpha: theme.legacyUi ? 0.8 : 1,
                                    )
                                  : _signColors(theme).foreground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (onLogout != null)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Cerrar sesión',
                onPressed: () => onLogout!(),
                icon: Icon(
                  Icons.logout,
                  size: 19,
                  color: _signColors(theme).foreground,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fondo de la barra inferior: respeta el área segura y deja aire bajo las
/// etiquetas en los móviles que no la tienen.
class _BottomBarBase extends StatelessWidget {
  final Widget child;

  const _BottomBarBase({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.legacyUi) return SafeArea(top: false, child: child);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: AppBreakpoints.bottomBarInset),
        child: child,
      ),
    );
  }
}
