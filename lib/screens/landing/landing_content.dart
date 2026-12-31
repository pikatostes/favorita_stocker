import 'package:flutter/material.dart';

/// Textos de la portada. Los comparten la versión actual y la legacy.
abstract final class LandingCopy {
  static const heroTitle = 'Todo tu local, en una sola app';
  static const heroBody =
      'Turnos, tareas, incidencias, stock y pedidos para bares, restaurantes, '
      'cafeterías y cualquier negocio de hostelería. Crea tu cuenta, registra '
      'tu establecimiento y empieza a usarla.';

  static const register = 'Registrar mi local';
  static const howItWorks = 'Ver cómo funciona';

  static const stepsTitle = 'De la cuenta al primer turno, en cuatro pasos';
  static const stepsIntro =
      '¿Tu local ya la usa? Crea tu cuenta y únete con el código de invitación '
      'que te dé su administrador.';

  static const shiftsTitle = 'Antes de abrir, cada zona tiene su equipo';
  static const shiftsBody =
      'Genera el horario del mes con los días, los tramos y el mínimo de gente '
      'por zona que tú decidas. La app reparte las horas entre el equipo; tú '
      'retocas y publicas, y cada persona recibe el aviso de su turno.';

  static const boardTitle = 'Con el local lleno, nada se queda en el aire';
  static const boardBody =
      'Las tareas tienen responsable, prioridad y fecha, y las de siempre se '
      'repiten solas. Si algo se rompe, cualquiera lo apunta en el momento y '
      'se sigue hasta que está resuelto.';

  static const cratesTitle = 'Al cerrar, apuntas lo gastado y las cajas salen '
      'hechas';
  static const cratesBody =
      'Cada zona guarda su lista y el stock se descuenta solo. La app calcula '
      'qué cajas hay que reponer, aprovecha los huecos y las reparte en los '
      'viajes justos. Pruébalo aquí: es el mismo cálculo que usa la app.';

  static const forecastTitle = 'Y al día siguiente, ya sabes qué reponer';
  static const forecastBody =
      'La previsión aprende de las listas que guardas: parte de tus últimas '
      'ocho jornadas comparables, da más peso a las recientes y añade el '
      'margen que tú decidas. Cuando hay datos de otros años, también tiene en cuenta la '
      'época.';

  static const featuresTitle = 'Se adapta a tu local, no al revés';
  static const audienceTitle = 'Para cualquier local de hostelería';

  static const closingTitle = '¿Empezamos con tu local?';
  static const closingBody =
      'Crea tu cuenta, registra tu establecimiento e invita a tu equipo. Si ya '
      'tienes cuenta, entra directamente.';
}

typedef LandingItem = ({IconData icon, String title, String body});

/// Puesta en marcha, en el orden real de la app.
const List<LandingItem> landingSteps = [
  (
    icon: Icons.person_add_alt_1,
    title: 'Crea tu cuenta',
    body: 'Con tu nombre, un email y una contraseña.',
  ),
  (
    icon: Icons.storefront,
    title: 'Registra tu local',
    body: 'Ponle nombre y serás su administrador. Ya trae categorías, tipos de '
        'caja y unidades de medida básicas.',
  ),
  (
    icon: Icons.tune,
    title: 'Configúralo',
    body: 'Indica tu horario y tus zonas, sube el logotipo y añade los '
        'productos con los que trabajas.',
  ),
  (
    icon: Icons.group_add,
    title: 'Invita al equipo',
    body: 'Comparte el código de invitación y cada persona entra con su propia '
        'cuenta.',
  ),
];

const List<LandingItem> landingFeatures = [
  (
    icon: Icons.schedule,
    title: 'Tu horario y tus zonas',
    body: 'Sala, barra, terraza… Tú decides los días, las horas y las zonas, '
        'también si cierras de madrugada. Una de ellas puede llevar su propio '
        'stock.',
  ),
  (
    icon: Icons.badge_outlined,
    title: 'Cada persona ve lo suyo',
    body: 'Quien administra ve el local entero; el equipo, sus turnos y sus '
        'tareas; y mantenimiento, la lista de lo que hay que reponer.',
  ),
  (
    icon: Icons.inventory_2_outlined,
    title: 'Stock al día',
    body: 'Baja con cada lista y sube al recibir un pedido. Si un producto se '
        'está acabando, recibes un aviso.',
  ),
  (
    icon: Icons.local_shipping_outlined,
    title: 'Pedidos a proveedores',
    body: 'Prepáralos a partir de lo consumido y expórtalos en PDF o imagen. '
        'Lo que no llega pasa a un pedido nuevo.',
  ),
  (
    icon: Icons.add_business_outlined,
    title: 'Varios locales, una cuenta',
    body: 'Cambia de establecimiento cuando quieras. Cada uno tiene su equipo '
        'y sus datos, separados de los demás.',
  ),
  (
    icon: Icons.insights,
    title: 'Consumo a la vista',
    body: 'Compara productos y periodos en una gráfica para decidir con datos '
        'qué comprar y cuánto.',
  ),
];

const List<(String, String)> landingAudience = [
  (
    'Bares y pubs',
    'La barra apunta lo gastado antes de cerrar y la reposición queda '
        'preparada, con sus cajas y sus viajes.',
  ),
  (
    'Restaurantes y cafeterías',
    'El horario del mes, las tareas de cada día y los pedidos de bebida dejan '
        'de estar repartidos entre papeles y chats.',
  ),
  (
    'Locales con varias zonas',
    'Cada zona tiene su equipo, su lista y sus incidencias, y tú las ves todas '
        'juntas.',
  ),
  (
    'Quien lleva más de un local',
    'Una sola cuenta para pasar de uno a otro sin mezclar turnos, productos ni '
        'equipos.',
  ),
];

/// Estilo de titular de cada versión de la portada (`landingDisplay`).
typedef LandingDisplay = TextStyle Function(double size, Color color);

/// Titular de sección con entradilla opcional y su contenido.
class LandingSection extends StatelessWidget {
  final String title;
  final String? intro;
  final Color ink;
  final LandingDisplay display;
  final Widget child;

  const LandingSection({
    super.key,
    required this.title,
    this.intro,
    required this.ink,
    required this.display,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: display(
                MediaQuery.sizeOf(context).width < 900 ? 32 : 48,
                ink,
              ),
            ),
          ),
          if (intro != null) ...[
            const SizedBox(height: 16),
            Text(
              intro!,
              style: TextStyle(fontSize: 18, height: 1.55, color: ink),
            ),
          ],
          const SizedBox(height: 40),
          child,
        ],
      );
}

/// Rejilla de una a [columns] columnas: icono (o número de paso), título y
/// explicación.
class LandingGrid extends StatelessWidget {
  final List<LandingItem> items;
  final int columns;
  final bool numbered;
  final Color ink;
  final Color accent;
  final LandingDisplay display;

  const LandingGrid({
    super.key,
    required this.items,
    required this.columns,
    this.numbered = false,
    required this.ink,
    required this.accent,
    required this.display,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final count = width >= 960 ? columns : (width >= 560 ? 2 : 1);
          return Column(
            children: [
              for (var row = 0; row < items.length; row += count) ...[
                if (row > 0) const SizedBox(height: 40),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = row; i < row + count; i++) ...[
                      if (i > row) const SizedBox(width: 40),
                      Expanded(
                        child: i < items.length
                            ? _item(i, items[i])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          );
        },
      );

  Widget _item(int index, LandingItem item) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (numbered)
            Text('${index + 1}', style: display(56, accent))
          else
            Icon(item.icon, size: 36, color: accent),
          const SizedBox(height: 12),
          Text(item.title, style: display(22, ink)),
          const SizedBox(height: 8),
          Text(
            item.body,
            style: TextStyle(fontSize: 17, height: 1.5, color: ink),
          ),
        ],
      );
}

/// Lista a dos columnas: a quién va dirigido y qué obtiene.
class LandingAudienceList extends StatelessWidget {
  final Color ink;
  final Color divider;
  final LandingDisplay display;

  const LandingAudienceList({
    super.key,
    required this.ink,
    required this.divider,
    required this.display,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (who, what) in landingAudience) ...[
                Divider(height: 1, color: divider),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 26),
                  child: Flex(
                    direction: wide ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: wide ? constraints.maxWidth * 0.42 : null,
                        child: Text(who, style: display(22, ink)),
                      ),
                      const SizedBox(height: 10),
                      Flexible(
                        flex: wide ? 1 : 0,
                        child: Text(
                          what,
                          style: TextStyle(
                            fontSize: 18,
                            height: 1.5,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      );
}
