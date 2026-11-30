import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../auth/auth_gate.dart';
import '../config/app_config.dart';
import '../i18n/tr.dart';
import '../theme/tokens.dart';
import '../web/startup_splash.dart';
import 'app_logo.dart';
import 'startup_loading.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SplashScreen — 2.4s glow-sweep startup splash for BrandLift POS.
//
// Timeline (single AnimationController, no extra packages):
//   0.00–0.32  logo tile scales in (0.82 → 1.0) and fades up
//   0.08–0.66  soft radial halo pulses outward behind the tile
//   0.18–0.70  a light band sweeps across the tile, then fades away
//   0.42–0.78  product name rises out of a clipped mask
//   0.62–0.90  tagline fades in
//   0.90–1.00  short hold; a small loader shows until the app is ready
//
// ONE splash from page load until the first real screen (login, dashboard,
// error…): `init` (Firebase etc.) runs in parallel, then AuthGate is built
// underneath while the splash stays on top until no startup loading screen
// (see StartupLoading) is left. Only then does the splash fade out.
//
// On web, web/index.html shows this same splash while the engine boots and
// keeps it on top until it is told the app is ready (hideStartupSplash), so
// the logo is never shown twice.
//
// If `init` fails it shows the error with a "Try again" button.
// ─────────────────────────────────────────────────────────────────────────────

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.init, this.app = const AuthGate()});

  /// Start-up work; called once, and again on every "Try again".
  final Future<void> Function() init;

  /// Built under the splash once `init` succeeds (tests pass their own).
  final Widget app;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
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

  /// Fades the splash out once the app is ready.
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  bool _initDone = false;
  bool _resumeOnForeground = false;
  Object? _initError;
  bool _showError = false;
  bool _retrying = false;

  /// The first real screen is showing: the splash is fading / gone.
  bool _ready = false;
  bool _splashGone = false;
  bool _checkScheduled = false;

  /// Index into [_statusMessages]; advances every 1.8s, the last one stays.
  int _statusStep = 0;
  Timer? _statusTimer;

  /// Safety net: never hide the app behind the splash for too long. If a
  /// startup screen (e.g. "Opening your cafe…") is still loading this long
  /// after start-up, show it, so the user sees what is going on.
  static const _maxWaitAfterInit = Duration(seconds: 12);
  Timer? _maxWaitTimer;
  bool _waitedTooLong = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    StartupLoading.active.addListener(_scheduleReadyCheck);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _ready) return;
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
    if (_ready || _controller.isCompleted) return;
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
    Object? error;
    try {
      await widget.init();
    } catch (e) {
      error = e;
    }
    if (!mounted) return;
    if (error == null && !_ready) {
      _maxWaitTimer?.cancel();
      _maxWaitTimer = Timer(_maxWaitAfterInit, () {
        _waitedTooLong = true;
        _scheduleReadyCheck();
      });
    }
    setState(() {
      _initDone = true;
      _initError = error;
      if (error == null) _showError = false;
    });
    _maybeShowError();
    _scheduleReadyCheck();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _statusTimer ??= Timer.periodic(const Duration(milliseconds: 1800), (t) {
        if (!mounted || _statusStep >= _statusMessages.length - 1) {
          t.cancel();
          return;
        }
        setState(() => _statusStep++);
      });
      _maybeShowError();
      _scheduleReadyCheck();
    }
  }

  void _maybeShowError() {
    if (!_controller.isCompleted || !_initDone || _initError == null) return;
    setState(() {
      _showError = true;
      _retrying = false;
    });
  }

  /// Checks after the next frame (so screens that swap in the same frame,
  /// e.g. "Loading…" → "Checking your account…", don't count as ready).
  void _scheduleReadyCheck() {
    if (_ready || _checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted || _ready) return;
      final appShown = _initError == null
          ? StartupLoading.active.value == 0 || _waitedTooLong
          : _showError;
      if (_controller.isCompleted && _initDone && appShown) _finish();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _finish() {
    _maxWaitTimer?.cancel();
    _ready = true;
    StartupLoading.done = true;
    hideStartupSplash();
    if (kIsWeb) {
      // The HTML splash covers this one and fades out itself.
      setState(() => _splashGone = true);
      return;
    }
    _exit.forward().whenComplete(() {
      if (mounted) setState(() => _splashGone = true);
    });
  }

  void _retry() {
    if (_retrying) return;
    setState(() {
      _retrying = true;
      _initDone = false;
      _initError = null;
    });
    _awaitInit();
  }

  Widget _buildError(Palette palette) {
    return Scaffold(
      backgroundColor: palette.canvas,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFC2410C)),
                const SizedBox(height: 16),
                Text(
                  tr('Could not start BrandLift POS'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: palette.ink),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Please check the internet connection and try again. On iPhone, don\'t use Private browsing and turn off content blockers for this site.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.inkMuted),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _retrying ? null : _retry,
                  icon: _retrying
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh),
                  label: Text(tr('Try again')),
                ),
                const SizedBox(height: 16),
                Text(
                  '${_initError ?? ''}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: palette.inkMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    StartupLoading.active.removeListener(_scheduleReadyCheck);
    _statusTimer?.cancel();
    _maxWaitTimer?.cancel();
    _exit.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? Palette.dark : Palette.light;

    // The app itself, built underneath the splash as soon as it can be.
    final Widget app = _showError
        ? _buildError(palette)
        : (_initDone && _initError == null)
            ? widget.app
            : ColoredBox(color: palette.canvas);

    return Stack(
      fit: StackFit.expand,
      children: [
        app,
        if (!_splashGone)
          FadeTransition(
            opacity: ReverseAnimation(_exit),
            child: AbsorbPointer(child: _buildSplash(palette)),
          ),
      ],
    );
  }

  Widget _buildSplash(Palette palette) {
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
                                  child: BrandMark(size: logoSize),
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
                      const SizedBox(height: 30),
                      // Loader: stays until the app's first screen is ready.
                      AnimatedOpacity(
                        opacity: _controller.isCompleted ? 1 : 0,
                        duration: const Duration(milliseconds: 400),
                        child: _StatusChip(
                          palette: palette,
                          message: _statusMessages[_statusStep],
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

/// Short product messages under the loader; the last one stays.
/// Keep in sync with the list in web/index.html.
const List<String> _statusMessages = [
  'Preparing your counter…',
  'Loading your menu…',
  'Setting up tables & orders…',
  'Connecting to the kitchen…',
  "Syncing today's sales…",
  'Almost ready…',
];

/// Spinner + status message in a soft pill (same look as web/index.html).
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.palette, required this.message});

  final Palette palette;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: palette.border),
        boxShadow: const [
          BoxShadow(color: Color(0x0D101828), blurRadius: 2, offset: Offset(0, 1)),
          BoxShadow(color: Color(0x0A101828), blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: palette.primary,
              backgroundColor: palette.primary.withValues(alpha: 0.18),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero).animate(animation),
                  child: child,
                ),
              ),
              child: Text(
                message,
                key: ValueKey(message),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.1,
                  color: palette.inkMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
