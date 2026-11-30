import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import '../../core/auth/auth_service.dart';
import '../../core/data/firestore_paths.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui.dart';
import '../menu/item_picker_sheet.dart';
import '../menu/menu_models.dart';
import '../menu/menu_repository.dart';
import '../orders/bill_numbers.dart';
import '../orders/custom_item_dialog.dart';
import '../orders/order_model.dart';
import '../orders/order_service.dart';
import '../settings/business_settings.dart';
import 'pos_cart.dart';
import 'print_helper.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Take a new order or edit an existing one (Manager and Captain).
///
/// Wide screens: categories | items | cart side by side.
/// Phones: item list with a sticky "View order" bar opening the cart.
class PosScreen extends StatefulWidget {
  const PosScreen({
    super.key,
    this.editing,
    this.prefilledTable,
    this.standalone = false,
    this.onDone,
    this.menuStream,
    this.settingsStream,
    this.customerLookup,
    this.initialOrderType,
  });

  /// 'Dine-In' or 'Takeaway' for a new order (default: cafe setting).
  final String? initialOrderType;

  /// Test hooks (default: live Firestore).
  final Stream<MenuData>? menuStream;
  final Future<KnownCustomer?> Function(String phone)? customerLookup;
  final Stream<BusinessSettings>? settingsStream;

  final PosOrder? editing;
  final String? prefilledTable;

  /// Opened as its own page (has an app bar and pops when done).
  final bool standalone;

  /// Called after an order is placed/updated (embedded use).
  final VoidCallback? onDone;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final cart = PosCart();
  final _table = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _search = TextEditingController();
  String _query = '';
  String? _categoryId;
  String? _subcategoryId;
  KnownCustomer? _known;
  bool _lookingUp = false;
  bool _saving = false;

  /// Takeaway: promised pickup in N minutes (null = as soon as possible).

  late final Stream<MenuData> _menu =
      widget.menuStream ??
      MenuRepository(FirestorePaths.activeCafeId).watchMenu();
  late final Stream<BusinessSettings> _settings =
      widget.settingsStream ?? BusinessSettingsRepository.instance.watch();
  BusinessSettings _bs = BusinessSettings.empty;
  StreamSubscription<BusinessSettings>? _bsSub;

  @override
  void initState() {
    super.initState();
    _bsSub = _settings.listen((s) {
      if (!mounted) return;
      setState(() {
        final first = identical(_bs, BusinessSettings.empty);
        _bs = s;
        if (first && widget.editing == null)
          cart.orderType = widget.initialOrderType ?? s.defaultOrderType;
      });
    });
    final e = widget.editing;
    if (e != null) {
      cart.loadFrom(e);
      final rawTable = e.tableNo;
      final rawName = e.customerName;
      final clean = rawName
          .replaceAll(r'$1', '')
          .replaceAll(RegExp(r'\(Table\s*\d+\)', caseSensitive: false), '')
          .trim();
      _table.text = rawTable.isNotEmpty
          ? rawTable
          : (rawName.toLowerCase().startsWith('table') ? rawName : '');
      _name.text = clean.toLowerCase().startsWith('table') ? '' : clean;
      _phone.text = e.customerPhone;
    } else if (widget.prefilledTable != null) {
      _table.text = int.tryParse(widget.prefilledTable!) != null
          ? 'Table ${widget.prefilledTable}'
          : widget.prefilledTable!;
    }
    if (widget.editing == null && widget.initialOrderType != null)
      cart.orderType = widget.initialOrderType!;
    cart.addListener(_onCart);
  }

  void _onCart() => setState(() {});

  @override
  void dispose() {
    _bsSub?.cancel();
    cart.removeListener(_onCart);
    for (final c in [_table, _name, _phone, _search]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------- actions

  Future<void> _tapItem(MenuItem item) async {
    if (item.variants.isEmpty || !item.isAvailable) return;
    final line = item.hasChoices
        ? await showItemPickerSheet(context, item)
        : CartLine.build(item, item.variants.first, const []);
    if (line == null || !mounted) return;
    HapticFeedback.selectionClick();
    cart.add(line);
  }

  /// Name we filled in automatically from a phone lookup (null = the name
  /// field holds nothing auto-filled, e.g. the user typed it).
  String? _autoName;
  int _lookupSeq = 0;

  /// True when the name field is empty or still shows our auto-filled name,
  /// i.e. it is safe to replace/clear it.
  bool get _nameIsAuto =>
      _name.text.trim().isEmpty ||
      (_autoName != null && _name.text.trim() == _autoName);

  void _setAutoName(String? name) {
    if (!_nameIsAuto) return; // never overwrite a name the user typed
    _name.text = name ?? '';
    _autoName = name;
  }

  Future<void> _lookup(String v) async {
    final digits = v.replaceAll(RegExp(r'\D'), '');
    final seq = ++_lookupSeq; // ignore results of older lookups
    if (digits.length != 10) {
      setState(() {
        _known = null;
        _lookingUp = false;
        _setAutoName(null);
      });
      cart.touch();
      return;
    }
    setState(() => _lookingUp = true);
    cart.touch();
    KnownCustomer? k;
    try {
      k = await (widget.customerLookup ?? OrderService.instance.lookupByPhone)(
        digits,
      );
    } catch (_) {
      k = null; // lookup is a convenience only
    }
    if (!mounted || seq != _lookupSeq) return;
    setState(() {
      _lookingUp = false;
      _known = k;
      // Found → show this customer's name; not found → clear the old one.
      _setAutoName(k?.name);
    });
    cart.touch();
  }

  Map<String, dynamic> _draft() {
    final b = cart.bill(gstEnabled: _bs.showGst, gstPercent: _bs.gstPercent);
    return {
      'customerName': _name.text.trim().isEmpty
          ? 'Walk-in Guest'
          : _name.text.trim(),
      'customerPhone': _phone.text.trim(),
      'tableNo': _table.text.trim(),
      'items': cart.lines.map((e) => Map<String, dynamic>.from(e)).toList(),
      'subtotal': b.subtotal,
      'totalPrice': b.total,
      'hasGst': _bs.showGst,
      'gstPercentage': _bs.gstPercent,
      'paymentStatus': widget.editing?.paymentStatus ?? 'pending',
      'billNo': ?widget.editing?.data['billNo'],
    };
  }

  Future<void> _printDraft() async {
    if (cart.isEmpty)
      return showError(context, tr('Add at least one item to print the bill.'));
    await printBill(
      context,
      order: _draft(),
      settings: _bs.receiptSettings,
      orderId: widget.editing?.id,
    );
  }

  Future<void> _addExtra() async {
    final item = await showCustomItemDialog(context);
    if (item == null || !mounted) return;
    cart.addCustom(item.toLine());
    showSuccess(context, '${item.name} added');
  }

  Future<void> _save() async {
    if (_saving) return;
    if (cart.isEmpty) return showError(context, tr('Add at least one item.'));
    setState(() => _saving = true);
    cart.touch();
    try {
      final isTakeaway = cart.orderType == 'Takeaway';
      final draft = _draft();
      final saved = await OrderService.instance.saveOrder(
        existing: widget.editing,
        tableNo: isTakeaway ? '' : _table.text,
        rawName: _name.text,
        rawPhone: _phone.text,
        orderType: cart.orderType,
        note: widget.editing?.specialRequest ?? '',
        cart: cart.lines,
        gstEnabled: _bs.showGst,
        gstPercent: _bs.gstPercent,
        createdByRole: AuthService.instance.currentUser?.role?.claim,
        assignToken: _bs.autoGenTokenNumber,
        assignBillNumber: _bs.autoGenBillNumber,
      );
      if (!mounted) return;
      final msg = widget.editing == null
          ? tr('Order sent to kitchen')
          : tr('Order updated');
      if (_sheetOpen) Navigator.of(context).pop();
      // New takeaway: show the token big so it can be told/printed for the customer.
      if (isTakeaway && widget.editing == null) {
        await _showTokenDialog(saved.token, {
          ...draft,
          'tableNo': '',
          'orderType': 'Takeaway',
          'tokenNo': ?saved.token,
          'billNo': ?saved.billNo,
        }, saved.id);
        if (!mounted) return;
      }
      if (widget.standalone) {
        Navigator.pop(context, true);
        showSuccess(context, msg);
        return;
      }
      showSuccess(context, msg);
      setState(() {
        cart.clear(orderType: _bs.defaultOrderType);
        for (final c in [_table, _name, _phone]) {
          c.clear();
        }
        _known = null;
        _autoName = null;
      });
      widget.onDone?.call();
    } catch (e) {
      if (mounted)
        showError(
          context,
          tr('Could not save the order. Please check your connection.'),
        );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        cart.touch();
      }
    }
  }

  Future<void> _showTokenDialog(
    int? token,
    Map<String, dynamic> order,
    String orderId,
  ) {
    return showDialog<void>(
      context: context,
      builder: (ctx) {
        final p = ctx.palette;
        return AlertDialog(
          icon: Icon(Icons.shopping_bag_outlined, color: p.primary, size: 32),
          title: Text(tr('Takeaway order placed'), textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                token == null ? tr('Bill') : tr('Token'),
                style: TextStyle(
                  color: p.inkSubtle,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                token == null ? displayBillNo(order, orderId) : '#$token',
                style: TextStyle(
                  fontSize: 64,
                  fontWeight: FontWeight.w800,
                  color: p.primary,
                  height: 1.1,
                  letterSpacing: -1,
                ),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            OutlinedButton.icon(
              onPressed: () => printBill(
                ctx,
                order: order,
                settings: _bs.receiptSettings,
                orderId: orderId,
              ),
              icon: const Icon(Icons.print_outlined, size: 18),
              label: Text(tr('Print token')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Done')),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmClear() async {
    if (cart.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Clear the cart?')),
        content: Text(tr('All items in this order will be removed.')),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Keep')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Clear')),
          ),
        ],
      ),
    );
    if (ok == true) cart.clear();
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final body = StreamBuilder<MenuData>(
      stream: _menu,
      builder: (context, snap) {
        if (snap.hasError)
          return ErrorState(message: tr('Could not load the menu.'));
        if (!snap.hasData) return LoadingState(label: tr('Loading menu…'));
        final menu = snap.data!;
        return LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (c.maxWidth >= 1180)
                    _CategoryRail(
                      menu: menu,
                      selected: _categoryId,
                      onSelect: _selectCategory,
                    ),
                  Expanded(
                    child: _menuArea(
                      menu,
                      wide: true,
                      showCategoryPills: c.maxWidth < 1180,
                    ),
                  ),
                  SizedBox(
                    width: c.maxWidth >= 1180 ? 400 : 360,
                    child: _cartPanel(),
                  ),
                ],
              );
            }
            return Column(
              children: [
                Expanded(
                  child: _menuArea(menu, wide: false, showCategoryPills: true),
                ),
                _MobileCartBar(
                  cart: cart,
                  total: cart
                      .bill(gstEnabled: _bs.showGst, gstPercent: _bs.gstPercent)
                      .total,
                  onOpen: _openCartSheet,
                ),
              ],
            );
          },
        );
      },
    );

    if (!widget.standalone) return body;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.editing == null
              ? tr('New order')
              : tr('Edit {0}', [widget.editing!.displayName]),
        ),
      ),
      body: body,
    );
  }

  void _selectCategory(String? id) => setState(() {
    _categoryId = id;
    _subcategoryId = null;
  });

  bool _sheetOpen = false;

  Future<void> _openCartSheet() async {
    _sheetOpen = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListenableBuilder(
        listenable: cart,
        builder: (ctx, _) => SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.92,
          child: _cartPanel(inSheet: true),
        ),
      ),
    );
    _sheetOpen = false;
  }

  // ------------------------------------------------------------ menu area

  Widget _menuArea(
    MenuData menu, {
    required bool wide,
    required bool showCategoryPills,
  }) {
    final p = context.palette;
    final pad = context.isMobile ? Space.lg : Space.xl;
    final subs = _categoryId == null
        ? const <MenuSubcategory>[]
        : menu.subcategoriesOf(_categoryId!);

    final items = menu.items.where((i) {
      if (_query.isNotEmpty) {
        return i.name.toLowerCase().contains(_query) ||
            i.description.toLowerCase().contains(_query);
      }
      if (_categoryId != null && i.categoryId != _categoryId) return false;
      if (_subcategoryId != null && i.subcategoryId != _subcategoryId)
        return false;
      return true;
    }).toList();

    // Group by category (and subcategory) for headings when browsing "All".
    final groups = <(String, List<MenuItem>)>[];
    if (_query.isEmpty && _subcategoryId == null) {
      for (final cat in menu.categories) {
        if (_categoryId != null && cat.id != _categoryId) continue;
        final direct = menu.itemsOf(cat.id, directOnly: true);
        if (direct.isNotEmpty)
          groups.add((_categoryId == null ? cat.name : '', direct));
        for (final s in menu.subcategoriesOf(cat.id)) {
          final si = menu.itemsOf(cat.id, subcategoryId: s.id);
          if (si.isNotEmpty)
            groups.add((
              _categoryId == null ? '${cat.name} · ${s.name}' : s.name,
              si,
            ));
        }
      }
    } else {
      groups.add(('', items));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: p.surface,
          padding: EdgeInsets.fromLTRB(pad, Space.md, pad, Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SearchField(
                controller: _search,
                hint: tr('Search menu'),
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
              ),
              if (showCategoryPills && _query.isEmpty) ...[
                const SizedBox(height: Space.md),
                FilterPills<String?>(
                  options: [
                    (null, tr('All')),
                    for (final c in menu.categories) (c.id, c.name),
                  ],
                  selected: _categoryId,
                  onSelected: _selectCategory,
                ),
              ],
              if (subs.isNotEmpty && _query.isEmpty) ...[
                const SizedBox(height: Space.sm),
                FilterPills<String?>(
                  options: [
                    (null, tr('All')),
                    for (final s in subs) (s.id, s.name),
                  ],
                  selected: _subcategoryId,
                  onSelected: (v) => setState(() => _subcategoryId = v),
                ),
              ],
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        Expanded(
          child: menu.items.isEmpty
              ? EmptyState(
                  icon: Icons.restaurant_menu,
                  title: tr('Menu is empty'),
                  message: tr('Add items from the Menu section.'),
                )
              : items.isEmpty
              ? EmptyState(
                  icon: Icons.search_off_rounded,
                  title: tr('No items found'),
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(pad, Space.lg, pad, Space.xxl),
                  children: [
                    for (final (title, list) in groups) ...[
                      if (title.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: Space.sm,
                            top: Space.xs,
                          ),
                          child: Text(
                            title.toUpperCase(),
                            style: context.text.labelMedium?.copyWith(
                              color: p.inkSubtle,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      if (wide)
                        ResponsiveGrid(
                          minTileWidth: 168,
                          spacing: Space.md,
                          children: [
                            for (final i in list)
                              _ItemCard(
                                item: i,
                                qty: cart.qtyOfItem(i.name),
                                onTap: () => _tapItem(i),
                              ),
                          ],
                        )
                      else
                        for (final i in list)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Space.sm),
                            child: _ItemRow(
                              item: i,
                              cart: cart,
                              onAdd: () => _tapItem(i),
                            ),
                          ),
                      const SizedBox(height: Space.lg),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ cart panel

  Widget _cartPanel({bool inSheet = false}) {
    final p = context.palette;
    final b = cart.bill(gstEnabled: _bs.showGst, gstPercent: _bs.gstPercent);
    final editing = widget.editing;

    return Material(
      color: p.surface,
      child: Container(
        decoration: inSheet
            ? null
            : BoxDecoration(
                border: Border(left: BorderSide(color: p.border)),
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.lg,
                  Space.lg,
                  Space.md,
                ),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          editing == null
                              ? tr('Current order')
                              : tr('Editing {0}', [editing.billNo]),
                          style: context.text.titleLarge,
                        ),
                      ),
                      if (!cart.isEmpty)
                        TextButton(
                          onPressed: _confirmClear,
                          style: TextButton.styleFrom(
                            foregroundColor: p.danger,
                          ),
                          child: Text(tr('Clear')),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.md),
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: 'Dine-In',
                        label: Text(tr('Dine-in')),
                        icon: Icon(Icons.table_restaurant_outlined, size: 18),
                      ),
                      ButtonSegment(
                        value: 'Takeaway',
                        label: Text(tr('Takeaway')),
                        icon: Icon(Icons.shopping_bag_outlined, size: 18),
                      ),
                    ],
                    selected: {
                      cart.orderType == 'Takeaway' ? 'Takeaway' : 'Dine-In',
                    },
                    onSelectionChanged: (s) => cart.setOrderType(s.first),
                    showSelectedIcon: false,
                  ),
                  const SizedBox(height: Space.md),
                  if (cart.orderType != 'Takeaway') ...[
                    TextField(
                      controller: _table,
                      decoration: InputDecoration(
                        labelText: tr('Table / counter'),
                        prefixIcon: Icon(
                          Icons.table_restaurant_outlined,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.md),
                  ],
                  Row(
                    crossAxisAlignment:
                        CrossAxisAlignment.start, // helper text under Mobile
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          onChanged: _lookup,
                          decoration: InputDecoration(
                            labelText: tr('Mobile'),
                            // Consent: say why the number is taken.
                            helperText: tr(
                              'Ask first · for the bill & WhatsApp only',
                            ),
                            prefixIcon: const Icon(
                              Icons.phone_outlined,
                              size: 20,
                            ),
                            suffixIcon: _lookingUp
                                ? const Padding(
                                    padding: EdgeInsets.all(14),
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: TextField(
                          key: const Key('pos-customer-name'),
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (v) {
                            if (v.trim() != _autoName) _autoName = null;
                          },
                          decoration: InputDecoration(
                            labelText: tr('Customer name'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_known != null) ...[
                    const SizedBox(height: Space.sm),
                    Container(
                      padding: const EdgeInsets.fromLTRB(
                        Space.md,
                        Space.sm,
                        Space.xs,
                        Space.sm,
                      ),
                      decoration: BoxDecoration(
                        color: p.successTint,
                        borderRadius: Radii.controlR,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_rounded,
                            size: 18,
                            color: p.success,
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text(
                              tr('Welcome back, {0}{1}', [
                                _known!.name,
                                _known!.lastVisit != null
                                    ? tr(' · last visit {0}', [
                                        Fmt.date(_known!.lastVisit),
                                      ])
                                    : '',
                              ]),
                              style: TextStyle(
                                color: p.success,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          if (_known!.lastItems.isNotEmpty)
                            TextButton(
                              onPressed: () {
                                cart.addAll(_known!.lastItems);
                                showSuccess(
                                  context,
                                  tr('Previous items added'),
                                );
                              },
                              child: Text(tr('Repeat')),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.lg),
                  if (cart.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: Space.xxl),
                      alignment: Alignment.center,
                      child: Column(
                        children: [
                          Icon(
                            Icons.shopping_cart_outlined,
                            size: 36,
                            color: p.borderStrong,
                          ),
                          const SizedBox(height: Space.sm),
                          Text(
                            tr('No items yet'),
                            style: TextStyle(
                              color: p.inkSubtle,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            tr('Tap a menu item to add it'),
                            style: TextStyle(color: p.inkSubtle, fontSize: 12),
                          ),
                        ],
                      ),
                    )
                  else
                    for (var i = 0; i < cart.lines.length; i++) _cartLine(i),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('pos-add-extra'),
                      onPressed: _addExtra,
                      icon: const Icon(
                        Icons.add_shopping_cart_outlined,
                        size: 18,
                      ),
                      label: Text(tr('Extra item (not on menu)')),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(
                color: p.surfaceAlt,
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _totalRow(tr('Subtotal'), Fmt.money(b.subtotal)),
                    if (b.gstEnabled)
                      _totalRow(
                        tr('GST {0}%', [formatPrice(b.gstPercent)]),
                        '₹${b.gst.toStringAsFixed(2)}',
                      ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          tr('Total'),
                          style: context.text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        MoneyText(
                          b.total,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.md),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: cart.isEmpty ? null : _printDraft,
                            icon: const Icon(Icons.print_outlined, size: 18),
                            label: Text(tr('Print bill')),
                          ),
                        ),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 48,
                            child: FilledButton(
                              onPressed: cart.isEmpty || _saving ? null : _save,
                              child: _saving
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      editing == null
                                          ? tr('Send to kitchen')
                                          : tr('Update order'),
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _totalRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Text(label, style: TextStyle(color: context.palette.inkMuted)),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: context.palette.inkMuted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  Future<void> _editItemNote(int i) async {
    if (i < 0 || i >= cart.lines.length) return;
    final ctrl = TextEditingController(
      text: (cart.lines[i]['note'] ?? '').toString(),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Note')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: tr('e.g. less spicy, Jain, no onion'),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null) cart.setNote(i, result);
  }

  Widget _cartLine(int i) {
    final p = context.palette;
    final l = cart.lines[i];
    final qty = ((l['qty'] ?? 1) as num).toInt();
    final price = ((l['price'] ?? 0) as num).toDouble();
    final size = (l['size'] ?? 'Standard').toString();
    final note = (l['note'] ?? '').toString().trim();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l['name'].toString(),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  [
                    if (size != 'Standard') size,
                    tr('₹{0} each', [formatPrice(price)]),
                    if (l['custom'] == true)
                      'extra'
                    else if (l['isDone'] == true)
                      'sent',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: p.inkSubtle),
                ),
                if (note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      tr('Note: {0}', [note]),
                      style: TextStyle(
                        fontSize: 12,
                        color: p.warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Note'),
            visualDensity: VisualDensity.compact,
            onPressed: () => _editItemNote(i),
            icon: Icon(
              note.isEmpty ? Icons.note_add_outlined : Icons.sticky_note_2,
              size: 20,
              color: note.isEmpty ? p.inkSubtle : p.warning,
            ),
          ),
          QuantityStepper(qty: qty, onChanged: (q) => cart.setQty(i, q)),
          SizedBox(
            width: 72,
            child: Text(
              Fmt.money(price * qty),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================

class _CategoryRail extends StatelessWidget {
  const _CategoryRail({
    required this.menu,
    required this.selected,
    required this.onSelect,
  });
  final MenuData menu;
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget tile(String? id, String label, int count) {
      final sel = id == selected;
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: sel ? p.primaryTint : Colors.transparent,
          borderRadius: Radii.controlR,
          child: InkWell(
            borderRadius: Radii.controlR,
            onTap: () => onSelect(id),
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: Space.md),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                        color: sel ? p.primaryHover : p.inkMuted,
                      ),
                    ),
                  ),
                  Text(
                    '$count',
                    style: TextStyle(
                      color: sel ? p.primaryHover : p.inkSubtle,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 200,
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(right: BorderSide(color: p.border)),
      ),
      child: ListView(
        padding: const EdgeInsets.all(Space.md),
        children: [
          tile(null, tr('All items'), menu.items.length),
          for (final c in menu.categories)
            tile(c.id, c.name, menu.itemsOf(c.id).length),
        ],
      ),
    );
  }
}

/// Grid card (tablet/desktop).
class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item, required this.qty, required this.onTap});
  final MenuItem item;
  final int qty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final off = !item.isAvailable;
    return Material(
      color: off ? p.surfaceAlt : p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: Radii.cardR,
        side: BorderSide(
          color: qty > 0 ? p.primary : p.border,
          width: qty > 0 ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: off ? null : onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 92,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _ItemImage(item: item),
                  if (off)
                    Container(
                      color: p.surface.withValues(alpha: 0.7),
                      alignment: Alignment.center,
                      child: StatusChip(tr('Sold out')),
                    ),
                  if (qty > 0)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 26),
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: p.primary,
                          borderRadius: BorderRadius.circular(Radii.pill),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$qty',
                          style: TextStyle(
                            color: p.onPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.md,
                10,
                Space.md,
                Space.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: off ? p.inkSubtle : p.ink,
                          ),
                        ),
                      ),
                      _Flags(item: item),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _priceLine(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.inkSubtle),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// List row (phones) with a direct stepper for single-size items.
class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.cart, required this.onAdd});
  final MenuItem item;
  final PosCart cart;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final off = !item.isAvailable;
    final simpleIdx = item.hasChoices ? -1 : cart.indexOfSimple(item);
    final qty = cart.qtyOfItem(item.name);

    Widget action;
    if (off) {
      action = StatusChip(tr('Sold out'));
    } else if (simpleIdx >= 0) {
      action = QuantityStepper(
        qty: ((cart.lines[simpleIdx]['qty'] ?? 1) as num).toInt(),
        filled: true,
        onChanged: (q) => cart.setQty(simpleIdx, q),
      );
    } else {
      action = SizedBox(
        height: kTouch,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: p.primaryHover,
            backgroundColor: p.primaryTint,
            side: BorderSide(color: p.primary),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          onPressed: onAdd,
          child: Text(qty > 0 ? tr('Add · {0}', [qty]) : tr('Add')),
        ),
      );
    }

    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: Radii.cardR,
        side: BorderSide(color: qty > 0 ? p.primary : p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: off ? null : onAdd,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 60,
                  height: 60,
                  child: _ItemImage(item: item),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: off ? p.inkSubtle : p.ink,
                            ),
                          ),
                        ),
                        _Flags(item: item),
                      ],
                    ),
                    if (item.description.isNotEmpty)
                      Text(
                        item.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.inkSubtle),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      item.priceSummary,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              action,
            ],
          ),
        ),
      ),
    );
  }
}

String _priceLine(MenuItem i) {
  if (i.variants.length <= 1) return i.priceSummary;
  return i.variants
      .map((v) => '${v.label} ₹${formatPrice(v.price)}')
      .join(' · ');
}

class _ItemImage extends StatelessWidget {
  const _ItemImage({required this.item});
  final MenuItem item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final placeholder = Container(
      color: p.primaryTint,
      alignment: Alignment.center,
      child: Text(
        item.name.isEmpty ? '?' : item.name.characters.first.toUpperCase(),
        style: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          color: p.primary.withValues(alpha: 0.55),
        ),
      ),
    );
    if (item.imageUrl == null) return placeholder;
    return Image.network(
      item.imageUrl!,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

class _Flags extends StatelessWidget {
  const _Flags({required this.item});
  final MenuItem item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (item.isJain)
          Container(
            margin: const EdgeInsets.only(left: 4),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: p.infoTint,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              'J',
              style: TextStyle(
                color: p.info,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        if (item.spicyLevel > 0)
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < item.spicyLevel; i++)
                  Icon(
                    Icons.local_fire_department_rounded,
                    size: 14,
                    color: p.danger,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MobileCartBar extends StatelessWidget {
  const _MobileCartBar({
    required this.cart,
    required this.total,
    required this.onOpen,
  });
  final PosCart cart;
  final double total;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.sm,
        Space.lg,
        Space.md,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: FilledButton(
            onPressed: onOpen,
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: Radii.cardR),
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            ),
            child: Row(
              children: [
                Container(
                  constraints: const BoxConstraints(minWidth: 28),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: p.onPrimary,
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${cart.itemCount}',
                    style: TextStyle(
                      color: p.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    cart.isEmpty ? tr('Order details') : tr('View order'),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                MoneyText(
                  total,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
