import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/auth_service.dart';
import '../../core/theme/tokens.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// "New: Grow" announcement, shown once per person on this device, plus the
/// NEW tag on the Grow tab until it is opened. Stored on the device only.
class GrowIntro {
  GrowIntro._();

  /// Tests switch the popup off (or on) without touching device storage.
  static bool? enabledOverride;

  /// For now the popup shows on every app load. Set to false to show it
  /// only once per person on each device.
  static bool everyLoad = true;

  static String get _who => AuthService.instance.currentUser?.uid ?? 'anon';
  static String get _seenKey => 'grow_intro_seen_v1_$_who';
  static String get _openedKey => 'grow_tab_opened_v1_$_who';

  /// True only when we know for sure it has not been shown yet.
  static Future<bool> shouldShowPopup() async {
    if (enabledOverride != null) return enabledOverride!;
    if (everyLoad) return true;
    try {
      return !((await SharedPreferences.getInstance()).getBool(_seenKey) ?? false);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> showNewTag() async {
    if (enabledOverride != null) return enabledOverride!;
    try {
      return !((await SharedPreferences.getInstance()).getBool(_openedKey) ?? false);
    } catch (_) {
      return false;
    }
  }

  static Future<void> markPopupSeen() => _set(_seenKey);
  static Future<void> markTabOpened() => _set(_openedKey);

  static Future<void> _set(String key) async {
    if (enabledOverride != null) return;
    try {
      await (await SharedPreferences.getInstance()).setBool(key, true);
    } catch (_) {}
  }
}

/// Shows the popup. Returns true when they tapped "Try it now".
Future<bool> showGrowIntro(BuildContext context) async {
  final r = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const GrowIntroDialog(),
  );
  await GrowIntro.markPopupSeen();
  return r == true;
}

class GrowIntroDialog extends StatelessWidget {
  const GrowIntroDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Dialog(
      key: const Key('grow-intro'),
      insetPadding: const EdgeInsets.all(Space.lg),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const GrowIntroAnimation(),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, Space.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(color: p.primaryTint, borderRadius: BorderRadius.circular(99)),
                      child: Text(tr('NEW'), style: TextStyle(color: p.primaryHover, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1)),
                    ),
                    const SizedBox(height: Space.sm),
                    Text(tr('Meet Grow — your daily marketing, ready-made'), style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: Space.sm),
                    Text(
                      tr('Every day Grow makes a post, reel or offer for your cafe from your own sales. You just check it and tap Post.'),
                      style: TextStyle(color: p.inkMuted, fontSize: 14, height: 1.4),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(key: const Key('grow-intro-skip'), onPressed: () => Navigator.pop(context, false), child: Text(tr('Skip'))),
                    const SizedBox(width: Space.sm),
                    FilledButton.icon(
                      key: const Key('grow-intro-try'),
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.campaign, size: 18),
                      label: Text(tr('Try it now')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A 6-second looping demo drawn in Flutter (no GIF to download):
/// idea card → poster builds → Post tapped → "Posted" tick.
class GrowIntroAnimation extends StatefulWidget {
  const GrowIntroAnimation({super.key});

  @override
  State<GrowIntroAnimation> createState() => _GrowIntroAnimationState();
}

class _GrowIntroAnimationState extends State<GrowIntroAnimation> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 230,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [p.primary, p.violet]),
      ),
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          // Whole scene fades out at the very end so the loop restarts cleanly.
          final fade = 1 - _seg(t, 0.94, 1.0);
          final ideaIn = Curves.easeOutCubic.transform(_seg(t, 0.0, 0.12));
          final poster = _seg(t, 0.18, 0.5);
          final badge = Curves.elasticOut.transform(_seg(t, 0.42, 0.6));
          final finger = Curves.easeInOutCubic.transform(_seg(t, 0.55, 0.68));
          final press = _seg(t, 0.68, 0.72) - _seg(t, 0.72, 0.76);
          final done = Curves.easeOutBack.transform(_seg(t, 0.76, 0.86));
          return Opacity(
            opacity: fade,
            child: Stack(
              children: [
                // Floating sparkles.
                for (var i = 0; i < 6; i++)
                  Positioned(
                    left: 20.0 + i * 70,
                    top: 20 + 14 * math.sin(t * 2 * math.pi + i),
                    child: Icon(Icons.auto_awesome, size: 12 + (i % 3) * 4, color: Colors.white.withValues(alpha: 0.25)),
                  ),
                // Today's idea pill.
                Positioned(
                  top: 16,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Opacity(
                      opacity: ideaIn,
                      child: Transform.translate(
                        offset: Offset(0, -20 * (1 - ideaIn)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.lightbulb, size: 16, color: p.warning),
                            const SizedBox(width: 6),
                            Text(tr("Today's idea"), style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 13)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
                // The poster building itself.
                Positioned(
                  top: 56,
                  left: 0,
                  right: 0,
                  child: Center(child: _poster(context, poster, badge, press)),
                ),
                // Finger moving to Post.
                if (finger > 0 && done == 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 200 - 60 * finger,
                    child: Center(
                      child: Transform.translate(
                        offset: Offset(90 - 60 * finger, 0),
                        child: Icon(Icons.touch_app, size: 34, color: Colors.white, shadows: const [Shadow(blurRadius: 6, color: Colors.black38)]),
                      ),
                    ),
                  ),
                // Posted!
                if (done > 0)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.35 * done.clamp(0.0, 1.0)),
                      child: Center(
                        child: Transform.scale(
                          scale: done,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.check_circle, color: p.success, size: 26),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(tr('Posted to Instagram & Facebook'), style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 14)),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _poster(BuildContext context, double t, double badge, double press) {
    final p = context.palette;
    final grow = Curves.easeOutCubic.transform(_seg(t, 0, 0.4));
    final title = _seg(t, 0.35, 0.7);
    final post = _seg(t, 0.75, 1);
    return Transform.scale(
      scale: 0.6 + 0.4 * grow,
      child: Opacity(
        opacity: grow,
        child: SizedBox(
          width: 230,
          height: 150,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF2B1B12),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [BoxShadow(blurRadius: 18, color: Colors.black26, offset: Offset(0, 6))],
                ),
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Container(
                    width: 74,
                    height: 74,
                    decoration: BoxDecoration(color: const Color(0xFFF4A340), borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.lunch_dining, size: 46, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Opacity(
                      opacity: title,
                      child: Transform.translate(
                        offset: Offset(16 * (1 - title), 0),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(tr('Weekend combo'), style: const TextStyle(color: Color(0xFFFFC15E), fontWeight: FontWeight.w800, fontSize: 12)),
                          const SizedBox(height: 2),
                          const Text('Burger + Shake', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15), maxLines: 2),
                        ]),
                      ),
                    ),
                  ),
                ]),
              ),
              // Price badge pops in.
              Positioned(
                right: -10,
                top: -12,
                child: Transform.scale(
                  scale: badge,
                  child: Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: Color(0xFFE53935), shape: BoxShape.circle),
                    child: const Text('₹229', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
                  ),
                ),
              ),
              // Post button.
              Positioned(
                left: 0,
                right: 0,
                bottom: -16,
                child: Center(
                  child: Opacity(
                    opacity: post,
                    child: Transform.scale(
                      scale: 1 - 0.12 * press,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                        decoration: BoxDecoration(color: p.success, borderRadius: BorderRadius.circular(99)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.send_rounded, size: 16, color: Colors.white),
                          const SizedBox(width: 6),
                          Text(tr('Post'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
