import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../tr.dart';
import '../l10n_ext.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../energy_state.dart';
import '../theme.dart';
import 'app_nav.dart';
import 'responsive.dart';
import 'widgets/function_screen_header.dart';
import 'widgets/glass_card.dart';
import 'widgets/luxe_backdrop.dart';

class EnergyScreen extends ConsumerWidget {
  const EnergyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(configProvider);
    final snap = ref.watch(energyStateProvider);
    final enabled = cfg.maybeWhen(
      data: (c) => c.energyEnabled,
      orElse: () => snap.enabled,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LuxeBackdrop(
        child: Column(
          children: [
            FunctionScreenHeader(
              onBack: () => appBack(context),
              title: context.l10n.energyTitle,
              subtitle: tr(context, 'Live'),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  context.hPad,
                  8,
                  context.hPad,
                  28,
                ),
                children: [
                  if (!enabled)
                    const _Note(
                      'Energie staat uit. De installateur zet dit aan onder '
                      'Technische configuratie → Energie.',
                    )
                  else ...[
                    if (snap.stale)
                      _Note(
                        snap.hasAnyValue
                            ? 'Geen KNX-verbinding. Dit zijn de laatste waarden.'
                            : 'Geen KNX-verbinding.',
                      ),
                    if (!snap.stale && !snap.hasAnyValue)
                      const _Note(
                        'Wachten op de KNX-bus. Een ontbrekend telegram blijft '
                        'leeg en wordt niet als 0 W getoond.',
                      ),
                    if (snap.gridPowerW != null ||
                        snap.solarPowerW != null ||
                        snap.batteryPowerW != null ||
                        snap.batterySoc != null ||
                        snap.housePowerW != null)
                      _PowerBlock(snap: snap),
                    if (snap.hasToday) ...[
                      const SizedBox(height: 22),
                      _SectionLabel(context.l10n.energyToday),
                      if (snap.todayImportPartial ||
                          snap.todayExportPartial ||
                          snap.todaySolarPartial ||
                          snap.todayGasPartial)
                        const _Note(
                          'Sinds de eerste meting vandaag, niet sinds middernacht.',
                        ),
                      _TodayWrap(snap: snap),
                    ],
                    if (snap.hasPrices) ...[
                      const SizedBox(height: 22),
                      const _SectionLabel('Prijzen'),
                      if (snap.priceStale)
                        const _Note(
                          'EnergyZero reageert niet. Dit is de laatste prijslijn. '
                          'De bedragen zijn niet op nul gezet.',
                        ),
                      _PriceWrap(snap: snap),
                      if (snap.priceHours.length >= 2) ...[
                        const SizedBox(height: 12),
                        _PriceChart(hours: snap.priceHours),
                      ],
                    ],
                    if (snap.importEnergyKwh != null ||
                        snap.exportEnergyKwh != null ||
                        snap.solarEnergyKwh != null ||
                        snap.gasM3 != null) ...[
                      const SizedBox(height: 22),
                      const _SectionLabel('Standen'),
                      const SizedBox(height: 6),
                      Text(
                        tr(
                          context,
                          snap.hasToday
                              ? 'Tellerstand. Het verbruik sinds middernacht staat hierboven.'
                              : 'Tellerstand, nog niet het verbruik van vandaag.',
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          color: LuxeColors.inkFaint,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _MeterWrap(snap: snap),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PowerBlock extends StatelessWidget {
  const _PowerBlock({required this.snap});
  final EnergySnapshot snap;

  @override
  Widget build(BuildContext context) {
    final waitingForRest =
        snap.housePowerW == null &&
        (snap.gridPowerW != null ||
            snap.solarPowerW != null ||
            snap.batteryPowerW != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricWrap(
          children: [
            if (snap.gridPowerW != null)
              _Metric(
                icon: Icons.electrical_services_outlined,
                label: 'Net',
                value: formatPower(snap.gridPowerW!),
                caption: _gridCaption(context, snap.gridPowerW!),
              ),
            _Metric(
              icon: Icons.home_outlined,
              label: 'Woning',
              value: snap.housePowerW == null
                  ? '—'
                  : formatPower(snap.housePowerW!),
              caption: snap.housePowerW == null
                  ? 'wacht op meting'
                  : 'verbruik',
            ),
            if (snap.solarPowerW != null)
              _Metric(
                icon: Icons.solar_power_outlined,
                label: 'PV',
                value: formatPower(snap.solarPowerW!),
                caption: 'productie',
              ),
            if (snap.batteryPowerW != null || snap.batterySoc != null)
              _Metric(
                icon: Icons.battery_charging_full_outlined,
                label: 'Accu',
                value: snap.batteryPowerW == null
                    ? (snap.batterySoc == null ? '—' : formatSoc(snap.batterySoc!))
                    : formatPower(snap.batteryPowerW!),
                caption: _batteryCaption(context, snap),
              ),
          ],
        ),
        if (waitingForRest) ...[
          const SizedBox(height: 8),
          Text(
            tr(
              context,
              'Woningverbruik wacht tot elk gekoppeld vermogen binnen is.',
            ),
            style: TextStyle(fontSize: 13, color: LuxeColors.inkFaint),
          ),
        ],
      ],
    );
  }
}

String _gridCaption(BuildContext context, double watts) {
  if (watts.abs() < 30) return tr(context, 'in balans');
  return tr(context, watts < 0 ? 'teruglevering' : 'afname');
}

String _batteryCaption(BuildContext context, EnergySnapshot snap) {
  final parts = <String>[];
  final power = snap.batteryPowerW;
  if (power != null) {
    if (power.abs() < 30) {
      parts.add(tr(context, 'stil'));
    } else {
      parts.add(tr(context, power < 0 ? 'laden' : 'ontladen'));
    }
  }
  if (snap.batterySoc != null) parts.add(formatSoc(snap.batterySoc!));
  return parts.isEmpty ? tr(context, 'accu') : parts.join(' · ');
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        tr(context, text).toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 0.9,
          fontWeight: FontWeight.w600,
          color: LuxeColors.inkSoft,
        ),
      ),
    );
  }
}

String _todayCaption(
  BuildContext context, {
  required bool estimated,
  required bool partial,
}) {
  if (estimated) return tr(context, 'schatting uit vermogen');
  if (partial) return tr(context, 'sinds eerste meting');
  return tr(context, 'sinds middernacht');
}

class _TodayWrap extends StatelessWidget {
  const _TodayWrap({required this.snap});
  final EnergySnapshot snap;

  @override
  Widget build(BuildContext context) {
    return _MetricWrap(
      children: [
        if (snap.todayImportKwh != null)
          _Metric(
            icon: Icons.south_west_outlined,
            label: 'Afname',
            value: formatKwh(snap.todayImportKwh!),
            caption: _todayCaption(
              context,
              estimated: snap.todayImportEstimated,
              partial: snap.todayImportPartial,
            ),
          ),
        if (snap.todayExportKwh != null)
          _Metric(
            icon: Icons.north_east_outlined,
            label: 'Teruglevering',
            value: formatKwh(snap.todayExportKwh!),
            caption: _todayCaption(
              context,
              estimated: snap.todayExportEstimated,
              partial: snap.todayExportPartial,
            ),
          ),
        if (snap.todaySolarKwh != null)
          _Metric(
            icon: Icons.solar_power_outlined,
            label: 'PV',
            value: formatKwh(snap.todaySolarKwh!),
            caption: _todayCaption(
              context,
              estimated: snap.todaySolarEstimated,
              partial: snap.todaySolarPartial,
            ),
          ),
        if (snap.todayGasM3 != null)
          _Metric(
            icon: Icons.local_fire_department_outlined,
            label: 'Gas',
            value: formatGas(snap.todayGasM3!),
            caption: _todayCaption(
              context,
              estimated: false,
              partial: snap.todayGasPartial,
            ),
          ),
      ],
    );
  }
}

class _PriceWrap extends StatelessWidget {
  const _PriceWrap({required this.snap});
  final EnergySnapshot snap;

  @override
  Widget build(BuildContext context) {
    final open = _openHour(snap);
    return _MetricWrap(
      children: [
        if (snap.importPriceEurPerKwh != null)
          _Metric(
            icon: Icons.payments_outlined,
            label: 'Afnameprijs',
            value: formatUnitPrice(snap.importPriceEurPerKwh!, 'kWh'),
            caption: 'dit uur',
          ),
        if (snap.exportPriceEurPerKwh != null)
          _Metric(
            icon: Icons.currency_exchange_outlined,
            label: 'Terugleverprijs',
            value: formatUnitPrice(snap.exportPriceEurPerKwh!, 'kWh'),
            caption: 'eigen tarief',
          ),
        if (snap.gasPriceEurPerM3 != null)
          _Metric(
            icon: Icons.local_fire_department_outlined,
            label: 'Gasprijs',
            value: formatUnitPrice(snap.gasPriceEurPerM3!, 'm³'),
            caption: 'dit uur',
          ),
        if (snap.tempoEurPerHour != null)
          _Metric(
            icon: Icons.speed_outlined,
            label: 'Tempo',
            value: formatEur(snap.tempoEurPerHour!.abs()),
            caption: snap.tempoEurPerHour! < 0 ? 'per uur terug' : 'per uur',
          ),
        if (snap.todayCostEur != null)
          _Metric(
            icon: Icons.receipt_long_outlined,
            label: 'Stroomkosten',
            value: formatEur(snap.todayCostEur!),
            caption: 'afgeronde uren',
          ),
        if (snap.todayFeedInEur != null)
          _Metric(
            icon: Icons.savings_outlined,
            label: 'Teruglevering',
            value: formatEur(snap.todayFeedInEur!),
            caption: 'afgeronde uren',
          ),
        if (snap.todayNetEur != null)
          _Metric(
            icon: Icons.account_balance_outlined,
            label: 'Netto stroom',
            value: formatEur(snap.todayNetEur!),
            caption: 'kosten min teruglevering',
          ),
        if (snap.todayGasCostEur != null)
          _Metric(
            icon: Icons.local_fire_department_outlined,
            label: 'Gaskosten',
            value: formatEur(snap.todayGasCostEur!),
            caption: 'afgeronde uren',
          ),
        if (open != null)
          _Metric(
            icon: Icons.timelapse_outlined,
            label: 'Dit uur',
            value: formatEur(open),
            caption: 'schatting, nog niet af',
          ),
      ],
    );
  }
}

double? _openHour(EnergySnapshot snap) {
  var sum = 0.0;
  var any = false;
  for (final part in [
    snap.openHourImportEur,
    if (snap.openHourFeedInEur != null) -snap.openHourFeedInEur!,
    snap.openHourGasEur,
  ]) {
    if (part == null) continue;
    sum += part;
    any = true;
  }
  if (!any || sum.abs() < 0.005) return null;
  return sum;
}

class _PriceChart extends StatelessWidget {
  const _PriceChart({required this.hours});
  final List<EnergyPriceHour> hours;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final spots = <FlSpot>[];
    for (final hour in hours) {
      final start = DateTime.fromMillisecondsSinceEpoch(hour.fromMs);
      if (start.year != today.year ||
          start.month != today.month ||
          start.day != today.day) {
        continue;
      }
      final price = hour.importEur;
      if (price == null) continue;
      spots.add(FlSpot(start.hour.toDouble(), price));
    }
    if (spots.length < 2) return const SizedBox.shrink();
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
      child: SizedBox(
        height: 160,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: 23,
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles:
                  const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 6,
                  getTitlesWidget: (value, meta) => Text(
                    '${value.toInt()}u',
                    style: TextStyle(fontSize: 11, color: LuxeColors.inkFaint),
                  ),
                ),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                color: LuxeColors.brass,
                barWidth: 2,
                dotData: const FlDotData(show: false),
                isCurved: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MeterWrap extends StatelessWidget {
  const _MeterWrap({required this.snap});
  final EnergySnapshot snap;

  @override
  Widget build(BuildContext context) {
    return _MetricWrap(
      children: [
        if (snap.importEnergyKwh != null)
          _Metric(
            icon: Icons.south_west_outlined,
            label: 'Afname',
            value: formatKwh(snap.importEnergyKwh!),
            caption: 'stand',
          ),
        if (snap.exportEnergyKwh != null)
          _Metric(
            icon: Icons.north_east_outlined,
            label: 'Teruglevering',
            value: formatKwh(snap.exportEnergyKwh!),
            caption: 'stand',
          ),
        if (snap.solarEnergyKwh != null)
          _Metric(
            icon: Icons.solar_power_outlined,
            label: 'PV',
            value: formatKwh(snap.solarEnergyKwh!),
            caption: 'stand',
          ),
        if (snap.gasM3 != null)
          _Metric(
            icon: Icons.local_fire_department_outlined,
            label: 'Gas',
            value: formatGas(snap.gasM3!),
            caption: 'stand',
          ),
      ],
    );
  }
}

class _MetricWrap extends StatelessWidget {
  const _MetricWrap({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final wide = !context.isPhone;
    if (!wide) {
      return Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            children[i],
          ],
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final w = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children) SizedBox(width: w, child: child),
          ],
        );
      },
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    required this.caption,
  });

  final IconData icon;
  final String label;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          Icon(icon, color: LuxeColors.brass, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, label).toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.7,
                    fontWeight: FontWeight.w600,
                    color: LuxeColors.inkSoft,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: LuxeColors.ink,
                    height: 1.15,
                  ),
                ),
                Text(
                  tr(context, caption),
                  style: TextStyle(fontSize: 13, color: LuxeColors.inkFaint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Text(
        tr(context, text),
        style: TextStyle(fontSize: 14, height: 1.35, color: LuxeColors.inkSoft),
      ),
    );
  }
}
