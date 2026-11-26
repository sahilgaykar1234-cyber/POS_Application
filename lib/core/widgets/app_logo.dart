import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../theme/tokens.dart';

enum AppLogoLayout {
  iconOnly,
  horizontal,
  stacked,
}

/// Proper POS terminal brand logo & combination lockup for Cafe POS.
///
/// [drawProgress] (0..1) is only used by the startup splash to "draw" the
/// glyph strokes in sequence. Everywhere else it defaults to 1.0, which
/// renders the complete, static logo exactly as before.
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 44,
    this.layout = AppLogoLayout.iconOnly,
    this.showTagline = false,
    this.palette,
    this.drawProgress = 1.0,
  });

  const AppLogo.icon({
    Key? key,
    double size = 44,
    Palette? palette,
    double drawProgress = 1.0,
  }) : this(
          key: key,
          size: size,
          layout: AppLogoLayout.iconOnly,
          showTagline: false,
          palette: palette,
          drawProgress: drawProgress,
        );

  const AppLogo.combination({
    Key? key,
    double size = 40,
    AppLogoLayout layout = AppLogoLayout.horizontal,
    bool showTagline = false,
    Palette? palette,
  }) : this(
          key: key,
          size: size,
          layout: layout,
          showTagline: showTagline,
          palette: palette,
        );

  final double size;
  final AppLogoLayout layout;
  final bool showTagline;
  final Palette? palette;
  final double drawProgress;

  Palette _resolvePalette(BuildContext context) {
    if (palette != null) return palette!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? Palette.dark : Palette.light;
  }

  @override
  Widget build(BuildContext context) {
    final p = _resolvePalette(context);
    final mark = _ProperPosMark(
      size: size,
      palette: p,
      drawProgress: drawProgress,
    );

    if (layout == AppLogoLayout.iconOnly) {
      return mark;
    }

    final titleStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: (size * 0.56).clamp(16.0, 32.0),
      fontWeight: FontWeight.w800,
      letterSpacing: -0.5,
      height: 1.08,
      color: p.ink,
    );

    final taglineStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: (size * 0.27).clamp(11.0, 13.5),
      fontWeight: FontWeight.w500,
      letterSpacing: 0.12,
      color: p.inkMuted,
    );

    final textGroup = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: layout == AppLogoLayout.stacked
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          AppConfig.appName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: titleStyle,
        ),
        if (showTagline) ...[
          const SizedBox(height: 3),
          Text(
            AppConfig.appTagline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: layout == AppLogoLayout.stacked
                ? TextAlign.center
                : TextAlign.start,
            style: taglineStyle,
          ),
        ],
      ],
    );

    if (layout == AppLogoLayout.stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          SizedBox(height: (size * 0.30).clamp(8.0, 16.0)),
          textGroup,
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        SizedBox(width: (size * 0.30).clamp(8.0, 14.0)),
        Flexible(child: textGroup),
      ],
    );
  }
}

class _ProperPosMark extends StatelessWidget {
  const _ProperPosMark({
    required this.size,
    required this.palette,
    required this.drawProgress,
  });

  final double size;
  final Palette palette;
  final double drawProgress;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.27;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: palette.primary,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: palette.primary.withValues(alpha: 0.22),
            blurRadius: size * 0.24,
            offset: Offset(0, size * 0.07),
          ),
        ],
      ),
      child: CustomPaint(
        size: Size.square(size),
        painter: _ProperPosPainter(
          fg: palette.onPrimary,
          bg: palette.primary,
          progress: drawProgress,
        ),
      ),
    );
  }
}

/// Proper POS terminal mark:
/// - Main POS terminal body with inner display screen
/// - Two crisp UI rows on screen + bottom counter stand / payment slot
///
/// With [progress] < 1 the five strokes are drawn in sequence
/// (frame → screen → total line → keypad slot → counter base).
class _ProperPosPainter extends CustomPainter {
  const _ProperPosPainter({
    required this.fg,
    required this.bg,
    this.progress = 1.0,
  });

  final Color fg;
  final Color bg;
  final double progress;

  /// Local 0..1 progress of one stroke within the overall [progress].
  double _seg(double start, double end) {
    if (progress >= 1.0) return 1.0;
    final t = ((progress - start) / (end - start)).clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(t);
  }

  void _stroke(Canvas canvas, Path path, Paint paint, double t) {
    if (t <= 0) return;
    if (t >= 1) {
      canvas.drawPath(path, paint);
      return;
    }
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * t), paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = (s * 0.068).clamp(1.8, 5.5);

    Paint paintFor(double width) => Paint()
      ..color = fg
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 1. POS terminal outer frame
    final terminalPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(s * 0.25, s * 0.17, s * 0.50, s * 0.54),
          Radius.circular(s * 0.09),
        ),
      );
    _stroke(canvas, terminalPath, paintFor(stroke), _seg(0.00, 0.50));

    // 2. Inner POS display window
    final screenPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(s * 0.32, s * 0.24, s * 0.36, s * 0.24),
          Radius.circular(s * 0.05),
        ),
      );
    _stroke(canvas, screenPath, paintFor(stroke * 0.8), _seg(0.25, 0.65));

    // 3. Screen total / line indicator inside display
    final totalPath = Path()
      ..moveTo(s * 0.38, s * 0.36)
      ..lineTo(s * 0.62, s * 0.36);
    _stroke(canvas, totalPath, paintFor(stroke * 0.85), _seg(0.50, 0.75));

    // 4. Keypad / card slot bar below screen
    final slotPath = Path()
      ..moveTo(s * 0.36, s * 0.59)
      ..lineTo(s * 0.64, s * 0.59);
    _stroke(canvas, slotPath, paintFor(stroke * 0.9), _seg(0.60, 0.85));

    // 5. Counter stand base at bottom
    final basePath = Path()
      ..moveTo(s * 0.30, s * 0.81)
      ..lineTo(s * 0.70, s * 0.81);
    _stroke(canvas, basePath, paintFor(stroke), _seg(0.75, 1.00));
  }

  @override
  bool shouldRepaint(covariant _ProperPosPainter oldDelegate) =>
      oldDelegate.fg != fg ||
      oldDelegate.bg != bg ||
      oldDelegate.progress != progress;
}