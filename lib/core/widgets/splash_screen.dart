import 'package:flutter/material.dart';

import '../auth/auth_gate.dart';
import '../config/app_config.dart';
import '../i18n/tr.dart';
import '../theme/tokens.dart';
import 'app_logo.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SplashScreen — ~2.6s logo-only startup splash for Cafe POS.
//
// Animates the new geometric AppLogo mark, product name, tagline, and
// startup readiness bar in parallel with initFuture before AuthGate.
// ─────────────────────────────────────────────────────────────────────────────

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.initFuture});

  final Future<void> initFuture;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..addStatusListener(_onStatus);

  late final AnimationController _exitController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  late final Animation<double> _iconScale = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.45, curve: Curves.easeOutCubic),
  ).drive(Tween<double>(begin: 0.88, end: 1.0));

  late final Animation<double> _iconOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.36, curve: Curves.easeOut),
  );

  late final Animation<double> _titleOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.24, 0.62, curve: Curves.easeOut),
  );

  late final Animation<Offset> _titleOffset = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.24, 0.62, curve: Curves.easeOutCubic),
  ).drive(Tween<Offset>(begin: const Offset(0, 10), end: Offset.zero));

  late final Animation<double> _taglineOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.42, 0.80, curve: Curves.easeOut),
  );

  late final Animation<double> _progressBar = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.35, 0.95, curve: Curves.easeInOutCubic),
  );

  late final Animation<double> _exitOpacity = CurvedAnimation(
    parent: _exitController,
    curve: Curves.easeInOut,
  ).drive(Tween<double>(begin: 1.0, end: 0.0));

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
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (reduceMotion) {
        _controller.value = 0.85;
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

  Future<void> _navigate() async {
    if (!mounted || _navigating) return;
    if (_initError != null) {
      _showRetryDialog();
      return;
    }
    _navigating = true;
    await _exitController.forward();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const AuthGate(),
        transitionDuration: Duration.zero,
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
    _exitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? Palette.dark : Palette.light;
    final shortestSide = MediaQuery.sizeOf(context).shortestSide;
    final logoSize = (shortestSide * 0.22).clamp(76.0, 104.0);

    return AnimatedBuilder(
      animation: _exitOpacity,
      builder: (context, child) => Opacity(
        opacity: _exitOpacity.value,
        child: child,
      ),
      child: Scaffold(
        backgroundColor: palette.canvas,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FadeTransition(
                      opacity: _iconOpacity,
                      child: ScaleTransition(
                        scale: _iconScale,
                        child: AppLogo.icon(
                          size: logoSize,
                          palette: palette,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) => Opacity(
                        opacity: _titleOpacity.value,
                        child: Transform.translate(
                          offset: _titleOffset.value,
                          child: child,
                        ),
                      ),
                      child: Text(
                        AppConfig.appName,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    FadeTransition(
                      opacity: _taglineOpacity,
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
                    const SizedBox(height: 24),
                    AnimatedBuilder(
                      animation: _controller,
                      builder: (context, _) {
                        final progress = _initDone
                            ? _progressBar.value
                            : (_progressBar.value * 0.85).clamp(0.0, 0.85);
                        return SizedBox(
                          width: 128,
                          height: 3,
                          child: ClipRRect(
                            borderRadius: Radii.controlR,
                            child: LinearProgressIndicator(
                              value: progress,
                              backgroundColor: palette.border,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                palette.primary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}