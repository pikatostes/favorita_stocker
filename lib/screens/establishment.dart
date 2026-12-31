import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_design.dart';
import '../auth_controller.dart';
import '../db.dart';
import '../establishments.dart';
import '../widgets/app_logo.dart';
import '../widgets/app_ui.dart';
import 'venue_setup.dart';

/// Carga los establecimientos de la cuenta. Se sustituye en los tests.
typedef EstablishmentsLoader = Future<List<Establishment>> Function();

/// Primera pantalla de una cuenta sin establecimiento activo: crear uno, unirse
/// con un código o elegir entre los que ya tiene.
class EstablishmentGateScreen extends StatelessWidget {
  final EstablishmentsLoader? load;

  const EstablishmentGateScreen({super.key, this.load});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppLogo(height: 56),
                  const SizedBox(height: AppSpacing.xl),
                  Text(
                    'Tu establecimiento',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Crea el tuyo si llevas un local, o únete al de tu equipo '
                    'con el código que te dé su administrador.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  EstablishmentCard(load: load),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: () => AuthController.i.logout(),
                    child: const Text('Cerrar sesión'),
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

/// Establecimientos de la cuenta: cambiar entre ellos, crear, unirse y, para
/// los administradores, nombre y código de invitación.
class EstablishmentCard extends StatefulWidget {
  final EstablishmentsLoader? load;

  const EstablishmentCard({super.key, this.load});

  @override
  State<EstablishmentCard> createState() => _EstablishmentCardState();
}

class _EstablishmentCardState extends State<EstablishmentCard> {
  late Future<List<Establishment>> _items = _load();
  bool _busy = false;

  Future<List<Establishment>> _load() => (widget.load ?? Db.i.establishments)();

  /// Ejecuta una acción que puede cambiar de establecimiento. Si lo hace, la
  /// app se reconstruye y este widget desaparece.
  Future<void> _run(Future<void> Function() action, [String? done]) async {
    if (_busy) return;
    setState(() => _busy = true);
    final error = await AuthController.i.updateEstablishment(action);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _items = _load();
    });
    final message = error ?? done;
    if (message == null) return;
    showAppSnack(
      context,
      message,
      tone: error == null ? AppTone.success : AppTone.danger,
    );
  }

  Future<String?> _ask({
    required String title,
    required String label,
    required String confirm,
    String initial = '',
    int? maxLength,
  }) =>
      showDialog<String>(
        context: context,
        builder: (_) => _TextDialog(
          title: title,
          label: label,
          confirm: confirm,
          initial: initial,
          maxLength: maxLength,
        ),
      );

  Future<void> _create() async {
    final name = await _ask(
      title: 'Crear establecimiento',
      label: 'Nombre del local',
      confirm: 'Crear',
      maxLength: 80,
    );
    if (name != null) await _run(() => Db.i.createEstablishment(name));
  }

  Future<void> _join() async {
    final code = await _ask(
      title: 'Unirme a un establecimiento',
      label: 'Código de invitación',
      confirm: 'Unirme',
    );
    if (code != null) await _run(() => Db.i.joinEstablishment(code));
  }

  Future<void> _rename(Establishment item) async {
    final name = await _ask(
      title: 'Cambiar nombre',
      label: 'Nombre del local',
      confirm: 'Guardar',
      initial: item.name,
      maxLength: 80,
    );
    if (name == null) return;
    await _run(() => Db.i.renameEstablishment(name), 'Nombre actualizado.');
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      showAppSnack(context, 'Código copiado.', tone: AppTone.success);
    }
  }

  Future<void> _regenerate() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Cambiar código de invitación',
      message: 'El código actual dejará de funcionar. Quien ya está en el '
          'equipo no se ve afectado.',
      confirmLabel: 'Cambiar código',
    );
    if (ok) await _run(Db.i.regenerateJoinCode, 'Código cambiado.');
  }

  List<Widget> _tiles(Establishment item) {
    final code = item.joinCode;
    return [
      ListTile(
        leading: Icon(
          item.isCurrent ? Icons.storefront : Icons.storefront_outlined,
        ),
        title: Text(item.name),
        subtitle: Text(
          item.isCurrent ? '${item.roleLabel} · En uso' : item.roleLabel,
        ),
        selected: item.isCurrent,
        onTap: item.isCurrent || _busy
            ? null
            : () => _run(() => Db.i.setActiveEstablishment(item.id)),
        trailing: !item.isCurrent
            ? const Icon(Icons.chevron_right)
            : item.isAdmin
                ? IconButton(
                    tooltip: 'Cambiar nombre',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: _busy ? null : () => _rename(item),
                  )
                : null,
      ),
      if (item.isCurrent && item.isAdmin)
        ListTile(
          leading: const Icon(Icons.tune),
          title: const Text('Configurar local'),
          subtitle: const Text('Horario, plantas, turnos y stock'),
          trailing: const Icon(Icons.chevron_right),
          enabled: !_busy,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const VenueSetupScreen()),
          ),
        ),
      if (item.isCurrent && code != null)
        ListTile(
          leading: const Icon(Icons.group_add_outlined),
          title: const Text('Código de invitación'),
          subtitle: SelectableText(code),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Copiar código',
                icon: const Icon(Icons.copy_outlined),
                onPressed: () => _copyCode(code),
              ),
              IconButton(
                tooltip: 'Cambiar código',
                icon: const Icon(Icons.refresh),
                onPressed: _busy ? null : _regenerate,
              ),
            ],
          ),
        ),
      const Divider(height: 1),
    ];
  }

  @override
  Widget build(BuildContext context) => Card(
        child: FutureBuilder<List<Establishment>>(
          future: _items,
          builder: (context, snapshot) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (snapshot.connectionState != ConnectionState.done || _busy)
                const LinearProgressIndicator(),
              if (snapshot.hasError)
                ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: const Text('No se pudieron cargar tus locales'),
                  subtitle: Text(describeDbError(snapshot.error!)),
                  trailing: IconButton(
                    tooltip: 'Reintentar',
                    icon: const Icon(Icons.refresh),
                    onPressed: () => setState(() => _items = _load()),
                  ),
                ),
              for (final item in snapshot.data ?? const <Establishment>[])
                ..._tiles(item),
              ListTile(
                leading: const Icon(Icons.add_business_outlined),
                title: const Text('Crear establecimiento'),
                enabled: !_busy,
                onTap: _create,
              ),
              ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('Unirme con un código'),
                enabled: !_busy,
                onTap: _join,
              ),
            ],
          ),
        ),
      );
}

/// Diálogo de un solo campo obligatorio. Devuelve el texto o `null`.
class _TextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String confirm;
  final String initial;
  final int? maxLength;

  const _TextDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.initial,
    this.maxLength,
  });

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  final _form = GlobalKey<FormState>();
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, _text.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Form(
          key: _form,
          child: TextFormField(
            controller: _text,
            autofocus: true,
            maxLength: widget.maxLength,
            decoration: InputDecoration(labelText: widget.label),
            onFieldSubmitted: (_) => _submit(),
            validator: (value) => (value ?? '').trim().isEmpty
                ? 'Este campo es obligatorio.'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: _submit,
            child: Text(widget.confirm),
          ),
        ],
      );
}
