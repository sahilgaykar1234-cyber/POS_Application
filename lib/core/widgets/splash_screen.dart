import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../auth/auth_gate.dart';
import '../config/app_config.dart';
import '../i18n/tr.dart';
import '../theme/tokens.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SplashScreen — 2.4s glow-sweep startup splash for BrandLift POS.
//
// Timeline (single AnimationController, no extra packages):
//   0.00–0.32  logo tile scales in (0.82 → 1.0) and fades up
//   0.08–0.66  soft radial halo pulses outward behind the tile
//   0.18–0.70  a light band sweeps across the tile, then fades away
//   0.42–0.78  product name rises out of a clipped mask
//   0.62–0.90  tagline fades in
//   0.90–1.00  short hold, then cross-fade into AuthGate
//
// The splash still waits for `initFuture` (Firebase etc.) and never navigates
// before BOTH the animation and initialisation have finished.
// ─────────────────────────────────────────────────────────────────────────────

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.initFuture});

  final Future<void> initFuture;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..addStatusListener(_onStatus);

  late final Animation<double> _tileScale = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.32, curve: Curves.easeOutCubic),
  ).drive(Tween<double>(begin: 0.82, end: 1.0));

  late final Animation<double> _tileOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.24, curve: Curves.easeOut),
  );

  late final Animation<double> _halo = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.08, 0.66, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _sweep = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.18, 0.70, curve: Curves.easeInOut),
  );

  late final Animation<double> _titleReveal = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.42, 0.78, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _taglineOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.62, 0.90, curve: Curves.easeOut),
  );

  bool _initDone = false;
  bool _navigating = false;
  bool _resumeOnForeground = false;
  Object? _initError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _navigating) return;
      if (kIsWeb) {
        // web/index.html plays this same splash animation while the engine
        // boots, so jump to the end state instead of replaying it.
        _controller.value = 1.0;
        return;
      }
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (reduceMotion) {
        // Skip most of the motion; jump close to the end state.
        _controller.value = 0.9;
      }
      _controller.forward();
    });
    _awaitInit();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_navigating || _controller.isCompleted) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _resumeOnForeground = _controller.isAnimating;
      if (_resumeOnForeground) {
        _controller.stop();
      }
    } else if (state == AppLifecycleState.resumed && _resumeOnForeground) {
      _resumeOnForeground = false;
      _controller.forward();
    }
  }

  Future<void> _awaitInit() async {
    try {
      await widget.initFuture;
    } catch (error) {
      _initError = error;
    }
    if (!mounted) return;
    _initDone = true;
    _maybeNavigate();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _maybeNavigate();
    }
  }

  void _maybeNavigate() {
    if (!_controller.isCompleted || !_initDone || _navigating) return;
    _navigate();
  }

  void _navigate() {
    if (!mounted || _navigating) return;
    if (_initError != null) {
      _showRetryDialog();
      return;
    }
    _navigating = true;
    // Cross-fade into the existing AuthGate: no blank frame between routes.
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const AuthGate(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: Duration.zero,
      ),
    );
  }

  void _showRetryDialog() {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Could not connect')),
        content: Text('$_initError'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              setState(() {
                _initDone = false;
                _initError = null;
                _navigating = false;
              });
              _awaitInit();
            },
            child: Text(tr('Retry')),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? Palette.dark : Palette.light;
    final shortestSide = MediaQuery.sizeOf(context).shortestSide;
    final logoSize = (shortestSide * 0.22).clamp(76.0, 104.0);
    final haloRadius = BorderRadius.circular(logoSize * 0.27);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final halo = _halo.value;
                  final sweep = _sweep.value;
                  final glowAlpha = 0.5 * math.sin(math.pi * sweep);
                  final sweepCenter = -0.5 + 2.0 * sweep;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Halo and sweep are painted outside layout bounds, so
                      // they never shift the logo or the text below it.
                      SizedBox(
                        width: logoSize,
                        height: logoSize,
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            Opacity(
                              opacity: ((1 - halo) * 0.85).clamp(0.0, 1.0),
                              child: Transform.scale(
                                scale: 0.8 + 0.9 * halo,
                                child: SizedBox(
                                  width: logoSize * 1.7,
                                  height: logoSize * 1.7,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: [
                                          palette.primary.withValues(
                                            alpha: 0.30,
                                          ),
                                          palette.primary.withValues(
                                            alpha: 0.08,
                                          ),
                                          Colors.transparent,
                                        ],
                                        stops: const [0.0, 0.45, 1.0],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: Opacity(
                                opacity: _tileOpacity.value,
                                child: Transform.scale(
                                  scale: _tileScale.value,
                                  child: _BrandMark(size: logoSize),
                                ),
                              ),
                            ),
                            if (glowAlpha > 0.01)
                              Positioned.fill(
                                child: ClipRRect(
                                  borderRadius: haloRadius,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment(sweepCenter - 0.45, 0),
                                        end: Alignment(sweepCenter + 0.45, 0),
                                        colors: [
                                          Colors.white.withValues(alpha: 0),
                                          Colors.white.withValues(
                                            alpha: glowAlpha,
                                          ),
                                          Colors.white.withValues(alpha: 0),
                                        ],
                                      ),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: glowAlpha * 0.6,
                                        ),
                                        width: 1,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      // Product name rises out of a clipped mask.
                      ClipRect(
                        child: FractionalTranslation(
                          translation: Offset(0, 1.0 - _titleReveal.value),
                          child: Opacity(
                            opacity: _titleReveal.value.clamp(0.0, 1.0),
                            child: Text.rich(
                              const TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'BrandLift',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  TextSpan(
                                    text: ' POS',
                                    style: TextStyle(fontWeight: FontWeight.w400),
                                  ),
                                ],
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 28,
                                letterSpacing: -0.4,
                                height: 1.2,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Opacity(
                        opacity: _taglineOpacity.value,
                        child: Transform.translate(
                          offset: Offset(0, 6 * (1 - _taglineOpacity.value)),
                          child: Text(
                            AppConfig.appTagline,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: palette.inkMuted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The BrandLift "B + arrow" mark on an ember tile, so it stays legible on
/// both the light and dark splash backgrounds.
class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.size});

  final double size;

  static const Color _ember = Color(0xFFD65826);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.10),
      decoration: BoxDecoration(
        color: _ember,
        borderRadius: BorderRadius.circular(size * 0.27),
        boxShadow: [
          BoxShadow(
            color: _ember.withValues(alpha: 0.28),
            blurRadius: size * 0.24,
            offset: Offset(0, size * 0.07),
          ),
        ],
      ),
      child: Image.asset(
        'assets/images/brandlift_mark.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        color: Colors.white,
        colorBlendMode: BlendMode.srcIn,
      ),
    );
  }
}
