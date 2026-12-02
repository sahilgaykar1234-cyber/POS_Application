import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/business_day.dart';
import '../../core/widgets/day_change.dart';
import '../../core/widgets/ui.dart';
import '../orders/bill.dart';
import '../orders/customer_edit_sheet.dart';
import '../orders/discount_sheet.dart';
import '../orders/order_details_sheet.dart';
import '../orders/order_model.dart';
import '../orders/order_service.dart';
import '../orders/void_bill_dialog.dart';
import '../pos/pos_screen.dart';
import '../receipt/bill_view.dart';
import '../receipt/receipt_actions.dart';
import '../settings/business_settings.dart';
import 'sales_stats.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Manager's "Today" dashboard. Everything is for the signed-in cafe only.
class ManagerHomeScreen extends StatefulWidget {
  const ManagerHomeScreen({super.key, required this.onNewOrder, required this.onOpenTables, this.onOpenOrders, this.ordersStream, this.settingsStream, this.marketing});

  /// Grow › Today's marketing card (shown under the day's numbers).
  final Widget? marketing;
  final VoidCallback? onOpenOrders;
  final Stream<List<PosOrder>>? ordersStream;
  final Stream<BusinessSettings>? settingsStream;
  final VoidCallback onNewOrder;
  final VoidCallback onOpenTables;

  @override
  State<ManagerHomeScreen> createState() => _ManagerHomeScreenState();
}

class _ManagerHomeScreenState extends State<ManagerHomeScreen> {
  late final _orders = widget.ordersStream ?? OrderService.instance.watchLive();
  late final _settings = widget.settingsStream ?? BusinessSettingsRepository.instance.watch();

  static List<String> get _weekdays => [tr('Monday'), tr('Tuesday'), tr('Wednesday'), tr('Thursday'), tr('Friday'), tr('Saturday'), tr('Sunday')];

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<BusinessSettings>(
      stream: _settings,
      builder: (context, setSnap) => StreamBuilder<List<PosOrder>>(
        stream: _orders,
        builder: (context, snap) {
          if (snap.hasError) return const ErrorState();
          if (!snap.hasData) return LoadingState(label: tr('Loading today…'));
          // "Today" moves on at the business-day end even with no new order.
          return DayChangeRebuilder(builder: (context) => _build(context, snap.data!, setSnap.data ?? BusinessSettings.empty));
        },
      ),
    );
  }

  Widget _build(BuildContext context, List<PosOrder> all, BusinessSettings settings) {
    final p = context.palette;
    final now = DateTime.now();
    // Business day: a night that runs past midnight is one day.
    final today = BusinessDay.dateOf(now);
    final todayOrders = todaysOrders(all, now);
    // Same business day last week, up to the same time.
    final (lwFrom, _) = BusinessDay.range(DateTime(today.year, today.month, today.day - 7), today);
    final lastWeek = SalesStats.between(all, lwFrom, now.subtract(const Duration(days: 7)));
    final s = SalesStats.of(todayOrders);
    final lw = SalesStats.of(lastWeek);
    final month = MonthSummary.of(all, now);

    String? vsLastWeek;
    if (lw.sales > 0) {
      final pct = ((s.sales - lw.sales) / lw.sales * 100).round();
      vsLastWeek = tr('{0} {1}% vs last {2}', [pct >= 0 ? '▲' : '▼', pct.abs(), _weekdays[today.weekday - 1]]);
    }

    // Cancelled bills are hidden here (they show in Orders › Cancelled).
    final recent = todayOrders.where((o) => !o.isCancelled).toList()..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));

    return PageBody(
      children: [
        PageHeader(
          title: settings.shopName.isEmpty ? tr('Today') : settings.shopName,
          subtitle: '${_weekdays[today.weekday - 1]}, ${Fmt.date(today)}',
          // No Tables / New order here: both are in the bottom navigation
          // (a new order starts by tapping a free table).
          actions: const [],
        ),
        ResponsiveGrid(
          minTileWidth: 170,
          equalHeights: true,
          fill: true,
          children: [
            StatCard(label: tr('Today\'s sales'), value: Fmt.money(s.sales), icon: Icons.trending_up_rounded, highlight: true, caption: vsLastWeek ?? tr('Paid bills')),
            StatCard(label: tr('Orders'), value: '${s.orders}', icon: Icons.receipt_long_outlined, caption: tr('Avg bill {0}', [Fmt.money(s.averageBill.round())]), color: p.info),
            StatCard(label: tr('Running'), value: '${s.running}', icon: Icons.local_fire_department_outlined, color: p.warning, caption: tr('Tables & takeaway now')),
            StatCard(label: tr('Completed'), value: '${s.completed}', icon: Icons.check_circle_outline, color: p.success, caption: tr('Bills closed')),
            StatCard(
              label: tr('Unpaid'),
              value: '${s.unpaid}',
              icon: Icons.hourglass_bottom_rounded,
              color: s.unpaid > 0 ? p.danger : p.success,
              caption: s.unpaid > 0 ? tr('Payment due') : tr('All settled'),
            ),
            StatCard(label: tr('Cancelled'), value: '${s.cancelled}', icon: Icons.cancel_outlined, color: p.inkSubtle, caption: tr('Today')),
          ],
        ),
        const SizedBox(height: Space.lg),
        if (widget.marketing != null) widget.marketing!,
        _twoUp(
          context,
          SectionCard(
            title: tr('Sales by hour'),
            subtitle: tr('Paid bills today'),
            icon: Icons.bar_chart_rounded,
            child: SizedBox(height: 220, child: _HourlyChart(values: s.byHour, now: now)),
          ),
          SectionCard(
            title: tr('Payment split'),
            icon: Icons.donut_large_rounded,
            child: _PaymentSplit(byMethod: s.byMethod),
          ),
          flexA: 2,
        ),
        _MonthCard(m: month, now: now),
        _twoUp(
          context,
          SectionCard(
            title: tr('Best sellers today'),
            icon: Icons.emoji_events_outlined,
            child: s.topItems.isEmpty
                ? Padding(padding: const EdgeInsets.symmetric(vertical: Space.lg), child: Text(tr('No items sold yet.'), style: TextStyle(color: p.inkSubtle)))
                : Column(children: [for (var i = 0; i < s.topItems.length; i++) _BestSeller(rank: i + 1, name: s.topItems[i].$1, qty: s.topItems[i].$2, max: s.topItems.first.$2)]),
          ),
          SectionCard(
            title: tr('Last 7 days'),
            subtitle: tr('Paid sales per day'),
            icon: Icons.show_chart_rounded,
            child: SizedBox(height: 200, child: _WeekChart(points: SalesStats.dailySales(all, now: now))),
          ),
        ),
        SectionCard(
          title: tr('Recent bills'),
          icon: Icons.receipt_outlined,
          padding: const EdgeInsets.fromLTRB(Space.lg + 4, Space.lg + 4, Space.lg + 4, Space.sm),
          child: recent.isEmpty
              ? Padding(padding: const EdgeInsets.symmetric(vertical: Space.lg), child: Text(tr('No orders yet today.'), style: TextStyle(color: p.inkSubtle)))
              : Column(
                  children: [
                    // Every order of the current business day.
                    for (var i = 0; i < recent.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: p.border),
                      _RecentBill(
                        order: recent[i],
                        onTap: recent[i].isActive
                            ? () => showOrderDetailsSheet(context, recent[i], settings, canDelete: true)
                            : () => showBill(context, order: recent[i].data, orderId: recent[i].id, settings: settings.receiptSettings),
                        onPrint: () => printSavedBill(context, order: recent[i].data, orderId: recent[i].id, settings: settings.receiptSettings),
                        onWhatsApp: () => shareSavedBillOnWhatsApp(context, order: recent[i].data, orderId: recent[i].id, settings: settings.receiptSettings),
                        // A cancelled bill is final: no edit, no second cancel.
                        onEdit: recent[i].isCancelled ? null : () => _edit(recent[i]),
                        onCustomer: recent[i].isCancelled ? null : () => showEditCustomerSheet(context, recent[i]),
                        onDiscount: recent[i].isCancelled ? null : () => showDiscountSheet(context, recent[i]),
                        onDelete: recent[i].isCancelled ? null : () => _delete(recent[i]),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  void _edit(PosOrder o) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => PosScreen(editing: o, standalone: true)));
  }

  /// Bills are cancelled with a reason, never deleted.
  Future<void> _delete(PosOrder o) => showVoidBillDialog(context, o);

  Widget _twoUp(BuildContext context, Widget a, Widget b, {int flexA = 1}) {
    if (!context.isDesktop) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, b]);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: flexA, child: a),
          const SizedBox(width: Space.lg),
          Expanded(child: b),
        ],
      ),
    );
  }
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.m, required this.now});
  final MonthSummary m;
  final DateTime now;

  static List<String> get _months => [tr('January'), tr('February'), tr('March'), tr('April'), tr('May'), tr('June'), tr('July'), tr('August'), tr('September'), tr('October'), tr('November'), tr('December')];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final prevMonth = _months[(now.month + 10) % 12];
    final empty = m.orders == 0;

    final kpis = ResponsiveGrid(
      minTileWidth: 150,
      spacing: Space.md,
      maxColumns: 2,
      equalHeights: true,
      children: [
        _Kpi(label: tr('Sales (paid)'), value: Fmt.money(m.sales), color: p.success, change: m.salesChangePct),
        _Kpi(label: tr('Orders'), value: '${m.orders}', color: p.info, change: m.ordersChangePct),
        _Kpi(label: tr('Average bill'), value: Fmt.money(m.averageBill.round()), color: p.ink, note: tr('{0} paid bill{1}', [m.paidBills, m.paidBills == 1 ? '' : 's'])),
        _Kpi(
          label: tr('Best day'),
          value: m.bestDay == null ? '—' : Fmt.money(m.bestDaySales.round()),
          color: p.primary,
          note: m.bestDay == null ? tr('No paid bills yet') : '${m.bestDay!.day} ${_months[m.bestDay!.month - 1].substring(0, 3)}',
        ),
      ],
    );

    final chart = empty
        ? Container(
            height: 200,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: Radii.cardR),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.insights_outlined, size: 32, color: p.inkSubtle),
              const SizedBox(height: Space.sm),
              Text(tr('No sales this month yet'), style: TextStyle(fontWeight: FontWeight.w600, color: p.inkMuted)),
              Text(tr('Daily sales will appear here as bills are paid.'), style: TextStyle(fontSize: 12, color: p.inkSubtle)),
            ]),
          )
        : SizedBox(height: 200, child: _MonthChart(daily: m.daily, today: BusinessDay.dateOf(now).day));

    return SectionCard(
      title: tr('This month'),
      subtitle: tr('{0} 1–{1} · compared with the same days of {2}', [_months[now.month - 1], now.day, prevMonth]),
      icon: Icons.calendar_month_outlined,
      child: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 760) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [kpis, const SizedBox(height: Space.lg), chart]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 380, child: kpis),
          const SizedBox(width: Space.xl),
          Expanded(child: chart),
        ]);
      }),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, required this.color, this.change, this.note});
  final String label;
  final String value;
  final Color color;
  final int? change;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final up = (change ?? 0) >= 0;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: Radii.controlR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: p.inkSubtle, fontSize: 12, fontWeight: FontWeight.w500)),
          const SizedBox(height: 4),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 2),
          if (change != null)
            Text(tr('{0} {1}% vs last month', [up ? '▲' : '▼', change!.abs()]),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: up ? p.success : p.danger))
          else
            Text(note ?? tr('No data last month'), style: TextStyle(fontSize: 12, color: p.inkSubtle)),
        ],
      ),
    );
  }
}

class _MonthChart extends StatelessWidget {
  const _MonthChart({required this.daily, required this.today});
  final List<double> daily;
  final int today;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final maxY = daily.fold<double>(0, (m, v) => v > m ? v : m);
    final step = daily.length > 20 ? 5 : (daily.length > 10 ? 2 : 1);
    return BarChart(
      BarChartData(
        maxY: maxY <= 0 ? 100 : maxY * 1.15,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: maxY <= 0 ? 25 : maxY / 3,
          getDrawingHorizontalLine: (_) => FlLine(color: p.border, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              getTitlesWidget: (v, meta) => v == meta.max
                  ? const SizedBox.shrink()
                  : Text(Fmt.money(v.round()), style: TextStyle(fontSize: 11, color: p.inkSubtle)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              getTitlesWidget: (v, meta) {
                final d = v.toInt();
                if (d != today && (d % step != 0 || today - d < step) && !(d == 1 && step > 1)) return const SizedBox.shrink();
                return Padding(padding: const EdgeInsets.only(top: 4), child: Text('$d', style: TextStyle(fontSize: 11, color: p.inkSubtle)));
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => p.ink,
            getTooltipItem: (g, _, r, _) =>
                BarTooltipItem(tr('Day {0}\n{1}', [g.x, Fmt.money(r.toY.round())]), TextStyle(color: p.surface, fontWeight: FontWeight.w700)),
          ),
        ),
        barGroups: [
          for (var i = 0; i < daily.length; i++)
            BarChartGroupData(x: i + 1, barRods: [
              BarChartRodData(
                toY: daily[i],
                width: daily.length > 20 ? 8 : 14,
                color: i + 1 == today ? p.primary : p.primary.withValues(alpha: 0.45),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
              ),
            ]),
        ],
      ),
    );
  }
}

class _BestSeller extends StatelessWidget {
  const _BestSeller({required this.rank, required this.name, required this.qty, required this.max});
  final int rank;
  final String name;
  final int qty;
  final int max;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(width: 24, child: Text('$rank', style: TextStyle(fontWeight: FontWeight.w800, color: p.inkSubtle))),
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500))),
              Text('$qty sold', style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: LinearProgressIndicator(value: max == 0 ? 0 : qty / max, minHeight: 6, color: p.primary, backgroundColor: p.surfaceAlt),
          ),
        ],
      ),
    );
  }
}

class _HourlyChart extends StatelessWidget {
  const _HourlyChart({required this.values, required this.now});
  final List<double> values;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Hours in business-day order (e.g. 5 AM … 11 PM, 12 AM … 4 AM), from
    // the first hour with sales (or 10 AM) to the current hour.
    final first = BusinessDay.cutoffMinutes ~/ 60;
    int pos(int h) => (h - first) % 24;
    final order = [for (var i = 0; i < 24; i++) (first + i) % 24];
    final firstSale = order.indexWhere((h) => values[h] > 0);
    final start = firstSale >= 0 && firstSale < pos(10) ? firstSale : (firstSale < 0 ? pos(10) : firstSale.clamp(0, pos(10)));
    final end = pos(now.hour) >= start ? pos(now.hour) : 23;
    final hours = [for (var i = start; i <= end; i++) order[i]];
    final maxY = hours.fold<double>(0, (m, h) => values[h] > m ? values[h] : m);

    return BarChart(
      BarChartData(
        maxY: maxY <= 0 ? 100 : maxY * 1.15,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: maxY <= 0 ? 25 : maxY / 3,
          getDrawingHorizontalLine: (_) => FlLine(color: p.border, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              getTitlesWidget: (v, meta) => v == meta.max
                  ? const SizedBox.shrink()
                  : Text(Fmt.money(v.round()), style: TextStyle(fontSize: 11, color: p.inkSubtle)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              getTitlesWidget: (v, meta) {
                final h = v.toInt();
                if (hours.length > 8 && h % 2 == 1) return const SizedBox.shrink();
                final label = h == 0 ? '12a' : (h < 12 ? '${h}a' : (h == 12 ? '12p' : '${h - 12}p'));
                return Padding(padding: const EdgeInsets.only(top: 4), child: Text(label, style: TextStyle(fontSize: 11, color: p.inkSubtle)));
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => p.ink,
            getTooltipItem: (g, _, r, _) => BarTooltipItem(Fmt.money(r.toY.round()), TextStyle(color: p.surface, fontWeight: FontWeight.w700)),
          ),
        ),
        barGroups: [
          for (final h in hours)
            BarChartGroupData(x: h, barRods: [
              BarChartRodData(
                toY: values[h],
                width: hours.length > 12 ? 10 : 18,
                color: h == now.hour ? p.primary : p.primary.withValues(alpha: 0.45),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              ),
            ]),
        ],
      ),
    );
  }
}

class _WeekChart extends StatelessWidget {
  const _WeekChart({required this.points});
  final List<(DateTime, double)> points;

  static List<String> get _d => [tr('Mon'), tr('Tue'), tr('Wed'), tr('Thu'), tr('Fri'), tr('Sat'), tr('Sun')];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final maxY = points.fold<double>(0, (m, e) => e.$2 > m ? e.$2 : m);
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: maxY <= 0 ? 100 : maxY * 1.2,
        gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: p.border, strokeWidth: 1)),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: 1,
              getTitlesWidget: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= points.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_d[points[i].$1.weekday - 1], style: TextStyle(fontSize: 11, color: p.inkSubtle)),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => p.ink,
            getTooltipItems: (spots) => [
              for (final s in spots) LineTooltipItem(Fmt.money(s.y.round()), TextStyle(color: p.surface, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].$2)],
            isCurved: true,
            preventCurveOverShooting: true,
            color: p.primary,
            barWidth: 3,
            dotData: FlDotData(
              getDotPainter: (_, _, _, _) => FlDotCirclePainter(radius: 3.5, color: p.surface, strokeColor: p.primary, strokeWidth: 2),
            ),
            belowBarData: BarAreaData(show: true, color: p.primary.withValues(alpha: 0.08)),
          ),
        ],
      ),
    );
  }
}

class _PaymentSplit extends StatelessWidget {
  const _PaymentSplit({required this.byMethod});
  final Map<PaymentMethod, double> byMethod;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final total = byMethod.values.fold<double>(0, (s, v) => s + v);
    final colors = {PaymentMethod.cash: p.success, PaymentMethod.upi: p.primary, PaymentMethod.card: p.info};
    return Column(
      children: [
        SizedBox(
          height: 150,
          child: total <= 0
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.payments_outlined, size: 30, color: p.inkSubtle),
                    const SizedBox(height: Space.sm),
                    Text(tr('No payments yet today'), style: TextStyle(color: p.inkMuted, fontWeight: FontWeight.w600)),
                    Text(tr('Cash, UPI and card split shows here.'), style: TextStyle(color: p.inkSubtle, fontSize: 12)),
                  ]),
                )
              : PieChart(PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 44,
                  sections: [
                    for (final m in PaymentMethod.values)
                      if (byMethod[m]! > 0) PieChartSectionData(value: byMethod[m], color: colors[m], radius: 22, showTitle: false),
                  ],
                )),
        ),
        const SizedBox(height: Space.md),
        for (final m in PaymentMethod.values)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: colors[m], shape: BoxShape.circle)),
                const SizedBox(width: Space.sm),
                Text(tr(m.label)),
                const Spacer(),
                Text(Fmt.money(byMethod[m]!), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              ],
            ),
          ),
      ],
    );
  }
}

/// One bill in "Recent bills": header + every item with qty, size and price.
class _RecentBill extends StatelessWidget {
  const _RecentBill({
    required this.order,
    this.onTap,
    this.onPrint,
    this.onWhatsApp,
    this.onEdit,
    this.onCustomer,
    this.onDiscount,
    this.onDelete,
  });
  final PosOrder order;
  final VoidCallback? onTap;
  final VoidCallback? onPrint;
  final VoidCallback? onWhatsApp;

  /// Edit menu: the items, the customer, the discount.
  final VoidCallback? onEdit;
  final VoidCallback? onCustomer;
  final VoidCallback? onDiscount;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final o = order;
    final time = Fmt.dateTime(o.createdAt).split(', ').last;
    final count = o.items.fold<int>(0, (n, it) => n + ((it['qty'] ?? 1) as num).toInt());

    final title = Text(o.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15));
    final meta = Text('${o.billNo} · $time · ${o.paymentLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.inkSubtle, fontSize: 12));
    final items = Text.rich(
      TextSpan(children: [
        TextSpan(text: '$count item${count == 1 ? '' : 's'}  ', style: TextStyle(color: p.inkSubtle, fontWeight: FontWeight.w600)),
        TextSpan(text: itemsSummary(o.items)),
      ]),
      style: TextStyle(color: p.inkMuted, fontSize: 13, height: 1.35),
    );
    final chip = StatusChip(o.isActive ? o.statusLabel : (o.isPaid ? tr('Paid') : o.statusLabel));
    final total = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        MoneyText(o.totalPrice, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        if (o.gstAmount > 0) Text(tr('incl. GST'), style: TextStyle(color: p.inkSubtle, fontSize: 11)),
      ],
    );
    final actions = Row(mainAxisSize: MainAxisSize.min, children: [
      if (onPrint != null)
        IconButton(
          key: Key('recent-print-${o.id}'),
          tooltip: tr('Print receipt'),
          visualDensity: VisualDensity.compact,
          onPressed: onPrint,
          icon: Icon(Icons.print_outlined, size: 19, color: p.inkMuted),
        ),
      if (onWhatsApp != null)
        IconButton(
          key: Key('recent-whatsapp-${o.id}'),
          tooltip: tr('Share on WhatsApp'),
          visualDensity: VisualDensity.compact,
          onPressed: onWhatsApp,
          icon: const Icon(Icons.chat_outlined, size: 19, color: Color(0xFF128C4A)),
        ),
      if (onEdit != null)
        PopupMenuButton<String>(
          key: Key('recent-edit-${o.id}'),
          tooltip: tr('Edit bill'),
          icon: Icon(Icons.edit_outlined, size: 19, color: p.inkMuted),
          style: IconButton.styleFrom(visualDensity: VisualDensity.compact),
          onSelected: (v) => switch (v) {
            'customer' => onCustomer?.call(),
            'discount' => onDiscount?.call(),
            _ => onEdit?.call(),
          },
          itemBuilder: (_) => [
            if (onCustomer != null)
              PopupMenuItem(
                value: 'customer',
                child: ListTile(leading: const Icon(Icons.person_outline_rounded), title: Text(tr('Customer details'))),
              ),
            if (onDiscount != null)
              PopupMenuItem(
                value: 'discount',
                child: ListTile(
                  leading: const Icon(Icons.local_offer_outlined),
                  title: Text(o.discount > 0 ? tr('Edit discount') : tr('Add discount')),
                ),
              ),
            PopupMenuItem(
              value: 'items',
              child: ListTile(leading: const Icon(Icons.edit_outlined), title: Text(tr('Edit items'))),
            ),
          ],
        ),
      if (onDelete != null)
        IconButton(
          key: Key('recent-delete-${o.id}'),
          tooltip: tr('Cancel bill'),
          visualDensity: VisualDensity.compact,
          onPressed: onDelete,
          icon: Icon(Icons.cancel_outlined, size: 19, color: p.danger),
        ),
    ]);

    return InkWell(
      onTap: onTap,
      borderRadius: Radii.controlR,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: LayoutBuilder(builder: (context, c) {
          if (c.maxWidth >= 640) {
            // One line per bill: who | what | status | amount | actions
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(width: 200, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, const SizedBox(height: 2), meta])),
                const SizedBox(width: Space.lg),
                Expanded(child: items),
                const SizedBox(width: Space.lg),
                SizedBox(width: 96, child: Align(alignment: Alignment.centerRight, child: chip)),
                SizedBox(width: 110, child: total),
                const SizedBox(width: Space.sm),
                actions,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, const SizedBox(height: 2), meta])),
                const SizedBox(width: Space.sm),
                total,
              ]),
              const SizedBox(height: 6),
              items,
              const SizedBox(height: 2),
              Row(children: [chip, const Spacer(), actions]),
            ],
          );
        }),
      ),
    );
  }
}
