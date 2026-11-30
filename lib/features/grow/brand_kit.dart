import '../settings/business_settings.dart';
import 'bill_promo.dart';
import 'poster_models.dart';

/// Set once, used for every automatic post: the language customers read,
/// the brand colours and the Instagram link. Kept in the existing business
/// settings document so every device of the cafe posts the same way.
class BrandKit {
  const BrandKit({required this.lang, required this.theme, this.instagramUrl, this.isSet = false});
  final PosterLang lang;
  final int theme;
  final String? instagramUrl;

  /// False until the manager saved it once (then defaults are used).
  final bool isSet;

  static BrandKit of(BusinessSettings s, {PosterLang fallbackLang = PosterLang.en}) {
    final d = s.data;
    final hasLang = d['brandLang'] is String;
    return BrandKit(
      lang: hasLang ? PosterLang.from(d['brandLang']) : fallbackLang,
      theme: d['brandTheme'] is num ? (d['brandTheme'] as num).toInt().clamp(0, PosterTheme.all.length - 1) : 0,
      instagramUrl: reviewLinkOrNull(d['instagramUrl']),
      isSet: hasLang,
    );
  }

  Map<String, dynamic> toFields() => {'brandLang': lang.name, 'brandTheme': theme, 'instagramUrl': instagramUrl ?? ''};
}
