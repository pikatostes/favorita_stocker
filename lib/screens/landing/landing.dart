import 'dart:math';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_routes.dart';
import '../../theme.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/retro_art.dart';
import 'crate_art.dart';
import 'landing_content.dart';
import 'landing_demo.dart';
import 'landing_sections.dart';

/// Correo para los locales interesados. Se pasa al compilar
/// (`--dart-define=CONTACT_EMAIL=…`); sin él no se muestra «Pedir una demo».
const String _contactEmail = String.fromEnvironment('CONTACT_EMAIL');

/// Portada pública para cualquier local de hostelería: cómo empezar, una jornada
/// de trabajo con la app y sus particularidades. El reloj de la cabecera avanza
/// con el scroll.
class LandingScreen extends StatefulWidget {
  final String contactEmail;

  const LandingScreen({super.key, this.contactEmail = _contactEmail});

  @override
  State<LandingScreen> createState() => _LandingScreenState();
}

class _LandingScreenState extends State<LandingScreen> {
  static const double _headerHeight = 68;

  /// Minutos desde medianoche del primer día en cada parada de la página.
  static const _stops = [8 * 60, 10 * 60, 14 * 60, 24 * 60, 33 * 60];

  final _scroll = ScrollController();
  final _content = GlobalKey();
  final _steps = GlobalKey();
  final _stopKeys = [for (final _ in _stops) GlobalKey()];
  final _minutes = ValueNotifier<int>(_stops.first);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateClock);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _minutes.dispose();
    super.dispose();
  }

  /// Interpola la hora entre las dos paradas que rodean la posición actual.
  void _updateClock() {
    final content = _content.currentContext?.findRenderObject();
    if (content == null) return;
    final tops = [
      for (final key in _stopKeys)
        (key.currentContext!.findRenderObject()! as RenderBox)
            .localToGlobal(Offset.zero, ancestor: content)
            .dy,
    ];
    // Cada hora se alcanza cuando su franja llega a un tercio de la pantalla.
    final offset = _scroll.offset;
    final lead = min(offset, _scroll.position.viewportDimension / 3);
    final y = offset + lead;
    var minutes = _stops.last;
    for (var i = 0; i < tops.length - 1; i++) {
      if (y < tops[i + 1]) {
        final t = ((y - tops[i]) / (tops[i + 1] - tops[i])).clamp(0.0, 1.0);
        minutes = (_stops[i] + (_stops[i + 1] - _stops[i]) * t).round();
        break;
      }
    }
    _minutes.value = minutes;
  }

  void _open(String route) => Navigator.of(context).pushNamed(route);

  Future<void> _requestDemo() => launchUrl(
        Uri(
          scheme: 'mailto',
          path: widget.contactEmail,
          query: 'subject=${Uri.encodeComponent('Demo para mi local')}',
        ),
      );

  void _showSteps() {
    final target = _steps.currentContext!;
    Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 700),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
        // La portada tiene sus propios colores: no sigue el modo oscuro.
        data: AppPalettes.diner.light,
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _Header(
                  height: _headerHeight,
                  minutes: _minutes,
                  onLogin: () => _open(AppRoutes.login),
                  onRegister: () => _open(AppRoutes.register),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    child: Column(
                      key: _content,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _buildBands(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  List<Widget> _buildBands(BuildContext context) => [
        _Hero(
          key: _stopKeys[0],
          onRegister: () => _open(AppRoutes.register),
          onHowItWorks: _showSteps,
        ),
        const CheckerStrip(cell: 16),
        LandingBand(
          key: _steps,
          color: Colors.white,
          child: const LandingSection(
            title: LandingCopy.stepsTitle,
            intro: LandingCopy.stepsIntro,
            ink: AppColors.vintageBlack,
            display: landingDisplay,
            child: LandingGrid(
              items: landingSteps,
              columns: 4,
              numbered: true,
              ink: AppColors.vintageBlack,
              accent: AppColors.dinerRed,
              display: landingDisplay,
            ),
          ),
        ),
        LandingBand(
          key: _stopKeys[1],
          color: AppColors.vanillaCream,
          child: const LandingMoment(
            hour: '10:00',
            title: LandingCopy.shiftsTitle,
            body: LandingCopy.shiftsBody,
            ink: AppColors.vintageBlack,
            accent: AppColors.dinerRed,
            sample: ShiftSample(),
          ),
        ),
        LandingBand(
          key: _stopKeys[2],
          color: AppColors.dinerTurquoise,
          child: const LandingMoment(
            hour: '14:00',
            title: LandingCopy.boardTitle,
            body: LandingCopy.boardBody,
            ink: AppColors.vintageBlack,
            accent: AppColors.milkWhite,
            sample: BoardSample(),
          ),
        ),
        LandingBand(
          key: _stopKeys[3],
          color: AppColors.vintageBlack,
          child: const LandingMoment(
            hour: '00:00',
            title: LandingCopy.cratesTitle,
            body: LandingCopy.cratesBody,
            ink: AppColors.vanillaCream,
            accent: AppColors.mustardYellow,
            stacked: true,
            sample: CrateDemo(),
          ),
        ),
        LandingBand(
          key: _stopKeys[4],
          color: AppColors.midnightBlue,
          child: const LandingMoment(
            hour: '09:00',
            title: LandingCopy.forecastTitle,
            body: LandingCopy.forecastBody,
            ink: AppColors.vanillaCream,
            accent: AppColors.dinerTurquoise,
            sample: ForecastSample(),
          ),
        ),
        const CheckerStrip(cell: 16),
        const LandingBand(
          color: AppColors.vanillaCream,
          child: LandingSection(
            title: LandingCopy.featuresTitle,
            ink: AppColors.vintageBlack,
            display: landingDisplay,
            child: LandingGrid(
              items: landingFeatures,
              columns: 3,
              ink: AppColors.vintageBlack,
              accent: AppColors.dinerRed,
              display: landingDisplay,
            ),
          ),
        ),
        const LandingBand(
          color: Colors.white,
          child: LandingSection(
            title: LandingCopy.audienceTitle,
            ink: AppColors.vintageBlack,
            display: landingDisplay,
            child: LandingAudienceList(
              ink: AppColors.vintageBlack,
              divider: AppColors.peachSoda,
              display: landingDisplay,
            ),
          ),
        ),
        _Closing(
          onContact: widget.contactEmail.isEmpty ? null : _requestDemo,
          onLogin: () => _open(AppRoutes.login),
          onRegister: () => _open(AppRoutes.register),
        ),
      ];
}

ButtonStyle _solid(Color background, Color foreground) =>
    FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      minimumSize: const Size(0, 54),
      padding: const EdgeInsets.fromLTRB(26, 0, 29, 3),
      textStyle: const TextStyle(
        fontFamily: AppFonts.body,
        fontSize: 17,
        fontWeight: FontWeight.w800,
      ),
    );

final ButtonStyle _outline = OutlinedButton.styleFrom(
  foregroundColor: AppColors.vintageBlack,
  minimumSize: const Size(0, 54),
  padding: const EdgeInsets.fromLTRB(24, 0, 27, 3),
  textStyle: const TextStyle(
    fontFamily: AppFonts.body,
    fontSize: 17,
    fontWeight: FontWeight.w800,
  ),
);

class _Header extends StatelessWidget {
  final double height;
  final ValueNotifier<int> minutes;
  final VoidCallback onLogin;
  final VoidCallback onRegister;

  const _Header({
    required this.height,
    required this.minutes,
    required this.onLogin,
    required this.onRegister,
  });

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Material(
      // Blanco, como el fondo del archivo del logotipo.
      color: Colors.white,
      child: Container(
        height: height,
        padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 40),
        child: Row(
          children: [
            Expanded(child: AppLogo(height: compact ? 36 : 44)),
            // El reloj es un adorno del recorrido: no aporta nada leído.
            ExcludeSemantics(
              child: ValueListenableBuilder<int>(
                valueListenable: minutes,
                builder: (_, value, __) {
                  final hour = (value ~/ 60 % 24).toString().padLeft(2, '0');
                  final minute = (value % 60).toString().padLeft(2, '0');
                  return SizedBox(
                    width: compact ? 72 : 92,
                    child: Text(
                      '$hour:$minute',
                      textAlign: TextAlign.center,
                      style: landingDisplay(
                        compact ? 19 : 24,
                        AppColors.vintageBlack,
                      ),
                    ),
                  );
                },
              ),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!compact) ...[
                    Flexible(
                      child: TextButton(
                        onPressed: onRegister,
                        child: const Text('Crear cuenta', maxLines: 1),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: FilledButton(
                      style: compact
                          ? FilledButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                            )
                          : null,
                      onPressed: onLogin,
                      child: const Text('Entrar', maxLines: 1),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  final VoidCallback onRegister;
  final VoidCallback onHowItWorks;

  const _Hero({
    super.key,
    required this.onRegister,
    required this.onHowItWorks,
  });

  /// Caja casi llena: mezcla de bebidas y dos huecos por rellenar.
  static final List<Color> _caps = [
    for (var i = 0; i < 22; i++)
      i < 11
          ? AppColors.vanillaCream
          : i < 17
              ? AppColors.peachSoda
              : AppColors.mustardYellow,
  ];

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900;
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            LandingCopy.heroTitle,
            style: landingDisplay(
              wide
                  ? (size.width * 0.056).clamp(48, 84)
                  : (size.width * 0.115).clamp(34, 64),
              AppColors.vanillaCream,
            ),
          ),
        ),
        const SizedBox(height: 24),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: const Text(
            LandingCopy.heroBody,
            style: TextStyle(
              fontSize: 20,
              height: 1.5,
              color: AppColors.milkWhite,
            ),
          ),
        ),
        const SizedBox(height: 32),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            FilledButton(
              style: _solid(AppColors.mustardYellow, AppColors.vintageBlack),
              onPressed: onRegister,
              child: const Text(LandingCopy.register),
            ),
            OutlinedButton(
              style: _outline,
              onPressed: onHowItWorks,
              child: const Text(LandingCopy.howItWorks),
            ),
          ],
        ),
      ],
    );

    // La caja se sale por el borde: recortada a propósito, como en un cartel.
    final crateWidth = wide ? size.width * 0.56 : size.width * 1.05;
    final crate = ExcludeSemantics(
      child: Transform.rotate(
        angle: -0.14,
        child: CrateArt(
          width: crateWidth,
          capacity: 24,
          caps: _caps,
          color: AppColors.dinerTurquoise,
        ),
      ),
    );

    return ClipRect(
      child: ColoredBox(
        color: AppColors.dinerRed,
        child: wide
            ? ConstrainedBox(
                // Mínimo, no fijo: con letra grande la franja crece.
                constraints: BoxConstraints(
                  minHeight: (size.height - 68).clamp(600, 860),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      left: size.width * 0.58,
                      top: 90,
                      child: crate,
                    ),
                    Positioned(
                      left: size.width * 0.62,
                      bottom: 24,
                      child: const RetroMascot(height: 380),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1240),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 40,
                          vertical: 56,
                        ),
                        child: Row(
                          children: [
                            Expanded(flex: 54, child: copy),
                            const Spacer(flex: 46),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      size.width < 600 ? 20 : 40,
                      48,
                      20,
                      56,
                    ),
                    child: copy,
                  ),
                  SizedBox(
                    height: size.width * 0.5,
                    width: double.infinity,
                    child: Stack(
                      children: [
                        OverflowBox(
                          alignment: Alignment.topLeft,
                          maxWidth: double.infinity,
                          maxHeight: double.infinity,
                          child: Padding(
                            padding: EdgeInsets.only(left: size.width * 0.16),
                            child: crate,
                          ),
                        ),
                        Positioned(
                          left: 12,
                          bottom: 0,
                          child: RetroMascot(height: size.width * 0.46),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _Closing extends StatelessWidget {
  final VoidCallback? onContact;
  final VoidCallback onLogin;
  final VoidCallback onRegister;

  const _Closing({
    required this.onContact,
    required this.onLogin,
    required this.onRegister,
  });

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 900;
    return LandingBand(
      color: AppColors.mustardYellow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              LandingCopy.closingTitle,
              style: landingDisplay(
                compact ? 38 : 68,
                AppColors.vintageBlack,
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            LandingCopy.closingBody,
            style: TextStyle(
              fontSize: 19,
              height: 1.5,
              color: AppColors.vintageBlack,
            ),
          ),
          const SizedBox(height: 32),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              FilledButton(
                style: _solid(AppColors.dinerRed, AppColors.milkWhite),
                onPressed: onRegister,
                child: const Text(LandingCopy.register),
              ),
              OutlinedButton(
                style: _outline,
                onPressed: onLogin,
                child: const Text('Entrar'),
              ),
              if (onContact != null)
                OutlinedButton(
                  style: _outline,
                  onPressed: onContact,
                  child: const Text('Pedir una demo'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
