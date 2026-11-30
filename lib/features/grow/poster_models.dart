import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../menu/menu_models.dart';

/// Grow › Poster maker. A poster is never stored as an image: it is a small
/// "recipe" (template + texts + chosen menu items + colours) that is drawn
/// again whenever it is opened. Recipes are kept only on this device.
/// Pure (unit-tested).

/// Language the POSTER is written in (the customer's language), independent
/// of the language the POS screens are shown in.
enum PosterLang {
  en('English'),
  hi('हिन्दी'),
  gu('ગુજરાતી'),
  mr('मराठी');

  const PosterLang(this.label);
  final String label;

  static PosterLang from(Object? v) => values.firstWhere((l) => l.name == v, orElse: () => en);
}

enum PosterSize {
  /// Instagram / Facebook post.
  square(1080, 1080),

  /// WhatsApp Status, Instagram / Facebook Story.
  story(1080, 1920);

  const PosterSize(this.width, this.height);
  final double width;
  final double height;

  static PosterSize from(Object? v) => values.firstWhere((s) => s.name == v, orElse: () => square);
}

enum PosterQr {
  none,

  /// The cafe's Google review link (Grow › Bill promotions).
  review,

  /// Any other web link (Instagram page, online menu, Zomato…).
  link;

  static PosterQr from(Object? v) => values.firstWhere((q) => q.name == v, orElse: () => none);
}

enum PosterTemplate {
  special,
  combo,
  happyHour,
  newItem,
  festival,
  reviewUs,
  announcement,

  /// Counter / table flyer listing up to 4 dishes with prices.
  dailyFlyer;

  static PosterTemplate from(Object? v) => values.firstWhere((t) => t.name == v, orElse: () => special);

  /// Templates that are about menu items (a photo and price are filled in).
  bool get usesItems => this == special || this == combo || this == newItem || this == dailyFlyer;

  /// How many menu items can be picked.
  int get maxItems => switch (this) { combo => 2, dailyFlyer => 4, _ => usesItems ? 1 : 0 };

  IconData get icon => switch (this) {
        special => Icons.star_rounded,
        combo => Icons.fastfood_rounded,
        happyHour => Icons.schedule_rounded,
        newItem => Icons.fiber_new_rounded,
        festival => Icons.celebration_rounded,
        reviewUs => Icons.reviews_rounded,
        announcement => Icons.campaign_rounded,
        dailyFlyer => Icons.menu_book_rounded,
      };

  /// English name (shown through tr() in the POS screens).
  String get englishName => switch (this) {
        special => "Today's special",
        combo => 'Combo offer',
        happyHour => 'Happy hour',
        newItem => 'New on the menu',
        festival => 'Festival greeting',
        reviewUs => 'Ask for Google reviews',
        announcement => 'Announcement',
        dailyFlyer => 'Counter flyer',
      };
}

/// Colours of a poster.
class PosterTheme {
  const PosterTheme(this.name, this.top, this.bottom, this.accent, this.onAccent, this.ink);
  final String name;
  final Color top;
  final Color bottom;
  final Color accent;
  final Color onAccent;

  /// Text on the background.
  final Color ink;

  static const all = [
    PosterTheme('Spice', Color(0xFFC2410C), Color(0xFF7C2D12), Color(0xFFFDE047), Color(0xFF431407), Colors.white),
    PosterTheme('Coffee', Color(0xFF5B3A29), Color(0xFF2B1B12), Color(0xFFF5DEB3), Color(0xFF2B1B12), Color(0xFFFFF8EE)),
    PosterTheme('Fresh', Color(0xFF15803D), Color(0xFF14532D), Color(0xFFFFFFFF), Color(0xFF14532D), Colors.white),
    PosterTheme('Night', Color(0xFF1E293B), Color(0xFF020617), Color(0xFFFBBF24), Color(0xFF1E1B0B), Colors.white),
    PosterTheme('Festive', Color(0xFF9F1239), Color(0xFF4C0519), Color(0xFFFCD34D), Color(0xFF4C0519), Colors.white),
    PosterTheme('Cream', Color(0xFFFFF7ED), Color(0xFFFED7AA), Color(0xFFC2410C), Colors.white, Color(0xFF431407)),
  ];

  static PosterTheme at(int i) => all[i.clamp(0, all.length - 1)];
}

/// Festivals for the festival template, with the greeting in each language.
class Festival {
  const Festival(this.en, this.hi, this.gu, this.mr);
  final String en;
  final String hi;
  final String gu;
  final String mr;

  String greeting(PosterLang l) => switch (l) { PosterLang.en => en, PosterLang.hi => hi, PosterLang.gu => gu, PosterLang.mr => mr };

  static const all = [
    Festival('Happy Diwali', 'दीपावली की शुभकामनाएँ', 'દિવાળીની શુભેચ્છાઓ', 'दिवाळीच्या शुभेच्छा'),
    Festival('Happy New Year', 'नववर्ष की शुभकामनाएँ', 'નવા વર્ષની શુભેચ્છાઓ', 'नववर्षाच्या शुभेच्छा'),
    Festival('Happy Uttarayan', 'उत्तरायण की शुभकामनाएँ', 'ઉત્તરાયણની શુભેચ્છાઓ', 'मकर संक्रांतीच्या शुभेच्छा'),
    Festival('Happy Republic Day', 'गणतंत्र दिवस की शुभकामनाएँ', 'પ્રજાસત્તાક દિનની શુભેચ્છાઓ', 'प्रजासत्ताक दिनाच्या शुभेच्छा'),
    Festival('Happy Holi', 'होली की शुभकामनाएँ', 'હોળીની શુભેચ્છાઓ', 'होळीच्या शुभेच्छा'),
    Festival('Eid Mubarak', 'ईद मुबारक', 'ઈદ મુબારક', 'ईद मुबारक'),
    Festival('Happy Independence Day', 'स्वतंत्रता दिवस की शुभकामनाएँ', 'સ્વતંત્રતા દિવસની શુભેચ્છાઓ', 'स्वातंत्र्य दिनाच्या शुभेच्छा'),
    Festival('Happy Raksha Bandhan', 'रक्षाबंधन की शुभकामनाएँ', 'રક્ષાબંધનની શુભેચ્છાઓ', 'रक्षाबंधनाच्या शुभेच्छा'),
    Festival('Happy Janmashtami', 'जन्माष्टमी की शुभकामनाएँ', 'જન્માષ્ટમીની શુભેચ્છાઓ', 'जन्माष्टमीच्या शुभेच्छा'),
    Festival('Happy Ganesh Chaturthi', 'गणेश चतुर्थी की शुभकामनाएँ', 'ગણેશ ચતુર્થીની શુભેચ્છાઓ', 'गणेश चतुर्थीच्या शुभेच्छा'),
    Festival('Happy Navratri', 'नवरात्रि की शुभकामनाएँ', 'નવરાત્રીની શુભેચ્છાઓ', 'नवरात्रीच्या शुभेच्छा'),
    Festival('Happy Dussehra', 'दशहरे की शुभकामनाएँ', 'દશેરાની શુભેચ્છાઓ', 'दसऱ्याच्या शुभेच्छा'),
    Festival('Merry Christmas', 'क्रिसमस की शुभकामनाएँ', 'નાતાલની શુભેચ્છાઓ', 'नाताळच्या शुभेच्छा'),
  ];
}

/// Default poster texts per template and language.
class PosterTexts {
  const PosterTexts({required this.headline, this.title = '', this.offer = '', this.detail = ''});
  final String headline;
  final String title;
  final String offer;
  final String detail;

  /// "Only {0}" for the combo price.
  static String only(PosterLang l, String price) =>
      switch (l) { PosterLang.en => 'Only $price', PosterLang.hi => 'सिर्फ़ $price', PosterLang.gu => 'ફક્ત $price', PosterLang.mr => 'फक्त $price' };

  static String qrCaption(PosterQr q, PosterLang l) => q == PosterQr.review
      ? switch (l) { PosterLang.en => 'Scan to review us', PosterLang.hi => 'रिव्यू के लिए स्कैन करें', PosterLang.gu => 'રિવ્યૂ માટે સ્કેન કરો', PosterLang.mr => 'रिव्ह्यूसाठी स्कॅन करा' }
      : switch (l) { PosterLang.en => 'Scan me', PosterLang.hi => 'स्कैन करें', PosterLang.gu => 'સ્કેન કરો', PosterLang.mr => 'स्कॅन करा' };

  static PosterTexts of(PosterTemplate t, PosterLang l, {Festival? festival, String shopName = ''}) {
    String pick(String en, String hi, String gu, String mr) => switch (l) { PosterLang.en => en, PosterLang.hi => hi, PosterLang.gu => gu, PosterLang.mr => mr };
    return switch (t) {
      PosterTemplate.special => PosterTexts(
          headline: pick("Today's Special", 'आज का स्पेशल', 'આજનું સ્પેશિયલ', 'आजचा स्पेशल'),
          detail: pick('Fresh & made to order', 'ताज़ा और ऑर्डर पर बना', 'તાજું અને ઓર્ડર પર બનાવેલું', 'ताजे आणि ऑर्डरनुसार बनवलेले'),
        ),
      PosterTemplate.combo => PosterTexts(
          headline: pick('Combo Offer', 'कॉम्बो ऑफ़र', 'કોમ્બો ઓફર', 'कॉम्बो ऑफर'),
          detail: pick('Better together, better value', 'साथ में ज़्यादा मज़ा, ज़्यादा बचत', 'સાથે વધુ મજા, વધુ બચત', 'एकत्र जास्त मजा, जास्त बचत'),
        ),
      PosterTemplate.happyHour => PosterTexts(
          headline: pick('Happy Hour', 'हैप्पी आवर', 'હેપ્પી અવર', 'हॅपी अवर'),
          title: pick('On the whole menu', 'पूरे मेन्यू पर', 'આખા મેનુ પર', 'संपूर्ण मेन्यूवर'),
          offer: pick('20% OFF', '20% छूट', '20% છૂટ', '20% सूट'),
          detail: pick('Every day, 3 PM – 5 PM', 'रोज़ दोपहर 3 – 5 बजे', 'દરરોજ બપોરે 3 – 5', 'दररोज दुपारी 3 – 5'),
        ),
      PosterTemplate.newItem => PosterTexts(
          headline: pick('New on the Menu', 'मेन्यू में नया', 'મેનુમાં નવું', 'मेन्यूमध्ये नवीन'),
          detail: pick('Come taste it first!', 'सबसे पहले चखने आइए!', 'સૌથી પહેલાં ચાખવા આવો!', 'सर्वात आधी चव घ्यायला या!'),
        ),
      PosterTemplate.festival => PosterTexts(
          headline: pick('Warm wishes', 'हार्दिक शुभकामनाएँ', 'હાર્દિક શુભેચ્છાઓ', 'हार्दिक शुभेच्छा'),
          title: (festival ?? Festival.all.first).greeting(l),
          detail: pick('Celebrate with us', 'हमारे साथ त्योहार मनाइए', 'અમારી સાથે તહેવાર ઉજવો', 'आमच्यासोबत सण साजरा करा'),
        ),
      PosterTemplate.reviewUs => PosterTexts(
          headline: pick('Loved your visit?', 'हमारा खाना पसंद आया?', 'અમારું જમવાનું ગમ્યું?', 'आमचे जेवण आवडले?'),
          title: pick('Review us on Google', 'Google पर रिव्यू दें', 'Google પર રિવ્યૂ આપો', 'Google वर रिव्ह्यू द्या'),
          detail: pick('Scan the QR code – it takes 30 seconds', 'QR कोड स्कैन करें – सिर्फ़ 30 सेकंड', 'QR કોડ સ્કેન કરો – ફક્ત 30 સેકન્ડ', 'QR कोड स्कॅन करा – फक्त 30 सेकंद'),
        ),
      PosterTemplate.announcement => PosterTexts(
          headline: pick('Now Open', 'अब खुला है', 'હવે ખુલ્લું છે', 'आता सुरू'),
          title: shopName,
          detail: pick('Visit us today', 'आज ही आइए', 'આજે જ પધારો', 'आजच भेट द्या'),
        ),
      PosterTemplate.dailyFlyer => PosterTexts(
          headline: pick("This Week's Specials", 'इस हफ़्ते के स्पेशल', 'આ અઠવાડિયાના સ્પેશિયલ', 'या आठवड्याचे स्पेशल'),
          detail: pick('Ask us – made fresh for you', 'पूछिए – आपके लिए ताज़ा बनाया', 'પૂછો – તમારા માટે તાજું બનાવેલું', 'विचारा – तुमच्यासाठी ताजे बनवलेले'),
        ),
    };
  }

  /// Extra headlines the daily planner uses.
  static String line(String key, PosterLang l) {
    const m = {
      'todayOnly': ['Today Only', 'सिर्फ़ आज', 'ફક્ત આજે', 'फक्त आज'],
      'trending': ['Trending Now', 'अभी ट्रेंडिंग', 'હમણાં ટ્રેન્ડિંગ', 'सध्या ट्रेंडिंग'],
      'chefsPick': ["Chef's Pick", 'शेफ़ की पसंद', 'શેફની પસંદ', 'शेफची निवड'],
      'dishOfDay': ['Dish of the Day', 'आज की डिश', 'આજની ડિશ', 'आजची डिश'],
      'weekendCombo': ['Weekend Combo', 'वीकेंड कॉम्बो', 'વીકેન્ડ કોમ્બો', 'वीकेंड कॉम्बो'],
      'thankYou': ['Thank You!', 'धन्यवाद!', 'આભાર!', 'धन्यवाद!'],
      'off15': ['15% OFF', '15% छूट', '15% છૂટ', '15% सूट'],
      'mustTry': ['A must-try – loved by our regulars', 'ज़रूर चखें – हमारे नियमित ग्राहकों की पसंद', 'જરૂર ચાખો – અમારા નિયમિત ગ્રાહકોની પસંદ', 'नक्की चाखा – आमच्या नियमित ग्राहकांची आवड'],
      'everyoneOrdering': ['Everyone is ordering it this week!', 'इस हफ़्ते सब यही ऑर्डर कर रहे हैं!', 'આ અઠવાડિયે બધા આ જ ઓર્ડર કરે છે!', 'या आठवड्यात सगळे हेच मागवत आहेत!'],
      'orderNow': ['Order now', 'अभी ऑर्डर करें', 'હમણાં ઓર્ડર કરો', 'आत्ताच ऑर्डर करा'],
      'visitToday': ['Visit us today', 'आज ही आइए', 'આજે જ પધારો', 'आजच भेट द्या'],
      'reviewCta': ['Review us on Google', 'Google पर रिव्यू दें', 'Google પર રિવ્યૂ આપો', 'Google वर रिव्ह्यू द्या'],
      'thankReview': ['Thank you for your love this week. Tell us how we did!', 'इस हफ़्ते आपके प्यार के लिए धन्यवाद। बताइए हम कैसे रहे!', 'આ અઠવાડિયે તમારા પ્રેમ બદલ આભાર. કહો અમે કેવા રહ્યા!', 'या आठवड्यातील प्रेमाबद्दल धन्यवाद. सांगा आम्ही कसे होतो!'],
    };
    final v = m[key];
    return v == null ? key : v[l.index];
  }
}

/// Everything needed to draw a poster again. Kept small on purpose (no
/// images: a menu photo is referenced by the menu item's id).
class PosterRecipe {
  const PosterRecipe({
    required this.id,
    required this.template,
    this.size = PosterSize.square,
    this.lang = PosterLang.en,
    this.theme = 0,
    this.headline = '',
    this.title = '',
    this.offer = '',
    this.detail = '',
    this.itemIds = const [],
    this.usePhoto = true,
    this.qr = PosterQr.none,
    this.link = '',
    this.showContact = true,
    this.savedAt,
  });

  final String id;
  final PosterTemplate template;
  final PosterSize size;
  final PosterLang lang;
  final int theme;
  final String headline;
  final String title;
  final String offer;
  final String detail;
  final List<String> itemIds;
  final bool usePhoto;
  final PosterQr qr;
  final String link;
  final bool showContact;
  final DateTime? savedAt;

  static String newId() {
    final r = Random();
    return '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${r.nextInt(1 << 20).toRadixString(36)}';
  }

  /// A fresh poster for [template] with the default texts.
  factory PosterRecipe.start(PosterTemplate template, {PosterLang lang = PosterLang.en, String shopName = '', bool hasReviewLink = false}) {
    final t = PosterTexts.of(template, lang, shopName: shopName);
    return PosterRecipe(
      id: newId(),
      template: template,
      lang: lang,
      theme: template == PosterTemplate.festival ? 4 : (template == PosterTemplate.reviewUs ? 5 : 0),
      headline: t.headline,
      title: t.title,
      offer: t.offer,
      detail: t.detail,
      qr: template == PosterTemplate.reviewUs && hasReviewLink ? PosterQr.review : PosterQr.none,
    );
  }

  PosterRecipe copyWith({
    PosterTemplate? template,
    PosterSize? size,
    PosterLang? lang,
    int? theme,
    String? headline,
    String? title,
    String? offer,
    String? detail,
    List<String>? itemIds,
    bool? usePhoto,
    PosterQr? qr,
    String? link,
    bool? showContact,
    DateTime? savedAt,
    String? id,
  }) =>
      PosterRecipe(
        id: id ?? this.id,
        template: template ?? this.template,
        size: size ?? this.size,
        lang: lang ?? this.lang,
        theme: theme ?? this.theme,
        headline: headline ?? this.headline,
        title: title ?? this.title,
        offer: offer ?? this.offer,
        detail: detail ?? this.detail,
        itemIds: itemIds ?? this.itemIds,
        usePhoto: usePhoto ?? this.usePhoto,
        qr: qr ?? this.qr,
        link: link ?? this.link,
        showContact: showContact ?? this.showContact,
        savedAt: savedAt ?? this.savedAt,
      );

  /// Same template, texts replaced by the defaults of [lang] (items, colours,
  /// QR and size are kept).
  PosterRecipe withDefaultTexts(PosterLang lang, {String shopName = ''}) {
    final t = PosterTexts.of(template, lang, shopName: shopName);
    return copyWith(lang: lang, headline: t.headline, title: t.title, offer: t.offer, detail: t.detail);
  }

  /// [items] chosen: their ids, names as the main text and the price as
  /// the badge (lowest size; a combo shows "Only ₹…", [price] overrides).
  PosterRecipe withItems(List<MenuItem> items, {double? price}) {
    if (!template.usesItems || items.isEmpty) return copyWith(itemIds: const []);
    final use = items.take(template.maxItems).toList();
    double low(MenuItem i) => i.variants.isEmpty ? 0 : i.variants.map((v) => v.price).reduce((a, b) => a < b ? a : b);
    if (template == PosterTemplate.dailyFlyer) {
      // One dish per line: "Name — ₹price" (drawn as a menu board).
      return copyWith(
        itemIds: [for (final i in use) i.id],
        title: [for (final i in use) low(i) > 0 ? '${i.name} — ₹${formatPrice(low(i))}' : i.name].join('\n'),
        offer: '',
      );
    }
    final total = price ?? use.fold<double>(0, (s, i) => s + low(i));
    final text = '₹${formatPrice(total)}';
    return copyWith(
      itemIds: [for (final i in use) i.id],
      title: use.map((i) => i.name).join(' + '),
      offer: total <= 0 ? '' : (template == PosterTemplate.combo ? PosterTexts.only(lang, text) : text),
    );
  }

  static String _str(Object? v, [int max = 200]) {
    final s = (v ?? '').toString();
    return s.length <= max ? s : s.substring(0, max);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'template': template.name,
        'size': size.name,
        'lang': lang.name,
        'theme': theme,
        'headline': headline,
        'title': title,
        'offer': offer,
        'detail': detail,
        'itemIds': itemIds,
        'usePhoto': usePhoto,
        'qr': qr.name,
        'link': link,
        'showContact': showContact,
        if (savedAt != null) 'savedAt': savedAt!.millisecondsSinceEpoch,
      };

  /// Tolerant: a damaged entry gives a usable poster, never an exception.
  factory PosterRecipe.fromJson(Map<String, dynamic> m) => PosterRecipe(
        id: _str(m['id'], 40).isEmpty ? newId() : _str(m['id'], 40),
        template: PosterTemplate.from(m['template']),
        size: PosterSize.from(m['size']),
        lang: PosterLang.from(m['lang']),
        theme: m['theme'] is num ? (m['theme'] as num).toInt().clamp(0, PosterTheme.all.length - 1) : 0,
        headline: _str(m['headline']),
        title: _str(m['title']),
        offer: _str(m['offer']),
        detail: _str(m['detail']),
        itemIds: (m['itemIds'] is List) ? (m['itemIds'] as List).map((e) => _str(e, 100)).where((e) => e.isNotEmpty).take(4).toList() : const [],
        usePhoto: m['usePhoto'] != false,
        qr: PosterQr.from(m['qr']),
        link: _str(m['link'], 500),
        showContact: m['showContact'] != false,
        savedAt: m['savedAt'] is num ? DateTime.fromMillisecondsSinceEpoch((m['savedAt'] as num).toInt()) : null,
      );

  static List<PosterRecipe> listFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final v = jsonDecode(raw);
      if (v is! List) return [];
      return v.whereType<Map>().map((e) => PosterRecipe.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static String listToJson(List<PosterRecipe> list) => jsonEncode([for (final r in list) r.toJson()]);
}

/// Text to paste with the poster on Instagram / Facebook / WhatsApp.
const _cities = ['Surat', 'Ahmedabad', 'Vadodara', 'Rajkot', 'Gandhinagar', 'Bhavnagar', 'Navsari', 'Valsad', 'Vapi', 'Bharuch', 'Anand', 'Mumbai', 'Pune', 'Nashik', 'Nagpur', 'Thane', 'Delhi', 'Bengaluru', 'Bangalore', 'Hyderabad', 'Chennai', 'Kolkata', 'Jaipur', 'Indore', 'Udaipur'];

/// City named in the cafe's address (for a local hashtag), or null.
String? cityOf(String address) {
  final a = address.toLowerCase();
  for (final c in _cities) {
    if (RegExp('\\b${c.toLowerCase()}\\b').hasMatch(a)) return c;
  }
  return null;
}

String posterCaption(PosterRecipe r, {required String shopName, String phone = '', String address = ''}) {
  final lines = <String>[
    [r.headline, r.title].where((s) => s.trim().isNotEmpty).join(' – '),
    if (r.offer.trim().isNotEmpty) r.offer.trim(),
    if (r.detail.trim().isNotEmpty) r.detail.trim(),
    '',
    if (shopName.trim().isNotEmpty) '📍 ${shopName.trim()}',
    if (phone.trim().isNotEmpty) '📞 ${phone.trim()}',
  ];
  final tag = shopName.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  final city = cityOf(address);
  final tags = [
    if (tag.isNotEmpty) '#$tag',
    if (city != null) '#${city}Food',
    if (city != null) '#${city}Cafe',
    '#cafe',
    '#foodie',
    if (r.template == PosterTemplate.festival) '#festival',
    if (r.template == PosterTemplate.combo) '#combo',
    if (r.template == PosterTemplate.happyHour) '#happyhour',
    if (r.template == PosterTemplate.newItem) '#newonthemenu',
  ];
  return [...lines, '', tags.join(' ')].join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
