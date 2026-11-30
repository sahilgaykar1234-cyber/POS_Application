import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../theme/tokens.dart';

enum AppLogoLayout {
  iconOnly,
  horizontal,
  stacked,
}

/// BrandLift POS brand logo & combination lockup.
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 44,
    this.layout = AppLogoLayout.iconOnly,
    this.showTagline = false,
    this.palette,
  });

  const AppLogo.icon({
    Key? key,
    double size = 44,
    Palette? palette,
  }) : this(
          key: key,
          size: size,
          layout: AppLogoLayout.iconOnly,
          showTagline: false,
          palette: palette,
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

  Palette _resolvePalette(BuildContext context) {
    if (palette != null) return palette!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? Palette.dark : Palette.light;
  }

  @override
  Widget build(BuildContext context) {
    final p = _resolvePalette(context);
    final mark = BrandMark(size: size);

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

/// The BrandLift "B + arrow" mark on an ember tile, shared by the splash,
/// login and settings screens so the brand looks identical everywhere.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size});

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
        // Never show a broken-image box if the asset can't be loaded
        // (e.g. a stale web cache right after a deploy): fall back to a "B".
        errorBuilder: (_, _, _) => FittedBox(
          child: Text(
            'B',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.5),
          ),
        ),
      ),
    );
  }
}