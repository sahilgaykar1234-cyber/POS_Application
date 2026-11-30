import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/data/firestore_paths.dart';
import '../../core/theme/tokens.dart';
import '../../core/web/browser_io.dart';
import '../../core/widgets/ui.dart';
import '../menu/menu_models.dart';
import '../menu/menu_repository.dart';
import '../orders/order_model.dart';
import '../orders/order_service.dart';
import '../settings/business_settings.dart';
import 'bill_promo.dart';
import 'brand_kit.dart';
import 'daily_planner.dart';
import 'grow_insights.dart';
import 'grow_offers.dart';
import 'idea_history.dart';
import 'poster_canvas.dart';
import 'poster_editor_screen.dart';
import 'poster_models.dart';
import 'reel/reel_engine.dart';
import 'reel/reel_script.dart';
import '../../core/web/html_video.dart';
import 'social_service.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Grow › Today: today's ready-made marketing, one idea at a time. The
/// merchant checks it and taps Post (or Skip). Everything is made on this
/// device; with Facebook/Instagram connected, Post publishes there in one
/// tap, otherwise it opens the phone's share sheet.
class TodayMarketingCard extends StatefulWidget {
  const TodayMarketingCard({
    super.key,
    this.cafeId,
    this.settingsStream,
    this.menuStream,
    this.ordersStream,
    this.saveSettings,
    this.now,
    this.data,
  });

  /// Data the parent screen already has (Grow): no listeners of its own.
  final ({BusinessSettings settings, MenuData menu, List<PosOrder> orders})? data;

  /// Test hooks (default: the signed-in cafe, live Firestore).
  final String? cafeId;
  final Stream<BusinessSettings>? settingsStream;
  final Stream<MenuData>? menuStream;
  final Stream<List<PosOrder>>? ordersStream;
  final Future<void> Function(Map<String, dynamic> fields)? saveSettings;
  final DateTime? now;

  @override
  State<TodayMarketingCard> createState() => _TodayMarketingCardState();
}

class _TodayMarketingCardState extends State<TodayMarketingCard> {
  late final String _cafeId = widget.cafeId ?? FirestorePaths.activeCafeId;
  late final _settings = widget.settingsStream ?? BusinessSettingsRepository.instance.watch();
  late final _menu = widget.menuStream ?? MenuRepository(_cafeId).watchMenu();
  late final _orders = widget.ordersStream ?? OrderService.instance.watchLive();
  final _posterKey = GlobalKey();

  PlannerHistory? _history;
  bool _seeded = false;
  int _shift = 0; // "next idea" browsing
  String? _busy; // what is running, shown on the button
  final Map<String, Uint8List?> _photos = {};

  /// Reels already made today (idea id → video), so Post after Preview
  /// doesn't record again.
  final Map<String, RecordedVideo> _reels = {};

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    IdeaHistoryStore.instance.addListener(_loadHistory);
    SocialService.instance.addListener(_onSocial);
    _loadHistory();
    unawaited(SocialService.instance.refresh());
  }

  @override
  void dispose() {
    IdeaHistoryStore.instance.removeListener(_loadHistory);
    SocialService.instance.removeListener(_onSocial);
    super.dispose();
  }

  void _onSocial() {
    if (mounted) setState(() {});
  }

  Future<void> _loadHistory() async {
    final h = await IdeaHistoryStore.instance.load(_cafeId);
    if (mounted) setState(() => _history = h);
  }

  Future<void> _seed(MenuData m) async {
    if (_seeded || m.items.isEmpty) return;
    _seeded = true;
    await IdeaHistoryStore.instance.seedKnownItems(_cafeId, m.items.map((i) => i.id));
  }

  void _loadPhotos(MarketingIdea idea, MenuData menu) {
    if (!idea.recipe.usePhoto || idea.recipe.template == PosterTemplate.dailyFlyer) return;
    for (final id in idea.recipe.itemIds) {
      final url = menu.items.where((i) => i.id == id).firstOrNull?.imageUrl;
      if (url == null || _photos.containsKey(url)) continue;
      _photos[url] = null;
      PosterPhotos.of(url).then((b) async {
        if (b == null || !mounted) return;
        await precacheImage(MemoryImage(b), context).catchError((_) {});
        if (mounted) setState(() => _photos[url] = b);
      });
    }
  }

  List<Uint8List> _photosFor(MarketingIdea idea, MenuData menu) => [
        for (final id in idea.recipe.itemIds)
          if (_photos[menu.items.where((i) => i.id == id).firstOrNull?.imageUrl] case final Uint8List b) b,
      ];

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    if (d != null) {
      if (_history == null) return const SizedBox.shrink();
      unawaited(_seed(d.menu));
      return _card(context, d.settings, d.menu, d.orders);
    }
    return StreamBuilder<BusinessSettings>(
      stream: _settings,
      builder: (context, s) => StreamBuilder<MenuData>(
        stream: _menu,
        builder: (context, m) => StreamBuilder<List<PosOrder>>(
          stream: _orders,
          builder: (context, o) {
            if (!s.hasData || !m.hasData || !o.hasData || _history == null) return const SizedBox.shrink();
            unawaited(_seed(m.data!));
            return _card(context, s.data!, m.data!, o.data!);
          },
        ),
      ),
    );
  }

  Widget _card(BuildContext context, BusinessSettings settings, MenuData menu, List<PosOrder> orders) {
    final p = context.palette;
    final brand = BrandKit.of(settings, fallbackLang: PosterLang.from(LanguageController.instance.value.name));
    final review = reviewLinkOrNull(settings.googleReviewUrl);
    final ideas = DailyPlanner.plan(
      today: _now,
      insights: SalesInsights.compute(orders, menu, now: _now),
      menu: menu,
      brand: brand,
      shopName: settings.shopName,
      reviewUrl: review,
      history: _history!,
    );
    final social = SocialService.instance.status;

    Widget frame(Widget child) => SectionCard(
          title: tr("Today's marketing"),
          subtitle: tr('Made for you from your sales. Check it and post – that is all.'),
          icon: Icons.auto_awesome_rounded,
          trailing: ideas.length > 1 ? Text(tr('{0} ideas', [ideas.length]), style: TextStyle(color: p.inkSubtle, fontSize: 12)) : null,
          child: child,
        );

    if (menu.items.isEmpty) {
      return frame(Text(tr('Add your menu first – daily posts are made from your dishes.'), style: TextStyle(color: p.inkMuted)));
    }
    if (ideas.isEmpty) {
      return frame(Row(
        children: [
          Icon(Icons.check_circle_rounded, color: p.success),
          const SizedBox(width: Space.md),
          Expanded(child: Text(tr('All done for today. New ideas tomorrow morning.'), style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ));
    }

    final idea = ideas[_shift % ideas.length];
    _loadPhotos(idea, menu);
    final inputs = PosterInputs(
      shopName: settings.shopName.isEmpty ? tr('My Cafe') : settings.shopName,
      phone: settings.mobileNumber,
      address: settings.address,
      logoBase64: settings.logoBase64,
      reviewUrl: review,
      photos: _photosFor(idea, menu),
    );
    final story = idea.recipe.size == PosterSize.story;
    final wide = MediaQuery.sizeOf(context).width >= 760;

    final preview = SizedBox(
      height: story ? 340 : 260,
      child: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: Material(
            elevation: 4,
            shadowColor: Colors.black26,
            child: RepaintBoundary(key: _posterKey, child: PosterCanvas(recipe: idea.recipe, inputs: inputs)),
          ),
        ),
      ),
    );
    final thumb = idea.format != IdeaFormat.reel
        ? preview
        : Stack(alignment: Alignment.center, children: [
            preview,
            Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                key: const Key('today-preview-reel'),
                iconSize: 44,
                color: Colors.white,
                tooltip: tr('Preview reel'),
                onPressed: _busy != null ? null : () => _previewReel(idea, settings, social, inputs),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            ),
          ]);

    final (formatIcon, formatLabel) = switch (idea.format) {
      IdeaFormat.post => (Icons.image_outlined, tr('Post')),
      IdeaFormat.reel => (Icons.movie_outlined, tr('Animated reel (10 sec)')),
      IdeaFormat.flyer => (Icons.print_outlined, tr('Counter flyer (print)')),
    };
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: Space.sm, runSpacing: Space.xs, children: [
          Chip(avatar: Icon(formatIcon, size: 16), label: Text(formatLabel), visualDensity: VisualDensity.compact),
          if (ideas.length > 1) Chip(label: Text('${(_shift % ideas.length) + 1} / ${ideas.length}'), visualDensity: VisualDensity.compact),
        ]),
        const SizedBox(height: Space.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lightbulb_outline_rounded, size: 18, color: p.warning),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(tr(idea.reasonKey, [for (final a in idea.reasonArgs) a is String ? tr(a) : a]), key: const Key('today-reason'), style: TextStyle(color: p.inkMuted, height: 1.35)),
            ),
          ],
        ),
        if (idea.offerName != null) ...[
          const SizedBox(height: Space.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.local_offer_outlined, size: 18, color: p.success),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(tr('Posting adds the offer "{0}" to billing, so you see how many bills it brings.', [idea.offerName!]),
                    style: TextStyle(color: p.inkMuted, fontSize: 13, height: 1.35)),
              ),
            ],
          ),
        ],
        if (idea.format != IdeaFormat.flyer && !social.connected && social.available) ...[
          const SizedBox(height: Space.sm),
          Text(tr('Tip: connect Facebook & Instagram in Grow to post with one tap.'), style: TextStyle(color: p.inkSubtle, fontSize: 12)),
        ],
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            TextButton(key: const Key('today-skip'), onPressed: _busy != null ? null : () => _decide(idea, 'skipped'), child: Text(tr('Skip'))),
            OutlinedButton.icon(
              key: const Key('today-change'),
              onPressed: _busy != null ? null : () => _change(idea, menu, settings),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(tr('Change')),
            ),
            if (ideas.length > 1)
              IconButton(
                tooltip: tr('Next idea'),
                onPressed: _busy != null ? null : () => setState(() => _shift++),
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            FilledButton.icon(
              key: const Key('today-post'),
              onPressed: _busy != null ? null : () => _act(idea, settings, social, inputs),
              icon: _busy != null
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(idea.format == IdeaFormat.flyer ? Icons.print_rounded : Icons.send_rounded, size: 18),
              label: Text(_busy ?? _actionLabel(idea, social)),
            ),
          ],
        ),
      ],
    );

    return frame(wide
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: story ? 200 : 270, child: thumb),
            const SizedBox(width: Space.xl),
            Expanded(child: details),
          ])
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [thumb, const SizedBox(height: Space.md), details]));
  }

  String _actionLabel(MarketingIdea idea, SocialStatus social) {
    if (idea.format == IdeaFormat.flyer) return tr('Print flyer');
    if (!social.connected) return tr('Post');
    return social.instagram.isNotEmpty ? tr('Post to Facebook & Instagram') : tr('Post to Facebook');
  }

  // ------------------------------------------------------------- actions ---

  Future<void> _decide(MarketingIdea idea, String status) async {
    await IdeaHistoryStore.instance.record(_cafeId, idea, status, now: _now);
    if (mounted) setState(() => _shift = 0);
  }

  Future<void> _change(MarketingIdea idea, MenuData menu, BusinessSettings settings) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PosterEditorScreen(cafeId: _cafeId, recipe: idea.recipe, menu: menu, settings: settings)),
    );
  }

  Future<Uint8List?> _png() async {
    await WidgetsBinding.instance.endOfFrame;
    try {
      final boundary = _posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final img = await boundary.toImage(pixelRatio: 1);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      return data?.buffer.asUint8List();
    } catch (e) {
      debugPrint('Today poster not rendered: $e');
      return null;
    }
  }

  String _fileName(MarketingIdea idea, String ext) => 'post-${ymd(idea.day)}-${idea.kind.name}.$ext';

  /// Makes (or reuses) today's animated reel for [idea].
  Future<RecordedVideo?> _reel(MarketingIdea idea, BusinessSettings settings, PosterInputs inputs, {void Function(double)? onProgress}) async {
    final cached = _reels[idea.id];
    if (cached != null) return cached;
    Uint8List? logo;
    try {
      if (settings.logoBase64 != null) logo = base64Decode(settings.logoBase64!);
    } catch (_) {}
    final script = ReelScript.fromRecipe(idea.recipe,
        shopName: inputs.shopName, phone: settings.mobileNumber, photoCount: inputs.photos.length, hasLogo: logo != null);
    final v = await makeReel(script, photos: inputs.photos, logo: logo, onProgress: onProgress);
    if (v != null) _reels[idea.id] = v;
    return v;
  }

  Future<void> _previewReel(MarketingIdea idea, BusinessSettings settings, SocialStatus social, PosterInputs inputs) async {
    final post = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReelPreviewDialog(make: (onProgress) => _reel(idea, settings, inputs, onProgress: onProgress), postLabel: _actionLabel(idea, social)),
    );
    if (post == true && mounted) await _act(idea, settings, social, inputs);
  }

  Future<void> _act(MarketingIdea idea, BusinessSettings settings, SocialStatus social, PosterInputs inputs) async {
    setState(() => _busy = tr('Preparing…'));
    try {
      final png = await _png();
      if (!mounted) return;
      if (png == null) return showError(context, tr('Could not create the poster image.'));
      final caption = posterCaption(idea.recipe, shopName: settings.shopName, phone: settings.mobileNumber, address: settings.address);

      if (idea.format == IdeaFormat.flyer) {
        await printHtml(_a5Html(png));
        await _done(idea, settings);
        return;
      }

      // The reel is recorded in the browser (about 8 seconds).
      Uint8List media = png;
      var mime = 'image/png';
      if (idea.format == IdeaFormat.reel) {
        setState(() => _busy = tr('Making your reel…'));
        final video = await _reel(idea, settings, inputs, onProgress: (p) {
          if (mounted) setState(() => _busy = tr('Making your reel… {0}%', [(p * 100).round()]));
        });
        if (!mounted) return;
        if (video != null) {
          media = video.bytes;
          mime = video.mimeType;
        }
      }

      if (social.connected) {
        setState(() => _busy = tr('Posting…'));
        var targets = social.targets;
        var upload = media;
        var uploadMime = mime;
        if (mime == 'image/png') {
          // Instagram only takes JPEG photos.
          final jpeg = await pngToJpeg(png);
          if (jpeg != null) {
            upload = jpeg;
            uploadMime = 'image/jpeg';
          } else {
            targets = targets.where((t) => t != SocialTarget.instagram).toList();
          }
        } else if (!mime.contains('mp4')) {
          // This browser made WebM: Facebook takes it, Instagram Reels don't.
          targets = targets.where((t) => t != SocialTarget.instagram).toList();
        }
        final res = await SocialService.instance.publish(bytes: upload, mimeType: uploadMime, caption: caption, targets: targets);
        if (!mounted) return;
        if (res.posted.isEmpty) {
          showError(context, tr('Could not post: {0}', [res.errors.values.firstOrNull ?? tr('please try again')]));
          return;
        }
        final names = res.posted.map((t) => t == SocialTarget.facebook ? 'Facebook' : 'Instagram').join(' & ');
        _snack(
          res.errors.isEmpty ? tr('Posted to {0}.', [names]) : tr('Posted to {0}. Not posted: {1}', [names, res.errors.values.join('; ')]),
          action: SnackBarAction(label: tr('WhatsApp Status'), onPressed: () => _share(media, mime, idea, caption)),
        );
        await _done(idea, settings);
        return;
      }

      // Not connected: the phone's share sheet (WhatsApp, Instagram…).
      final ok = await _share(media, mime, idea, caption);
      if (ok) await _done(idea, settings);
    } catch (e) {
      if (mounted) showError(context, tr('Could not post: {0}', [e.toString()]));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Share sheet (or download on a computer). False if the person cancelled.
  Future<bool> _share(Uint8List bytes, String mime, MarketingIdea idea, String caption) async {
    await Clipboard.setData(ClipboardData(text: caption));
    final name = _fileName(idea, mime.contains('video') ? (mime.contains('mp4') ? 'mp4' : 'webm') : 'png');
    if (canShareFile(name, mime)) {
      final r = await shareFile(bytes, name, mime);
      if (r == ShareFileResult.cancelled) return false;
      if (r == ShareFileResult.shared) {
        _snack(tr('Shared. The caption is copied – paste it in your post.'));
        return true;
      }
    }
    downloadFile(bytes, name, mime);
    _snack(tr('Saved to Downloads. The caption is copied – paste it in your post.'));
    return true;
  }

  void _snack(String msg, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), action: action, duration: const Duration(seconds: 6)));
  }

  /// After posting: turn the offer on for billing, remember the post.
  Future<void> _done(MarketingIdea idea, BusinessSettings settings) async {
    final offer = idea.offerName;
    if (offer != null && !settings.growOffers.any((o) => o.toLowerCase() == offer.toLowerCase())) {
      try {
        await (widget.saveSettings ?? BusinessSettingsRepository.instance.save)({'growOffers': offerNamesOf([offer, ...settings.growOffers])});
      } catch (_) {}
    }
    await _decide(idea, 'posted');
  }

  static String _a5Html(Uint8List png) => '<!doctype html><html><head><meta charset="utf-8"><title>Flyer</title><style>'
      '@page{size:A5 portrait;margin:8mm}html,body{margin:0;height:100%}'
      'body{display:flex;align-items:center;justify-content:center}'
      'img{width:100%;max-height:100%;object-fit:contain}'
      '</style></head><body><img src="data:image/png;base64,${base64Encode(png)}"></body></html>';
}

/// Makes the reel (about 10 seconds, shown with progress), then plays it.
class _ReelPreviewDialog extends StatefulWidget {
  const _ReelPreviewDialog({required this.make, required this.postLabel});
  final Future<RecordedVideo?> Function(void Function(double) onProgress) make;
  final String postLabel;

  @override
  State<_ReelPreviewDialog> createState() => _ReelPreviewDialogState();
}

class _ReelPreviewDialogState extends State<_ReelPreviewDialog> {
  double _p = 0;
  String? _url;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.make((p) {
      if (mounted) setState(() => _p = p);
    }).then((v) {
      if (!mounted) return;
      setState(() {
        if (v == null) {
          _failed = true;
        } else {
          _url = objectUrl(v.bytes, v.mimeType);
        }
      });
    });
  }

  @override
  void dispose() {
    final u = _url;
    if (u != null) revokeObjectUrl(u);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      title: Text(tr('Your reel')),
      content: SizedBox(
        width: 300,
        height: 500,
        child: _failed
            ? Center(child: Text(tr('This browser cannot make videos. Please use Chrome or Safari.'), textAlign: TextAlign.center))
            : _url == null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(width: 64, height: 64, child: CircularProgressIndicator(value: _p == 0 ? null : _p, strokeWidth: 5)),
                      const SizedBox(height: Space.lg),
                      Text(tr('Making your reel… {0}%', [(_p * 100).round()]), style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: Space.sm),
                      Text(tr('Keep this screen open – about 10 seconds.'), textAlign: TextAlign.center, style: TextStyle(color: p.inkSubtle, fontSize: 13)),
                    ],
                  )
                : ClipRRect(borderRadius: BorderRadius.circular(12), child: htmlVideo(_url!)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Close'))),
        if (_url != null) FilledButton(key: const Key('reel-post'), onPressed: () => Navigator.pop(context, true), child: Text(widget.postLabel)),
      ],
    );
  }
}

/// Grow › Connected accounts: one-tap posting to Facebook & Instagram.
class SocialAccountsCard extends StatefulWidget {
  const SocialAccountsCard({super.key});

  @override
  State<SocialAccountsCard> createState() => _SocialAccountsCardState();
}

class _SocialAccountsCardState extends State<SocialAccountsCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    SocialService.instance.addListener(_changed);
    unawaited(SocialService.instance.refresh());
  }

  @override
  void dispose() {
    SocialService.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) showError(context, e is String ? tr(e) : tr('Could not connect. Please try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() => _run(() async {
        final s = await SocialService.instance.connect();
        if (!mounted) return;
        if (!s.connected && s.pages.isNotEmpty) await _pickPage(s);
      });

  Future<void> _pickPage(SocialStatus s) async {
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Which Facebook Page is this cafe?')),
        children: [
          for (final p in s.pages)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p.id),
              child: ListTile(title: Text(p.name), subtitle: Text(p.instagram.isEmpty ? tr('No Instagram linked') : '@${p.instagram}')),
            ),
        ],
      ),
    );
    if (id != null) await SocialService.instance.selectPage(id);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = SocialService.instance.status;
    return SectionCard(
      title: tr('Facebook & Instagram'),
      subtitle: tr('Connect once. Then "Post" publishes there with one tap.'),
      icon: Icons.share_outlined,
      child: !s.available
          ? Text(tr('One-tap posting is being set up by BrandLift. Until then, Post opens your phone\'s share sheet.'), style: TextStyle(color: p.inkMuted))
          : s.connected
              ? Row(
                  children: [
                    Icon(Icons.check_circle_rounded, color: p.success),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Text(
                        s.instagram.isEmpty ? tr('Connected: {0} (Facebook). Link an Instagram business account to the Page to post there too.', [s.pageName]) : tr('Connected: {0} and @{1}', [s.pageName, s.instagram]),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(onPressed: _busy ? null : () => _run(SocialService.instance.disconnect), child: Text(tr('Disconnect'))),
                  ],
                )
              : Wrap(
                  spacing: Space.md,
                  runSpacing: Space.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      key: const Key('social-connect'),
                      onPressed: _busy ? null : (s.pages.isNotEmpty ? () => _run(() => _pickPage(s)) : _connect),
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: Text(s.pages.isNotEmpty ? tr('Choose your Page') : tr('Connect Facebook & Instagram')),
                    ),
                    Text(tr('Needs a Facebook Page and an Instagram business account linked to it.'), style: TextStyle(color: p.inkSubtle, fontSize: 12)),
                  ],
                ),
    );
  }
}

/// Grow › Brand kit: set once, used by every automatic post.
class BrandKitCard extends StatefulWidget {
  const BrandKitCard({super.key, required this.settings, required this.loaded, required this.save});
  final BusinessSettings settings;
  final bool loaded;
  final Future<void> Function(Map<String, dynamic> fields) save;

  @override
  State<BrandKitCard> createState() => _BrandKitCardState();
}

class _BrandKitCardState extends State<BrandKitCard> {
  PosterLang? _lang;
  int? _theme;
  final _insta = TextEditingController();
  bool _filled = false;
  bool _saving = false;

  BrandKit get _kit => BrandKit.of(widget.settings, fallbackLang: PosterLang.from(LanguageController.instance.value.name));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fill();
  }

  @override
  void didUpdateWidget(BrandKitCard old) {
    super.didUpdateWidget(old);
    _fill();
  }

  void _fill() {
    if (_filled || !widget.loaded) return;
    _filled = true;
    _insta.text = widget.settings.data['instagramUrl']?.toString() ?? '';
  }

  @override
  void dispose() {
    _insta.dispose();
    super.dispose();
  }

  String? get _instaError {
    final v = _insta.text.trim();
    return v.isEmpty || reviewLinkOrNull(v) != null ? null : tr('Paste the full link, starting with https://');
  }

  Future<void> _save() async {
    if (_instaError != null) return;
    setState(() => _saving = true);
    try {
      final k = _kit;
      await widget.save({'brandLang': (_lang ?? k.lang).name, 'brandTheme': _theme ?? k.theme, 'instagramUrl': _insta.text.trim()});
      if (mounted) showSuccess(context, tr('Brand kit saved'));
    } catch (_) {
      if (mounted) showError(context, tr('Could not save. Please check your connection.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final k = _kit;
    final lang = _lang ?? k.lang;
    final theme = _theme ?? k.theme;
    return SectionCard(
      title: tr('Brand kit'),
      subtitle: tr('Set once. Every daily post uses these, so your posts always look like you.'),
      icon: Icons.palette_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<PosterLang>(
            key: const Key('brand-lang'),
            initialValue: lang,
            decoration: InputDecoration(labelText: tr('Language your customers read')),
            items: [for (final l in PosterLang.values) DropdownMenuItem(value: l, child: Text(l.label))],
            onChanged: (v) => setState(() => _lang = v),
          ),
          const SizedBox(height: Space.md),
          Text(tr('Brand colours'), style: TextStyle(color: p.inkSubtle, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (var i = 0; i < PosterTheme.all.length; i++)
                Tooltip(
                  message: PosterTheme.all[i].name,
                  child: InkWell(
                    key: Key('brand-theme-$i'),
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _theme = i),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [PosterTheme.all[i].top, PosterTheme.all[i].bottom]),
                        border: Border.all(color: i == theme ? p.primary : p.border, width: i == theme ? 3 : 1),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('brand-instagram'),
            controller: _insta,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(labelText: tr('Instagram page link (optional)'), hintText: 'https://instagram.com/yourcafe', errorText: _instaError),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const Key('brand-save'),
              onPressed: _saving || !widget.loaded || _instaError != null ? null : _save,
              child: Text(_saving ? tr('Saving…') : tr('Save')),
            ),
          ),
          if (!k.isSet)
            Text(tr('Not saved yet – posts use your app language and the first colours.'), style: TextStyle(color: p.inkSubtle, fontSize: 12)),
        ],
      ),
    );
  }
}
