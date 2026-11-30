import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/data/firestore_paths.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/web/browser_io.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/ui.dart';
import '../menu/menu_models.dart';
import '../menu/menu_repository.dart';
import '../orders/order_model.dart';
import '../orders/order_service.dart';
import '../settings/business_settings.dart';
import 'bill_promo.dart';
import 'grow_insights.dart';
import 'grow_offers_card.dart';
import 'grow_winback_screen.dart';
import 'poster_editor_screen.dart';
import 'poster_models.dart';
import 'poster_store.dart';
import 'today_card.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Grow: marketing tools that use what the POS already knows. Everything is
/// made on this device: posters are never uploaded and no new Firebase
/// collections are used (the only cloud data is the two bill-promotion
/// fields in the existing business settings document).
class GrowScreen extends StatefulWidget {
  const GrowScreen({
    super.key,
    this.cafeId,
    this.settingsStream,
    this.menuStream,
    this.ordersStream,
    this.saveSettings,
    this.now,
    this.loadOptedIn,
    this.optOut,
    this.openChat,
  });

  /// Test hooks (default: the signed-in cafe, live Firestore).
  final String? cafeId;
  final Stream<BusinessSettings>? settingsStream;
  final Stream<MenuData>? menuStream;
  final Stream<List<PosOrder>>? ordersStream;
  final DateTime? now;
  final Future<List<PosOrder>> Function()? loadOptedIn;
  final Future<int> Function(String phone)? optOut;
  final Future<bool> Function(String number, String text)? openChat;
  final Future<void> Function(Map<String, dynamic> fields)? saveSettings;

  @override
  State<GrowScreen> createState() => _GrowScreenState();
}

class _GrowScreenState extends State<GrowScreen> {
  late final String _cafeId = widget.cafeId ?? FirestorePaths.activeCafeId;
  late final _settings = widget.settingsStream ?? BusinessSettingsRepository.instance.watch();
  late final _menu = widget.menuStream ?? MenuRepository(_cafeId).watchMenu();
  // The orders the daily screens already keep loaded: no extra reads.
  late final _orders = widget.ordersStream ?? OrderService.instance.watchLive();
  BusinessSettings _s = BusinessSettings.empty;
  MenuData _m = MenuData(categories: const [], subcategories: const [], items: const []);
  List<PosterRecipe> _saved = const [];

  @override
  void initState() {
    super.initState();
    PosterStore.instance.addListener(_loadSaved);
    _loadSaved();
  }

  @override
  void dispose() {
    PosterStore.instance.removeListener(_loadSaved);
    super.dispose();
  }

  Future<void> _loadSaved() async {
    final list = await PosterStore.instance.load(_cafeId);
    if (mounted) setState(() => _saved = list);
  }

  void _open(PosterRecipe r) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PosterEditorScreen(cafeId: _cafeId, recipe: r, menu: _m, settings: _s)),
      );

  PosterLang get _lang => PosterLang.from(LanguageController.instance.value.name);

  PosterRecipe _recipe(PosterTemplate t) => PosterRecipe.start(
        t,
        lang: _lang,
        shopName: _s.shopName,
        hasReviewLink: reviewLinkOrNull(_s.googleReviewUrl) != null,
      );

  void _start(PosterTemplate t) => _open(_recipe(t));

  Future<void> _delete(PosterRecipe r) async {
    final ok = await showConfirmDialog(context, title: tr('Delete this design?'), message: tr('It is removed from this device.'), confirmLabel: tr('Delete'));
    if (ok) await PosterStore.instance.delete(_cafeId, r.id);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<BusinessSettings>(
      stream: _settings,
      builder: (context, s) {
        if (s.hasData) _s = s.data!;
        return StreamBuilder<MenuData>(
          stream: _menu,
          builder: (context, m) {
            if (m.hasData) _m = m.data!;
            return StreamBuilder<List<PosOrder>>(
              stream: _orders,
              builder: (context, o) {
                final save = widget.saveSettings ?? BusinessSettingsRepository.instance.save;
                return PageBody(
                  maxWidth: 1100,
                  children: [
                    PageHeader(
                      title: tr('Grow'),
                      subtitle: tr('Posters and promotions for your cafe. Made on this device – nothing is uploaded.'),
                    ),
                    if (s.hasData && m.hasData && o.hasData)
                      TodayMarketingCard(
                        cafeId: _cafeId,
                        saveSettings: widget.saveSettings,
                        now: widget.now,
                        data: (settings: s.data!, menu: m.data!, orders: o.data!),
                      ),
                    if (o.hasData && m.hasData)
                      _InsightsCard(
                        insights: SalesInsights.compute(o.data!, _m, now: widget.now),
                        lang: _lang,
                        recipe: _recipe,
                        open: _open,
                      ),
                    _templates(context),
                    if (_saved.isNotEmpty) _savedCard(context),
                    BrandKitCard(settings: _s, loaded: s.hasData, save: save),
                    const SocialAccountsCard(),
                    GrowOffersCard(settings: _s, loaded: s.hasData, orders: o.data, save: save),
                    _winBackCard(context, o.data),
                    BillPromoCard(
                      settings: _s,
                      loaded: s.hasData,
                      save: save,
                      onMakeReviewPoster: () => _start(PosterTemplate.reviewUs),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _winBackCard(BuildContext context, List<PosOrder>? recent) => SectionCard(
        title: tr('Win back regulars'),
        subtitle: tr('Message regulars who agreed to get offers and have not visited for a while. Free – one WhatsApp at a time.'),
        icon: Icons.favorite_border_rounded,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            key: const Key('open-winback'),
            onPressed: recent == null
                ? null
                : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => WinBackScreen(
                          cafeId: _cafeId,
                          shopName: _s.shopName,
                          recent: recent,
                          loadOptedIn: widget.loadOptedIn,
                          optOut: widget.optOut,
                          openChat: widget.openChat,
                          now: widget.now,
                        ),
                      ),
                    ),
            icon: const Icon(Icons.search_rounded, size: 18),
            label: Text(tr('Find regulars to win back')),
          ),
        ),
      );

  Widget _templates(BuildContext context) {
    final p = context.palette;
    String hint(PosterTemplate t) => switch (t) {
          PosterTemplate.special => tr('One dish with its photo and price'),
          PosterTemplate.combo => tr('Two items together at one price'),
          PosterTemplate.happyHour => tr('A discount at your quiet hours'),
          PosterTemplate.newItem => tr('Launch a new dish'),
          PosterTemplate.festival => tr('Diwali, Uttarayan, Holi and more'),
          PosterTemplate.reviewUs => tr('Table card with your Google review QR'),
          PosterTemplate.announcement => tr('Opening, new timings, any news'),
          PosterTemplate.dailyFlyer => tr('Menu board for the counter or tables'),
        };
    return SectionCard(
      title: tr('Make a poster'),
      subtitle: tr('For WhatsApp Status, Instagram, Facebook or to print'),
      icon: Icons.auto_awesome_rounded,
      child: LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth > 820 ? 4 : (c.maxWidth > 520 ? 3 : 2);
          const gap = Space.md;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final t in PosterTemplate.values)
                SizedBox(
                  width: w,
                  child: Material(
                    color: p.surfaceAlt,
                    borderRadius: Radii.cardR,
                    child: InkWell(
                      key: Key('grow-template-${t.name}'),
                      borderRadius: Radii.cardR,
                      onTap: () => _start(t),
                      child: Padding(
                        padding: const EdgeInsets.all(Space.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(color: p.primaryTint, borderRadius: BorderRadius.circular(10)),
                              child: Icon(t.icon, color: p.primary),
                            ),
                            const SizedBox(height: Space.sm),
                            Text(tr(t.englishName), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(hint(t), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.inkSubtle, fontSize: 12, height: 1.3)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _savedCard(BuildContext context) {
    final p = context.palette;
    return SectionCard(
      title: tr('My saved designs'),
      subtitle: tr('Saved in this browser only – they are not on your other devices.'),
      icon: Icons.bookmarks_outlined,
      child: Column(
        children: [
          for (final r in _saved)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: LinearGradient(colors: [PosterTheme.at(r.theme).top, PosterTheme.at(r.theme).bottom]),
                ),
                child: Icon(r.template.icon, color: PosterTheme.at(r.theme).accent, size: 20),
              ),
              title: Text([r.headline, r.title].where((s) => s.trim().isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                [tr(r.template.englishName), if (r.savedAt != null) Fmt.date(r.savedAt!)].join(' · '),
                style: TextStyle(color: p.inkSubtle, fontSize: 12),
              ),
              onTap: () => _open(r),
              trailing: IconButton(tooltip: tr('Delete'), onPressed: () => _delete(r), icon: const Icon(Icons.delete_outline_rounded)),
            ),
        ],
      ),
    );
  }
}

/// Grow › Insights: what sold, what didn't, quiet times – each with a
/// one-tap poster to act on it.
class _InsightsCard extends StatelessWidget {
  const _InsightsCard({required this.insights, required this.lang, required this.recipe, required this.open});
  final SalesInsights insights;
  final PosterLang lang;
  final PosterRecipe Function(PosterTemplate t) recipe;
  final void Function(PosterRecipe r) open;

  String _vsBefore(num now, num before) {
    final c = SalesInsights.change(now, before);
    if (c == null) return tr('No orders the week before');
    return tr('{0} vs the week before', ['${c > 0 ? '+' : ''}$c%']);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final i = insights;
    final tiles = ResponsiveGrid(
      minTileWidth: 200,
      maxColumns: 3,
      children: [
        StatCard(label: tr('Orders, last 7 days'), value: '${i.orders7}', icon: Icons.receipt_long_rounded, caption: _vsBefore(i.orders7, i.ordersPrev7)),
        StatCard(label: tr('Sales, last 7 days'), value: Fmt.money(i.sales7), icon: Icons.currency_rupee_rounded, caption: _vsBefore(i.sales7, i.salesPrev7)),
        StatCard(label: tr('Average bill'), value: Fmt.money(i.avgBill7.round()), icon: Icons.shopping_basket_rounded, caption: _vsBefore(i.avgBill7, i.avgBillPrev7)),
      ],
    );

    final ideas = <Widget>[];
    void idea(String key, IconData icon, Color color, String title, String text, PosterRecipe Function() make) => ideas.add(_Idea(
          key: Key('insight-$key'),
          icon: icon,
          color: color,
          title: title,
          text: text,
          onPoster: () => open(make()),
        ));

    if (i.rising != null) {
      final r = i.rising!;
      idea('rising', Icons.trending_up_rounded, p.success, tr('Rising fast: {0}', [r.item.name]),
          tr('{0} sold this week, {1} the week before. Ride the trend!', [r.qty, r.prevQty]),
          () => recipe(PosterTemplate.special).withItems([r.item]));
    }
    if (i.bestSeller != null) {
      final b = i.bestSeller!;
      idea('best', Icons.emoji_events_rounded, p.warning, tr('Best seller: {0}', [b.item.name]),
          tr('{0} sold in the last 4 weeks. Feature it as today\'s special.', [b.qty]),
          () => recipe(PosterTemplate.special).withItems([b.item]));
    }
    if (i.together != null) {
      final t = i.together!;
      double low(MenuItem m) => m.variants.isEmpty ? 0 : m.variants.map((v) => v.price).reduce((a, b) => a < b ? a : b);
      final price = comboPrice(low(t.a) + low(t.b));
      idea('together', Icons.join_inner_rounded, p.info, tr('Often ordered together: {0} + {1}', [t.a.name, t.b.name]),
          tr('On {0} bills in 4 weeks. Offer them as a combo for {1}.', [t.orders, Fmt.money(price)]),
          () => recipe(PosterTemplate.combo).withItems([t.a, t.b], price: price));
    }
    if (i.quietSlot != null) {
      final q = i.quietSlot!;
      final range = hourRange(q.startHour);
      idea('quiet-hours', Icons.hourglass_empty_rounded, p.violet, tr('Quiet time: {0}', [range]),
          tr('{0}% fewer orders than your average two hours. Try a happy hour.', [q.percentBelow]),
          () => recipe(PosterTemplate.happyHour).copyWith(detail: everyDayAt(lang, range)));
    }
    if (i.quietDay != null) {
      final d = i.quietDay!;
      idea('quiet-day', Icons.event_busy_rounded, p.violet, tr('Slowest day: {0}', [tr(weekdayName(d.weekday))]),
          tr('{0}% fewer orders than an average day. Try an offer just for that day.', [d.percentBelow]),
          () => recipe(PosterTemplate.happyHour).copyWith(detail: everyWeekday(lang, d.weekday)));
    }
    if (i.slow.isNotEmpty) {
      idea('slow', Icons.trending_down_rounded, p.danger, tr('Not selling: {0}', [i.slow.map((s) => s.item.name).join(', ')]),
          tr('Sold once or never in 4 weeks. Promote them, or take them off the menu.'),
          () => recipe(PosterTemplate.special).withItems([i.slow.first.item]));
    }

    return SectionCard(
      title: tr('Insights from your sales'),
      subtitle: tr('Last 4 weeks · worked out on this device, nothing is stored'),
      icon: Icons.insights_rounded,
      child: !i.enoughData
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.sm),
              child: Text(
                tr('Insights appear after about {0} bills in 4 weeks. So far: {1}.', [kMinOrdersForInsights, i.ordersInWindow]),
                style: TextStyle(color: p.inkMuted),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tiles,
                const SizedBox(height: Space.md),
                if (ideas.isEmpty)
                  Text(tr('No clear patterns yet – keep billing and check again next week.'), style: TextStyle(color: p.inkMuted))
                else
                  ...ideas,
              ],
            ),
    );
  }
}

class _Idea extends StatelessWidget {
  const _Idea({super.key, required this.icon, required this.color, required this.title, required this.text, required this.onPoster});
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final VoidCallback onPoster;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.only(top: Space.sm),
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(border: Border.all(color: p.border), borderRadius: Radii.cardR),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        spacing: Space.md,
        runSpacing: Space.sm,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color),
                const SizedBox(width: Space.md),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(text, style: TextStyle(color: p.inkMuted, fontSize: 13, height: 1.35)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonalIcon(onPressed: onPoster, icon: const Icon(Icons.auto_awesome_rounded, size: 18), label: Text(tr('Make poster'))),
        ],
      ),
    );
  }
}

/// Grow › Promotions on bills: an offer line and the Google review QR on
/// every bill (printed, PDF, image and WhatsApp).
class BillPromoCard extends StatefulWidget {
  const BillPromoCard({super.key, required this.settings, required this.loaded, required this.save, this.onMakeReviewPoster});
  final BusinessSettings settings;
  final bool loaded;
  final Future<void> Function(Map<String, dynamic> fields) save;
  final VoidCallback? onMakeReviewPoster;

  @override
  State<BillPromoCard> createState() => _BillPromoCardState();
}

class _BillPromoCardState extends State<BillPromoCard> {
  final _promo = TextEditingController();
  final _review = TextEditingController();
  bool _filled = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fill();
  }

  @override
  void didUpdateWidget(BillPromoCard old) {
    super.didUpdateWidget(old);
    _fill();
  }

  /// Fills the boxes once, when the settings have arrived.
  void _fill() {
    if (_filled || !widget.loaded) return;
    _filled = true;
    _promo.text = widget.settings.billPromoText;
    _review.text = widget.settings.googleReviewUrl;
  }

  @override
  void dispose() {
    _promo.dispose();
    _review.dispose();
    super.dispose();
  }

  bool get _dirty => _promo.text.trim() != widget.settings.billPromoText || _review.text.trim() != widget.settings.googleReviewUrl;

  String? get _reviewError {
    final v = _review.text.trim();
    if (v.isEmpty || reviewLinkOrNull(v) != null) return null;
    return tr('Paste the full link, starting with https://');
  }

  Future<void> _save() async {
    if (_reviewError != null) return;
    setState(() => _saving = true);
    try {
      await widget.save({'billPromoText': billPromoOf(_promo.text), 'googleReviewUrl': _review.text.trim()});
      if (mounted) showSuccess(context, tr('Bill promotions saved'));
    } catch (_) {
      if (mounted) showError(context, tr('Could not save. Please check your connection.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _howTo() => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Get your Google review link')),
          content: SizedBox(
            width: 420,
            child: Text(tr(
              '1. Search your cafe name on Google (signed in with the account that manages it).\n'
              '2. In your Business Profile, tap "Ask for reviews" (or "Get more reviews").\n'
              '3. Copy the link it shows (it starts with https://g.page/r/…) and paste it here.',
            )),
          ),
          actions: [
            TextButton(onPressed: () => openInNewTab('https://business.google.com/'), child: Text(tr('Open Google Business'))),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK'))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final link = reviewLinkOrNull(_review.text);
    final suggestions = [
      tr('Show this bill on your next visit for 10% off'),
      tr('Free dessert on your 5th visit – ask us!'),
      tr('Follow us on Instagram for weekly offers'),
    ];
    return SectionCard(
      title: tr('Promotions on bills'),
      subtitle: tr('Added to every printed, PDF and WhatsApp bill. Free – your bills already reach every customer.'),
      icon: Icons.receipt_long_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('promo-text'),
            controller: _promo,
            maxLength: kBillPromoMaxLength,
            maxLines: 2,
            minLines: 1,
            decoration: InputDecoration(labelText: tr('Offer line on the bill'), hintText: tr('Leave empty to show nothing')),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            spacing: Space.xs,
            runSpacing: Space.xs,
            children: [
              for (final s in suggestions)
                ActionChip(
                  label: Text(s, style: const TextStyle(fontSize: 12)),
                  onPressed: () => setState(() => _promo.text = s),
                ),
            ],
          ),
          const SizedBox(height: Space.lg),
          TextField(
            key: const Key('review-link'),
            controller: _review,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: tr('Google review link'),
              hintText: 'https://g.page/r/…/review',
              errorText: _reviewError,
              suffixIcon: IconButton(tooltip: tr('How do I get this link?'), onPressed: _howTo, icon: const Icon(Icons.help_outline_rounded)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (link != null) ...[
            const SizedBox(height: Space.md),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: p.border)),
                  child: QrImageView(data: link, size: 84, padding: EdgeInsets.zero, backgroundColor: Colors.white),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Printed at the bottom of every bill.'), style: TextStyle(color: p.inkMuted, fontSize: 13)),
                      if (widget.onMakeReviewPoster != null)
                        TextButton.icon(
                          onPressed: widget.onMakeReviewPoster,
                          icon: const Icon(Icons.table_restaurant_outlined, size: 18),
                          label: Text(tr('Make a table card with this QR')),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: Space.lg),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const Key('promo-save'),
              onPressed: _saving || !_dirty || _reviewError != null || !widget.loaded ? null : _save,
              child: Text(_saving ? tr('Saving…') : tr('Save')),
            ),
          ),
        ],
      ),
    );
  }
}
