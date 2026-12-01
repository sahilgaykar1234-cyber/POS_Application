import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/theme/tokens.dart';
import '../../core/web/browser_io.dart';
import '../../core/widgets/ui.dart';
import '../menu/menu_models.dart';
import '../settings/business_settings.dart';
import 'bill_promo.dart';
import 'poster_canvas.dart';
import 'poster_models.dart';
import 'poster_store.dart';
import 'package:pos_app/core/i18n/tr.dart';
import '../menu/menu_photo.dart';

/// Menu photos downloaded for posters, kept for this session only.
class PosterPhotos {
  PosterPhotos._();
  static final Map<String, Future<Uint8List?>> _cache = {};

  /// Tests can replace the downloader.
  static Future<Uint8List?> Function(String url) fetch = fetchBytes;

  static Future<Uint8List?> of(String url) => _cache.putIfAbsent(url, () async => isInlinePhoto(url) ? inlinePhotoBytes(url) : await fetch(url));

  static void clear() => _cache.clear();
}

/// Poster maker: live preview + texts, menu items, colours, QR. Share,
/// download, print or save the design (on this device only).
class PosterEditorScreen extends StatefulWidget {
  const PosterEditorScreen({super.key, required this.cafeId, required this.recipe, required this.menu, required this.settings});

  final String cafeId;
  final PosterRecipe recipe;
  final MenuData menu;
  final BusinessSettings settings;

  @override
  State<PosterEditorScreen> createState() => _PosterEditorScreenState();
}

class _PosterEditorScreenState extends State<PosterEditorScreen> {
  late PosterRecipe _r = widget.recipe;
  final _posterKey = GlobalKey();
  late final _headline = TextEditingController(text: _r.headline);
  late final _title = TextEditingController(text: _r.title);
  late final _offer = TextEditingController(text: _r.offer);
  late final _detail = TextEditingController(text: _r.detail);
  late final _link = TextEditingController(text: _r.link);

  /// Photo picked from this device (not saved with the design).
  Uint8List? _devicePhoto;
  List<Uint8List> _itemPhotos = const [];
  bool _photoFailed = false;
  bool _busy = false;
  bool _saved = false;

  String? get _reviewUrl => reviewLinkOrNull(widget.settings.googleReviewUrl);

  @override
  void initState() {
    super.initState();
    _r = _r.copyWith(itemIds: _r.itemIds.where((id) => _item(id) != null).toList());
    _loadPhotos();
  }

  @override
  void dispose() {
    for (final c in [_headline, _title, _offer, _detail, _link]) {
      c.dispose();
    }
    super.dispose();
  }

  MenuItem? _item(String id) => widget.menu.items.where((i) => i.id == id).firstOrNull;

  void _set(PosterRecipe r) => setState(() {
        _r = r;
        _saved = false;
      });

  /// Puts the recipe's texts back into the text boxes (after a template /
  /// language / item change filled them in).
  void _syncFields() {
    _headline.text = _r.headline;
    _title.text = _r.title;
    _offer.text = _r.offer;
    _detail.text = _r.detail;
  }

  Future<void> _loadPhotos() async {
    final urls = [for (final id in _r.itemIds) _item(id)?.imageUrl].whereType<String>().toList();
    if (urls.isEmpty) {
      if (mounted) {
        setState(() {
          _itemPhotos = const [];
          _photoFailed = false;
        });
      }
      return;
    }
    final got = await Future.wait(urls.map(PosterPhotos.of));
    if (!mounted) return;
    final ok = got.whereType<Uint8List>().toList();
    for (final b in ok) {
      unawaited(precacheImage(MemoryImage(b), context).catchError((_) {}));
    }
    setState(() {
      _itemPhotos = ok;
      _photoFailed = ok.length < urls.length;
    });
  }

  List<Uint8List> get _photos => _devicePhoto != null ? [_devicePhoto!] : _itemPhotos;

  // ------------------------------------------------------------- choices ---

  void _chooseTemplate(PosterTemplate t) {
    if (t == _r.template) return;
    final fresh = PosterRecipe.start(t, lang: _r.lang, shopName: widget.settings.shopName, hasReviewLink: _reviewUrl != null);
    _set(fresh.copyWith(
      id: _r.id,
      size: _r.size,
      itemIds: t.usesItems ? _r.itemIds.take(t.maxItems).toList() : const [],
      qr: t == PosterTemplate.reviewUs ? fresh.qr : _r.qr,
      link: _r.link,
    ));
    _fillFromItems();
    _syncFields();
    _loadPhotos();
  }

  void _chooseLang(PosterLang l) {
    _set(_r.withDefaultTexts(l, shopName: widget.settings.shopName));
    _fillFromItems();
    _syncFields();
  }

  void _chooseFestival(Festival f) {
    _set(_r.copyWith(title: f.greeting(_r.lang)));
    _title.text = _r.title;
  }

  /// Title and price from the chosen menu items.
  void _fillFromItems() {
    final items = _r.itemIds.map(_item).whereType<MenuItem>().toList();
    if (items.isEmpty || !_r.template.usesItems) return;
    _r = _r.withItems(items);
  }

  Future<void> _pickItem(int slot) async {
    final picked = await showModalBottomSheet<MenuItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _MenuItemPicker(items: widget.menu.items),
    );
    if (picked == null || !mounted) return;
    final ids = [..._r.itemIds];
    if (slot < ids.length) {
      ids[slot] = picked.id;
    } else {
      ids.add(picked.id);
    }
    _set(_r.copyWith(itemIds: ids.toSet().toList()));
    _fillFromItems();
    _syncFields();
    setState(() => _devicePhoto = null);
    _loadPhotos();
  }

  void _removeItem(String id) {
    _set(_r.copyWith(itemIds: [..._r.itemIds]..remove(id)));
    _loadPhotos();
  }

  Future<void> _pickDevicePhoto() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    final f = res?.files.single;
    if (f == null || f.bytes == null || !mounted) return;
    if (f.size > 8 * 1024 * 1024) return showError(context, tr('Please choose a photo smaller than 8 MB.'));
    await precacheImage(MemoryImage(f.bytes!), context).catchError((_) {});
    setState(() {
      _devicePhoto = f.bytes;
      _r = _r.copyWith(usePhoto: true);
    });
  }

  // ------------------------------------------------------------- output ----

  String get _fileName {
    final base = '${widget.settings.shopName} ${_r.headline}'.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return '${base.isEmpty ? 'poster' : base}.png';
  }

  String get _caption => posterCaption(_r, shopName: widget.settings.shopName, phone: widget.settings.mobileNumber);

  Future<Uint8List?> _png() async {
    // Let the last frame (e.g. a photo just decoded) paint first.
    await WidgetsBinding.instance.endOfFrame;
    try {
      final boundary = _posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final img = await boundary.toImage(pixelRatio: 1);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      return bytes?.buffer.asUint8List();
    } catch (e) {
      debugPrint('Poster not rendered: $e');
      return null;
    }
  }

  Future<void> _run(Future<void> Function(Uint8List png) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _png();
      if (!mounted) return;
      if (png == null) return showError(context, tr('Could not create the poster image.'));
      await action(png);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() => _run((png) async {
        // The caption goes to the clipboard: WhatsApp on iPhone drops a file
        // that is shared together with text.
        await Clipboard.setData(ClipboardData(text: _caption));
        if (canShareFile(_fileName, 'image/png')) {
          final result = await shareFile(png, _fileName, 'image/png');
          if (result == ShareFileResult.shared && mounted) showSuccess(context, tr('Shared. The caption is copied – paste it in your post.'));
          if (result != ShareFileResult.unsupported) return;
        }
        downloadFile(png, _fileName, 'image/png');
        if (mounted) showSuccess(context, tr('Poster saved to Downloads. The caption is copied – paste it in your post.'));
      });

  Future<void> _download() => _run((png) async {
        downloadFile(png, _fileName, 'image/png');
        if (mounted) showSuccess(context, tr('Poster saved to Downloads.'));
      });

  Future<void> _print() => _run((png) async {
        final story = _r.size == PosterSize.story;
        await printHtml('<!doctype html><html><head><meta charset="utf-8"><title>Poster</title><style>'
            '@page{size:A5 portrait;margin:8mm}html,body{margin:0;height:100%}'
            'body{display:flex;align-items:center;justify-content:center}'
            'img{${story ? 'height:100%' : 'width:100%'};max-width:100%;max-height:100%;object-fit:contain}'
            '</style></head><body><img src="data:image/png;base64,${base64Encode(png)}"></body></html>');
      });

  Future<void> _copyCaption() async {
    await Clipboard.setData(ClipboardData(text: _caption));
    if (mounted) showSuccess(context, tr('Caption copied'));
  }

  Future<void> _save() async {
    final ok = await PosterStore.instance.save(widget.cafeId, _r);
    if (!mounted) return;
    if (!ok) return showError(context, tr('This browser did not allow saving. Download the poster instead.'));
    setState(() => _saved = true);
    showSuccess(context, _devicePhoto != null
        ? tr('Design saved on this device. Photos from your phone are not kept – pick it again next time.')
        : tr('Design saved on this device.'));
  }

  // ------------------------------------------------------------- layout ----

  @override
  Widget build(BuildContext context) {
    final wide = context.isDesktop;
    final preview = _preview(context);
    final form = _form(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Poster maker')),
        actions: [
          IconButton(
            key: const Key('poster-save'),
            tooltip: tr('Save design on this device'),
            onPressed: _save,
            icon: Icon(_saved ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined),
          ),
          const SizedBox(width: Space.sm),
        ],
      ),
      bottomNavigationBar: _actionsBar(context),
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: Padding(padding: const EdgeInsets.all(Space.xl), child: preview)),
                SizedBox(width: 460, child: ListView(padding: const EdgeInsets.fromLTRB(0, Space.xl, Space.xl, Space.xl), children: form)),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(Space.lg),
              children: [
                SizedBox(height: _r.size == PosterSize.story ? 460 : 340, child: preview),
                const SizedBox(height: Space.lg),
                ...form,
              ],
            ),
    );
  }

  Widget _preview(BuildContext context) {
    final s = widget.settings;
    return Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: Material(
          elevation: 6,
          shadowColor: Colors.black26,
          child: RepaintBoundary(
            key: _posterKey,
            child: PosterCanvas(
              recipe: _r,
              inputs: PosterInputs(
                shopName: s.shopName.isEmpty ? tr('My Cafe') : s.shopName,
                phone: s.mobileNumber,
                address: s.address,
                logoBase64: s.logoBase64,
                reviewUrl: _reviewUrl,
                photos: _photos,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionsBar(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (canPrintHtml)
                OutlinedButton.icon(onPressed: _busy ? null : _print, icon: const Icon(Icons.print_outlined), label: Text(tr('Print (A5)'))),
              OutlinedButton.icon(onPressed: _busy ? null : _download, icon: const Icon(Icons.download_rounded), label: Text(tr('Download'))),
              FilledButton.icon(
                key: const Key('poster-share'),
                onPressed: _busy ? null : _share,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.ios_share_rounded),
                label: Text(tr('Share')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _form(BuildContext context) {
    final p = context.palette;
    final t = _r.template;
    return [
      SectionCard(
        title: tr('Design'),
        icon: Icons.palette_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<PosterTemplate>(
              key: const Key('poster-template'),
              initialValue: t,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Template')),
              items: [
                for (final x in PosterTemplate.values)
                  DropdownMenuItem(value: x, child: Row(children: [Icon(x.icon, size: 18), const SizedBox(width: Space.sm), Flexible(child: Text(tr(x.englishName), overflow: TextOverflow.ellipsis))])),
              ],
              onChanged: (v) => v == null ? null : _chooseTemplate(v),
            ),
            const SizedBox(height: Space.md),
            SegmentedButton<PosterSize>(
              segments: [
                ButtonSegment(value: PosterSize.square, icon: const Icon(Icons.crop_square_rounded), label: Text(tr('Post (square)'))),
                ButtonSegment(value: PosterSize.story, icon: const Icon(Icons.crop_portrait_rounded), label: Text(tr('Status / Story'))),
              ],
              selected: {_r.size},
              onSelectionChanged: (s) => _set(_r.copyWith(size: s.first)),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<PosterLang>(
              key: const Key('poster-lang'),
              initialValue: _r.lang,
              decoration: InputDecoration(labelText: tr('Poster language'), helperText: tr('Changing it fills in new texts')),
              items: [for (final l in PosterLang.values) DropdownMenuItem(value: l, child: Text(l.label))],
              onChanged: (v) => v == null ? null : _chooseLang(v),
            ),
            const SizedBox(height: Space.md),
            Text(tr('Colours'), style: TextStyle(color: p.inkSubtle, fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (var i = 0; i < PosterTheme.all.length; i++)
                  Tooltip(
                    message: PosterTheme.all[i].name,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _set(_r.copyWith(theme: i)),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [PosterTheme.all[i].top, PosterTheme.all[i].bottom]),
                          border: Border.all(color: i == _r.theme ? p.primary : p.border, width: i == _r.theme ? 3 : 1),
                        ),
                        alignment: Alignment.center,
                        child: Container(width: 12, height: 12, decoration: BoxDecoration(shape: BoxShape.circle, color: PosterTheme.all[i].accent)),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      if (t.usesItems || t == PosterTemplate.announcement) _photoCard(context),
      SectionCard(
        title: tr('Texts'),
        icon: Icons.text_fields_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (t == PosterTemplate.festival) ...[
              Wrap(
                spacing: Space.xs,
                runSpacing: Space.xs,
                children: [
                  for (final f in Festival.all)
                    ActionChip(label: Text(f.greeting(_r.lang), style: const TextStyle(fontSize: 12)), onPressed: () => _chooseFestival(f)),
                ],
              ),
              const SizedBox(height: Space.md),
            ],
            _text(_headline, tr('Top line'), (v) => _r.copyWith(headline: v), max: 40),
            _text(_title, t == PosterTemplate.festival ? tr('Greeting') : tr('Main text'), (v) => _r.copyWith(title: v), max: 80),
            _text(_offer, tr('Price / offer badge'), (v) => _r.copyWith(offer: v), max: 30, hint: tr('e.g. ₹199 or 20% OFF – leave empty to hide')),
            _text(_detail, tr('Small text'), (v) => _r.copyWith(detail: v), max: 90),
          ],
        ),
      ),
      SectionCard(
        title: tr('Footer'),
        icon: Icons.qr_code_2_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _r.showContact,
              title: Text(tr('Show phone and address')),
              subtitle: Text(tr('From Settings › Business profile')),
              onChanged: (v) => _set(_r.copyWith(showContact: v)),
            ),
            const SizedBox(height: Space.sm),
            DropdownButtonFormField<PosterQr>(
              key: const Key('poster-qr'),
              initialValue: _r.qr,
              decoration: InputDecoration(labelText: tr('QR code')),
              items: [
                DropdownMenuItem(value: PosterQr.none, child: Text(tr('No QR code'))),
                DropdownMenuItem(value: PosterQr.review, child: Text(tr('Google review link'))),
                DropdownMenuItem(value: PosterQr.link, child: Text(tr('Other link (Instagram, online menu…)'))),
              ],
              onChanged: (v) => v == null ? null : _set(_r.copyWith(qr: v)),
            ),
            if (_r.qr == PosterQr.review && _reviewUrl == null)
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text(tr('Add your Google review link in Grow › Promotions on bills first.'), style: TextStyle(color: p.warning, fontSize: 13)),
              ),
            if (_r.qr == PosterQr.link) ...[
              const SizedBox(height: Space.md),
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(labelText: tr('Link'), hintText: 'https://instagram.com/yourcafe'),
                onChanged: (v) => _set(_r.copyWith(link: v.trim())),
              ),
            ],
          ],
        ),
      ),
      SectionCard(
        title: tr('Caption for your post'),
        icon: Icons.short_text_rounded,
        trailing: TextButton.icon(onPressed: _copyCaption, icon: const Icon(Icons.copy_rounded, size: 16), label: Text(tr('Copy'))),
        child: SelectableText(_caption, style: TextStyle(color: p.inkMuted, fontSize: 13, height: 1.4)),
      ),
    ];
  }

  Widget _photoCard(BuildContext context) {
    final p = context.palette;
    final t = _r.template;
    final items = _r.itemIds.map(_item).whereType<MenuItem>().toList();
    return SectionCard(
      title: t.usesItems ? tr('Menu items and photo') : tr('Photo'),
      icon: Icons.photo_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restaurant_rounded),
              title: Text(items[i].name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(items[i].priceSummary),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: tr('Change'), onPressed: () => _pickItem(i), icon: const Icon(Icons.swap_horiz_rounded)),
                IconButton(tooltip: tr('Remove'), onPressed: () => _removeItem(items[i].id), icon: const Icon(Icons.close_rounded)),
              ]),
            ),
          if (t.usesItems && items.length < t.maxItems)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('poster-add-item'),
                onPressed: widget.menu.items.isEmpty ? null : () => _pickItem(items.length),
                icon: const Icon(Icons.add_rounded),
                label: Text(items.isEmpty ? tr('Choose menu item') : tr('Add second item')),
              ),
            ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(onPressed: _pickDevicePhoto, icon: const Icon(Icons.add_photo_alternate_outlined), label: Text(tr('Photo from this device'))),
              if (_devicePhoto != null)
                TextButton(onPressed: () => setState(() => _devicePhoto = null), child: Text(tr('Use menu photo'))),
              FilterChip(
                label: Text(tr('Show photo')),
                selected: _r.usePhoto,
                onSelected: (v) => _set(_r.copyWith(usePhoto: v)),
              ),
            ],
          ),
          if (_photoFailed && _devicePhoto == null)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Text(
                tr('The menu photo could not be loaded for the poster. Use "Photo from this device", or ask your developer to allow photo downloads (Storage CORS).'),
                style: TextStyle(color: p.warning, fontSize: 13),
              ),
            ),
          if (_devicePhoto != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Text(tr('This photo stays on this device and is not uploaded anywhere.'), style: TextStyle(color: p.inkSubtle, fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget _text(TextEditingController c, String label, PosterRecipe Function(String v) apply, {required int max, String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: Space.md),
        child: TextField(
          controller: c,
          maxLength: max,
          decoration: InputDecoration(labelText: label, hintText: hint, counterText: ''),
          onChanged: (v) => _set(apply(v)),
        ),
      );
}

/// Searchable list of menu items.
class _MenuItemPicker extends StatefulWidget {
  const _MenuItemPicker({required this.items});
  final List<MenuItem> items;

  @override
  State<_MenuItemPicker> createState() => _MenuItemPickerState();
}

class _MenuItemPickerState extends State<_MenuItemPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.items.where((i) => i.isAvailable && i.name.toLowerCase().contains(_q)).toList()
      ..sort((a, b) => (b.imageUrl != null ? 1 : 0).compareTo(a.imageUrl != null ? 1 : 0));
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: SearchField(hint: 'Search menu', onChanged: (v) => setState(() => _q = v.trim().toLowerCase())),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(child: Text(tr('No items found')))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final it = list[i];
                      return ListTile(
                        leading: Icon(it.imageUrl != null ? Icons.photo_rounded : Icons.restaurant_rounded, color: context.palette.inkSubtle),
                        title: Text(it.name),
                        subtitle: Text(it.priceSummary),
                        onTap: () => Navigator.pop(context, it),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
