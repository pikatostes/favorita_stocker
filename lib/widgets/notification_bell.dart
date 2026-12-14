import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_design.dart';
import '../formats.dart';
import '../notifications.dart';
import '../notifications/web_notifications.dart';
import 'app_ui.dart';

/// Campana de avisos de Inicio.
///
/// Muestra el número de avisos sin leer y abre el listado en un diálogo. Desde
/// ahí también se puede conceder el permiso de notificaciones del navegador.
class NotificationBell extends StatefulWidget {
  /// Se llama al tocar un aviso, después de cerrar el listado, para llevar al
  /// usuario a la pantalla relacionada con ese aviso.
  final ValueChanged<AppNotice>? onOpenNotice;

  const NotificationBell({super.key, this.onOpenNotice});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  @override
  void initState() {
    super.initState();
    NotificationsController.i.refreshPermission();
  }

  Future<void> _open() => showDialog<void>(
        context: context,
        builder: (_) => _NotificationsDialog(
          onOpenNotice: widget.onOpenNotice,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: NotificationsController.i,
      builder: (context, _) {
        final unread = NotificationsController.i.unreadCount;
        return IconButton(
          tooltip: unread == 0 ? 'Notificaciones' : '$unread sin leer',
          onPressed: _open,
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text(unread > 9 ? '9+' : '$unread'),
            child: Icon(
              unread > 0
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_none,
            ),
          ),
        );
      },
    );
  }
}

class _NotificationsDialog extends StatefulWidget {
  final ValueChanged<AppNotice>? onOpenNotice;

  const _NotificationsDialog({this.onOpenNotice});

  @override
  State<_NotificationsDialog> createState() => _NotificationsDialogState();
}

class _NotificationsDialogState extends State<_NotificationsDialog> {
  @override
  void initState() {
    super.initState();
    // Al abrir la campana se consideran leídos los avisos.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationsController.i.markAllRead();
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = math.min(460.0, size.width - 2 * AppSpacing.lg);
    final height = math.min(560.0, size.height - 2 * AppSpacing.xl);

    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: SizedBox(
        width: width,
        height: height,
        child: AnimatedBuilder(
          animation: NotificationsController.i,
          builder: (context, _) {
            final controller = NotificationsController.i;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DialogHeader(onClose: () => Navigator.pop(context)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  child: _PermissionTile(controller: controller),
                ),
                const Divider(height: 1),
                Expanded(
                  child: controller.items.isEmpty
                      ? const _EmptyNotices()
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.sm,
                          ),
                          itemCount: controller.items.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, index) => _NoticeTile(
                            notice: controller.items[index],
                            onTap: widget.onOpenNotice == null
                                ? null
                                : () {
                                    final notice = controller.items[index];
                                    Navigator.of(context).pop();
                                    widget.onOpenNotice!(notice);
                                  },
                          ),
                        ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      TextButton.icon(
                        onPressed: controller.items.isEmpty
                            ? null
                            : controller.clearAll,
                        icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                        label: const Text('Limpiar todo'),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cerrar'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DialogHeader extends StatelessWidget {
  final VoidCallback onClose;

  const _DialogHeader({required this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(
            Icons.notifications_outlined,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Notificaciones',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Cerrar',
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  final NotificationsController controller;

  const _PermissionTile({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    if (!controller.webSupported) {
      return const _PermissionLine(
        icon: Icons.desktop_windows_outlined,
        text: 'Los avisos del navegador solo están disponibles en la versión '
            'web. Aquí seguirás viendo la campana.',
      );
    }

    return switch (controller.permission) {
      WebNotificationPermission.granted => _PermissionLine(
          icon: Icons.check_circle_outline,
          text: controller.pushSupported
              ? 'Avisos activados, incluso con la app cerrada.'
              : 'Avisos del navegador activados mientras la app esté abierta.',
        ),
      WebNotificationPermission.denied => const _PermissionLine(
          icon: Icons.block_outlined,
          text: 'El navegador ha bloqueado los avisos. Actívalos en los '
              'permisos del sitio.',
        ),
      WebNotificationPermission.unsupported => const _PermissionLine(
          icon: Icons.desktop_windows_outlined,
          text: 'Este navegador no admite notificaciones web.',
        ),
      _ => Row(
          children: [
            Expanded(
              child: Text(
                controller.pushSupported
                    ? 'Activa los avisos para enterarte aunque la app esté '
                        'cerrada.'
                    : 'Activa los avisos del navegador para enterarte aunque '
                        'estés en otra pestaña.',
                style: muted,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            FilledButton.tonalIcon(
              onPressed: controller.requestPermission,
              icon: const Icon(Icons.notifications_active_outlined, size: 18),
              label: const Text('Activar'),
            ),
          ],
        ),
    };
  }
}

class _PermissionLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _PermissionLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _NoticeTile extends StatelessWidget {
  final AppNotice notice;
  final VoidCallback? onTap;

  const _NoticeTile({required this.notice, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = DateTime.now();
    final sameDay = notice.createdAt.year == today.year &&
        notice.createdAt.month == today.month &&
        notice.createdAt.day == today.day;
    final time = sameDay
        ? formatTime(notice.createdAt)
        : formatShortDate(notice.createdAt);
    final icon = switch (notice.kind) {
      AppNoticeKind.shiftPublished => Icons.event_available_outlined,
      AppNoticeKind.shiftChanged => Icons.edit_calendar_outlined,
      AppNoticeKind.shiftCancelled => Icons.event_busy_outlined,
      AppNoticeKind.shiftAssigned => Icons.event_note_outlined,
      AppNoticeKind.listConfirmed => Icons.inventory_2_outlined,
      AppNoticeKind.taskAssigned => Icons.assignment_outlined,
      AppNoticeKind.taskUrgent => Icons.assignment_late_outlined,
      AppNoticeKind.taskCompleted => Icons.task_alt,
      AppNoticeKind.incidentCreated => Icons.report_problem_outlined,
      AppNoticeKind.incidentResolved => Icons.check_circle_outline,
      AppNoticeKind.nightFinalized => Icons.bedtime_outlined,
      AppNoticeKind.stockLow => Icons.inventory_outlined,
      AppNoticeKind.stockOut => Icons.production_quantity_limits,
      AppNoticeKind.other => Icons.notifications_outlined,
    };

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        foregroundColor: theme.colorScheme.onPrimaryContainer,
        child: Icon(icon, size: 20),
      ),
      title: Text(
        notice.title,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(notice.body),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            time,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpacing.xxs),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
      isThreeLine: true,
      onTap: onTap,
    );
  }
}

class _EmptyNotices extends StatelessWidget {
  const _EmptyNotices();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.notifications_none,
              size: 36,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'No hay avisos todavía',
              style: theme.textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xs),
            const MutedText(
              'Aquí aparecerán tus avisos de turnos, tareas, incidencias, '
              'listas y stock.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
