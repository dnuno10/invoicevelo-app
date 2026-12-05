import 'dart:math' as math;

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/features/customers/application/customers_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/expenses/application/expenses_controller.dart';
import 'package:invoicevelo/features/incomes/application/incomes_controller.dart';
import 'package:invoicevelo/features/products/application/products_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class AnalyticsPage extends ConsumerStatefulWidget {
  AnalyticsPage({super.key});

  @override
  ConsumerState<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends ConsumerState<AnalyticsPage> {
  _ProjectionRangeOption _selectedProjection = projectionRangeOptions.last;

  @override
  Widget build(BuildContext context) {
    final incomes =
        ref.watch(incomesControllerProvider).value ?? const <Income>[];
    final expenses =
        ref.watch(expensesControllerProvider).value ?? const <Expense>[];
    final estimates =
        ref.watch(estimatesControllerProvider).value ?? const <SalesDocument>[];
    final details =
        ref.watch(estimateLinesControllerProvider).value ??
        const <DocumentLine>[];
    final customers = {
      for (final item
          in (ref.watch(customersControllerProvider).value ??
              const <Customer>[]))
        item.id: item,
    };
    final categories = {
      for (final item
          in (ref.watch(expenseCategoriesControllerProvider).value ??
              const <ExpenseCategory>[]))
        item.id: item,
    };
    final products = {
      for (final item
          in (ref.watch(productsControllerProvider).value ?? const <Product>[]))
        item.id: item,
    };
    final recurringItems =
        ref.watch(recurringExpensesControllerProvider).value ??
        const <RecurringExpense>[];
    final linkedIncomeByExpense = _incomeByLinkedExpense(incomes);
    final linkedExpenseTotal = expenses.fold<double>(
      0,
      (sum, item) =>
          sum + (linkedIncomeByExpense.containsKey(item.id) ? item.amount : 0),
    );
    final linkedIncomeTotal = linkedIncomeByExpense.values.fold<double>(
      0,
      (sum, value) => sum + value,
    );
    final linkedDelta = linkedIncomeTotal - linkedExpenseTotal;
    final linkedCoverage = linkedExpenseTotal == 0
        ? 0.0
        : linkedIncomeTotal / linkedExpenseTotal;

    final currentMonths = _buildHistoricalMonths(
      incomes: incomes,
      expenses: expenses,
      estimates: estimates,
      details: details,
      customers: customers,
      categories: categories,
      products: products,
      months: 6,
    );
    final weeklyRows = _buildWeeklyRows(
      incomes: incomes,
      expenses: expenses,
      estimates: estimates,
      details: details,
      products: products,
      weeks: 8,
    );
    final forecastMonths = _buildForecastMonths(
      currentMonths: currentMonths,
      recurringItems: recurringItems,
      horizon: 12,
    );
    final forecastWeeks = _buildForecastWeeks(
      currentWeeks: weeklyRows,
      recurringItems: recurringItems,
      horizon: 2,
    );
    final projectionRows = _selectedProjection.isWeekly
        ? forecastWeeks.take(_selectedProjection.periodCount).toList()
        : forecastMonths.take(_selectedProjection.periodCount).toList();
    final totalForecastIncomes = projectionRows.fold<double>(
      0,
      (sum, item) => sum + item.incomes,
    );
    final totalForecastExpenses = projectionRows.fold<double>(
      0,
      (sum, item) => sum + item.expenses,
    );
    final totalForecastFree = projectionRows.fold<double>(
      0,
      (sum, item) => sum + item.moneyFree,
    );
    final recentCoverage = currentMonths.isEmpty
        ? 0.0
        : currentMonths.last.coverageRatio;
    final burnMultiple = currentMonths.isEmpty
        ? 0.0
        : currentMonths.last.burnMultiple;
    final annualRunRate = currentMonths.isEmpty
        ? 0.0
        : currentMonths.map((item) => item.incomes).reduce((a, b) => a + b) /
              currentMonths.length *
              12;
    final averageFreeCash = currentMonths.isEmpty
        ? 0.0
        : currentMonths
                  .map((item) => item.flowCashbox)
                  .reduce((a, b) => a + b) /
              currentMonths.length;
    final scenarioBase = projectionRows.isEmpty
        ? 0.0
        : totalForecastFree / projectionRows.length;
    final scenarioConservative = scenarioBase * 0.88;
    final scenarioExpansion = scenarioBase * 1.12;

    return SingleChildScrollView(
      child: Column(
        children: [
          PageHeader(
            title: 'Analytics',
            subtitle:
                'Advanced view: free cash flow, coverage, burn multiple and projections.',
          ),
          SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 1180;
              if (stacked) {
                return Column(
                  children: [
                    _WeeklyPulseCard(rows: weeklyRows),
                    SizedBox(height: 12),
                    _MonthlyBarCard(rows: currentMonths),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _WeeklyPulseCard(rows: weeklyRows)),
                  SizedBox(width: 12),
                  Expanded(child: _MonthlyBarCard(rows: currentMonths)),
                ],
              );
            },
          ),
          SizedBox(height: 12),
          SectionCard(
            title: 'Key indicators',
            child: _AnalyticsSummaryStrip(
              items: [
                _AnalyticsSummaryItem(
                  title: 'Operating coverage',
                  value: '${recentCoverage.toStringAsFixed(2)}x',
                  subtitle: 'Income vs. expenses, last month',
                  accent: AppColors.primary,
                ),
                _AnalyticsSummaryItem(
                  title: 'Burn multiple',
                  value: burnMultiple.isFinite
                      ? '${burnMultiple.toStringAsFixed(2)}x'
                      : '0.00x',
                  subtitle: 'Expenses / confirmed profit',
                  accent: AppColors.accent,
                ),
                _AnalyticsSummaryItem(
                  title: 'Annual run rate',
                  value: formatMoney(annualRunRate),
                  subtitle: 'Annualized monthly average',
                  accent: AppColors.success,
                ),
                _AnalyticsSummaryItem(
                  title: 'Average free cash flow',
                  value: formatMoney(averageFreeCash),
                  subtitle: 'Collected income minus monthly expenses',
                  accent: AppColors.warning,
                ),
              ],
            ),
          ),
          SizedBox(height: 12),
          SectionCard(
            title: 'Linked expense impact',
            child: _AnalyticsSummaryStrip(
              items: [
                _AnalyticsSummaryItem(
                  title: 'Attributed income',
                  value: formatMoney(linkedIncomeTotal),
                  subtitle: 'Income linked to a specific expense',
                  accent: AppColors.primary,
                ),
                _AnalyticsSummaryItem(
                  title: 'Net difference',
                  value: formatMoney(linkedDelta),
                  subtitle: 'Linked income minus related expense',
                  accent: linkedDelta >= 0
                      ? AppColors.success
                      : AppColors.error,
                ),
                _AnalyticsSummaryItem(
                  title: 'Linked coverage',
                  value: '${linkedCoverage.toStringAsFixed(2)}x',
                  subtitle: 'Linked income / linked expense',
                  accent: AppColors.accent,
                ),
              ],
            ),
          ),
          SizedBox(height: 12),
          _ProjectionCard(
            rows: projectionRows,
            totalIncomes: totalForecastIncomes,
            totalExpenses: totalForecastExpenses,
            totalFree: totalForecastFree,
            selectedProjection: _selectedProjection,
            onProjectionChanged: (value) {
              setState(() => _selectedProjection = value);
            },
          ),
          SizedBox(height: 12),
          SectionCard(
            title: 'Scenarios and interpretation',
            child: _AnalyticsSummaryStrip(
              items: [
                _AnalyticsSummaryItem(
                  title: 'Conservative scenario',
                  value: formatMoney(scenarioConservative),
                  subtitle: '12% lower average free cash',
                  accent: AppColors.warning,
                ),
                _AnalyticsSummaryItem(
                  title: 'Base scenario',
                  value: formatMoney(scenarioBase),
                  subtitle: 'Expected monthly average',
                  accent: AppColors.primary,
                ),
                _AnalyticsSummaryItem(
                  title: 'Expansion scenario',
                  value: formatMoney(scenarioExpansion),
                  subtitle: '12% higher average free cash',
                  accent: AppColors.success,
                ),
              ],
            ),
          ),
          SizedBox(height: 12),
          _ResultsBreakdownList(
            rows: [...currentMonths, ...projectionRows],
            selectedProjection: _selectedProjection,
            onProjectionChanged: (value) {
              setState(() => _selectedProjection = value);
            },
          ),
        ],
      ),
    );
  }
}

class _AnalyticsSummaryItem {
  _AnalyticsSummaryItem({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.accent,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color accent;
}

class _AnalyticsSummaryStrip extends StatelessWidget {
  _AnalyticsSummaryStrip({required this.items});

  final List<_AnalyticsSummaryItem> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 900;
        if (stacked) {
          return Column(
            children: [
              for (var index = 0; index < items.length; index++) ...[
                _AnalyticsSummaryEntry(item: items[index]),
                if (index != items.length - 1)
                  Divider(height: 24, color: AppColors.border),
              ],
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < items.length; index++) ...[
              Expanded(child: _AnalyticsSummaryEntry(item: items[index])),
              if (index != items.length - 1)
                Container(
                  width: 1,
                  height: 74,
                  margin: EdgeInsets.symmetric(horizontal: 16),
                  color: AppColors.border,
                ),
            ],
          ],
        );
      },
    );
  }
}

class _AnalyticsSummaryEntry extends StatelessWidget {
  _AnalyticsSummaryEntry({required this.item});

  final _AnalyticsSummaryItem item;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          trText(item.title),
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: 8),
        Text(
          item.value,
          style: TextStyle(
            color: item.accent,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
        SizedBox(height: 6),
        Text(
          trText(item.subtitle),
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

class _WeeklyPulseCard extends StatelessWidget {
  _WeeklyPulseCard({required this.rows});

  final List<_AnalyticsRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return SectionCard(
        title: 'Weekly pulse',
        trailing: _AnalyticsLegend(
          items: [
            ('Expenses', AppColors.accent),
            ('Confirmed profit', AppColors.primary),
            ('Free cash', AppColors.success),
          ],
        ),
        child: InlineEmptyMessage(),
      );
    }

    final maxY = rows.isEmpty
        ? 10.0
        : rows
                  .expand(
                    (row) => [row.expenses, row.profitConfirmed, row.moneyFree],
                  )
                  .reduce(math.max) *
              1.18;

    return SectionCard(
      title: 'Weekly pulse',
      trailing: _AnalyticsLegend(
        items: [
          ('Expenses', AppColors.accent),
          ('Confirmed profit', AppColors.primary),
          ('Free cash', AppColors.success),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Compares weekly spending with profit from accepted estimates to show how much cash is really free.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.45,
            ),
          ),
          SizedBox(height: 16),
          SizedBox(
            height: 300,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: maxY <= 0 ? 10 : maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: AppColors.border,
                    strokeWidth: 1,
                    dashArray: [3, 5],
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 56,
                      getTitlesWidget: (value, meta) =>
                          hideOffGridAxisLabel(value, meta)
                          ? const SizedBox.shrink()
                          : Text(
                              formatMoneyAxis(value),
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, _) {
                        final index = value.toInt();
                        if (index < 0 || index >= rows.length) {
                          return SizedBox.shrink();
                        }
                        return Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text(
                            rows[index].label,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  _analyticsLine(
                    rows: rows,
                    selector: (row) => row.expenses,
                    color: AppColors.accent,
                    fillOpacity: 0.02,
                  ),
                  _analyticsLine(
                    rows: rows,
                    selector: (row) => row.profitConfirmed,
                    color: AppColors.primary,
                    fillOpacity: 0.08,
                  ),
                  _analyticsLine(
                    rows: rows,
                    selector: (row) => row.moneyFree,
                    color: AppColors.success,
                    fillOpacity: 0.04,
                  ),
                ],
                lineTouchData: LineTouchData(
                  handleBuiltInTouches: true,
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => AppColors.ink,
                    getTooltipItems: (spots) => spots
                        .map(
                          (spot) => LineTooltipItem(
                            formatMoney(spot.y),
                            TextStyle(
                              color: AppColors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyBarCard extends StatelessWidget {
  _MonthlyBarCard({required this.rows});

  final List<_AnalyticsRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return SectionCard(
        title: 'Monthly close',
        trailing: _AnalyticsLegend(
          items: [
            ('Income', AppColors.primary),
            ('Expenses', AppColors.accent),
            ('Cash flow', AppColors.success),
          ],
        ),
        child: InlineEmptyMessage(),
      );
    }

    final maxY = rows.isEmpty
        ? 10.0
        : rows
                  .expand((row) => [row.incomes, row.expenses, row.flowCashbox])
                  .reduce(math.max) *
              1.18;

    return SectionCard(
      title: 'Monthly close',
      trailing: _AnalyticsLegend(
        items: [
          ('Income', AppColors.primary),
          ('Expenses', AppColors.accent),
          ('Cash flow', AppColors.success),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Monthly view: money in, money out and what was left.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.45,
            ),
          ),
          SizedBox(height: 16),
          SizedBox(
            height: 300,
            child: BarChart(
              BarChartData(
                maxY: maxY <= 0 ? 10 : maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: AppColors.border,
                    strokeWidth: 1,
                    dashArray: [3, 5],
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 56,
                      getTitlesWidget: (value, meta) =>
                          hideOffGridAxisLabel(value, meta)
                          ? const SizedBox.shrink()
                          : Text(
                              formatMoneyAxis(value),
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, _) {
                        final index = value.toInt();
                        if (index < 0 || index >= rows.length) {
                          return SizedBox.shrink();
                        }
                        return Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text(
                            rows[index].label,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: rows
                    .asMap()
                    .entries
                    .map(
                      (entry) => BarChartGroupData(
                        x: entry.key,
                        barsSpace: 6,
                        barRods: [
                          _barRod(entry.value.incomes, AppColors.primary),
                          _barRod(entry.value.expenses, AppColors.accent),
                          _barRod(entry.value.flowCashbox, AppColors.success),
                        ],
                      ),
                    )
                    .toList(),
                barTouchData: BarTouchData(
                  enabled: true,
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => AppColors.ink,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final labels = ['Income', 'Expenses', 'Flow'];
                      return BarTooltipItem(
                        '${labels[rodIndex]} ${formatMoney(rod.toY)}',
                        TextStyle(
                          color: AppColors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectionCard extends StatelessWidget {
  _ProjectionCard({
    required this.rows,
    required this.totalIncomes,
    required this.totalExpenses,
    required this.totalFree,
    required this.selectedProjection,
    required this.onProjectionChanged,
  });

  final List<_AnalyticsRow> rows;
  final double totalIncomes;
  final double totalExpenses;
  final double totalFree;
  final _ProjectionRangeOption selectedProjection;
  final ValueChanged<_ProjectionRangeOption> onProjectionChanged;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return SectionCard(
        title: 'Operating projection',
        trailing: SizedBox(
          width: 170,
          child: _ProjectionRangeDropdown(
            value: selectedProjection,
            onChanged: onProjectionChanged,
          ),
        ),
        child: InlineEmptyMessage(),
      );
    }

    final maxY = rows.isEmpty
        ? 10.0
        : rows
                  .expand(
                    (row) => [
                      row.incomes,
                      row.expenses,
                      math.max(0, row.moneyFree),
                    ],
                  )
                  .reduce(math.max) *
              1.18;

    return SectionCard(
      title: 'Operating projection',
      trailing: SizedBox(
        width: 170,
        child: _ProjectionRangeDropdown(
          value: selectedProjection,
          onChanged: onProjectionChanged,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AnalyticsSummaryStrip(
            items: [
              _AnalyticsSummaryItem(
                title: 'Projected income',
                value: formatMoney(totalIncomes),
                subtitle: 'Total over the selected horizon',
                accent: AppColors.primary,
              ),
              _AnalyticsSummaryItem(
                title: 'Projected expenses',
                value: formatMoney(totalExpenses),
                subtitle: 'Expected operating base',
                accent: AppColors.accent,
              ),
              _AnalyticsSummaryItem(
                title: 'Projected free cash',
                value: formatMoney(totalFree),
                subtitle: 'Projected net result',
                accent: totalFree >= 0 ? AppColors.success : AppColors.error,
              ),
            ],
          ),
          SizedBox(height: 16),
          SizedBox(
            height: 320,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: maxY <= 0 ? 10 : maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: AppColors.border,
                    strokeWidth: 1,
                    dashArray: [3, 5],
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 56,
                      getTitlesWidget: (value, meta) =>
                          hideOffGridAxisLabel(value, meta)
                          ? const SizedBox.shrink()
                          : Text(
                              formatMoneyAxis(value),
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, _) {
                        final index = value.toInt();
                        if (index < 0 || index >= rows.length) {
                          return SizedBox.shrink();
                        }
                        if (!shouldShowChartLabel(
                          index,
                          rows.length,
                          maxLabels: 6,
                        )) {
                          return SizedBox.shrink();
                        }
                        return Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text(
                            rows[index].label,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  _analyticsLine(
                    rows: rows,
                    selector: (row) => row.incomes,
                    color: AppColors.primary,
                    fillOpacity: 0.06,
                  ),
                  _analyticsLine(
                    rows: rows,
                    selector: (row) => row.expenses,
                    color: AppColors.accent,
                  ),
                  _analyticsLine(
                    rows: rows,
                    selector: (row) => math.max(0, row.moneyFree),
                    color: AppColors.success,
                    fillOpacity: 0.04,
                  ),
                ],
                lineTouchData: LineTouchData(
                  handleBuiltInTouches: true,
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => AppColors.ink,
                    getTooltipItems: (spots) => spots
                        .map(
                          (spot) => LineTooltipItem(
                            formatMoney(spot.y),
                            TextStyle(
                              color: AppColors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnalyticsLegend extends StatelessWidget {
  _AnalyticsLegend({required this.items});

  final List<(String, Color)> items;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      children: items
          .map(
            (item) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: item.$2,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    trText(item.$1),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          )
          .toList(),
    );
  }
}

class _ProjectionRangeDropdown extends StatelessWidget {
  _ProjectionRangeDropdown({required this.value, required this.onChanged});

  final _ProjectionRangeOption value;
  final ValueChanged<_ProjectionRangeOption> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<_ProjectionRangeOption>(
      initialValue: value,
      isExpanded: true,
      menuMaxHeight: 320,
      borderRadius: appMenuBorderRadius,
      dropdownColor: AppColors.muted,
      elevation: 0,
      icon: appDropdownIcon,
      style: appDropdownTextStyle,
      decoration: appDropdownDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      ),
      items: projectionRangeOptions
          .map(
            (option) => DropdownMenuItem(
              value: option,
              child: Text(
                trText(option.label),
                overflow: TextOverflow.ellipsis,
                style: appDropdownTextStyle,
              ),
            ),
          )
          .toList(),
      onChanged: (next) {
        if (next == null) return;
        onChanged(next);
      },
    );
  }
}

class _ResultsBreakdownList extends StatelessWidget {
  _ResultsBreakdownList({
    required this.rows,
    required this.selectedProjection,
    required this.onProjectionChanged,
  });

  final List<_AnalyticsRow> rows;
  final _ProjectionRangeOption selectedProjection;
  final ValueChanged<_ProjectionRangeOption> onProjectionChanged;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return SectionCard(
        title: 'Results table',
        trailing: SizedBox(
          width: 170,
          child: _ProjectionRangeDropdown(
            value: selectedProjection,
            onChanged: onProjectionChanged,
          ),
        ),
        child: InlineEmptyMessage(),
      );
    }

    return SectionCard(
      title: 'Results table',
      trailing: SizedBox(
        width: 170,
        child: _ProjectionRangeDropdown(
          value: selectedProjection,
          onChanged: onProjectionChanged,
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    trText('Period'),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    trText('Income'),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    trText('Expenses'),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    trText('Free cash'),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 8),
          ...rows.map(
            (row) => Padding(
              padding: EdgeInsets.only(bottom: 2),
              child: _ResultsExpansionRow(row: row),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultsExpansionRow extends StatelessWidget {
  _ResultsExpansionRow({required this.row});

  final _AnalyticsRow row;

  @override
  Widget build(BuildContext context) {
    final periodType = row.isProjected
        ? trText('Projection')
        : trText('Actual');

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: ExpansionTile(
          tilePadding: EdgeInsets.symmetric(horizontal: 0, vertical: 6),
          childrenPadding: EdgeInsets.fromLTRB(8, 0, 8, 14),
          iconColor: AppColors.textSecondary,
          collapsedIconColor: AppColors.textSecondary,
          leading: Icon(
            row.isProjected
                ? Icons.auto_graph_rounded
                : Icons.calendar_month_rounded,
            color: row.isProjected
                ? AppColors.primary
                : AppColors.textSecondary,
            size: 20,
          ),
          title: Row(
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trText(row.label),
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      periodType,
                      style: TextStyle(
                        color: row.isProjected
                            ? AppColors.primary
                            : AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Text(
                  formatMoney(row.incomes),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  formatMoney(row.expenses),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  formatMoney(row.moneyFree),
                  style: TextStyle(
                    color: row.moneyFree >= 0
                        ? AppColors.success
                        : AppColors.error,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          subtitle: Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '$periodType • ${row.sections.length} sections',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          children: [_PeriodBreakdownBody(row: row)],
        ),
      ),
    );
  }
}

class _PeriodBreakdownBody extends StatelessWidget {
  _PeriodBreakdownBody({required this.row});

  final _AnalyticsRow row;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PeriodMetricsStrip(row: row),
        if (row.sections.isNotEmpty) SizedBox(height: 14),
        if (row.sections.isNotEmpty)
          Column(
            children: [
              for (var index = 0; index < row.sections.length; index++) ...[
                _BreakdownSectionCard(
                  section: row.sections[index],
                  isLast: index == row.sections.length - 1,
                ),
              ],
            ],
          ),
      ],
    );
  }
}

class _PeriodMetricsStrip extends StatelessWidget {
  _PeriodMetricsStrip({required this.row});

  final _AnalyticsRow row;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _PeriodMetricLine(
          label: trText('Income'),
          value: formatMoney(row.incomes),
          color: AppColors.primary,
        ),
        _PeriodMetricLine(
          label: trText('Expenses'),
          value: formatMoney(row.expenses),
          color: AppColors.accent,
        ),
        _PeriodMetricLine(
          label: trText('Confirmed profit'),
          value: formatMoney(row.profitConfirmed),
          color: AppColors.success,
        ),
        _PeriodMetricLine(
          label: trText('Free cash'),
          value: formatMoney(row.moneyFree),
          color: row.moneyFree >= 0 ? AppColors.success : AppColors.error,
        ),
        _PeriodMetricLine(
          label: trText('Coverage'),
          value: '${row.coverageRatio.toStringAsFixed(2)}x',
          color: AppColors.textSecondary,
        ),
      ],
    );
  }
}

class _PeriodMetricLine extends StatelessWidget {
  _PeriodMetricLine({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
          children: [
            TextSpan(text: '${trText(label)}: '),
            TextSpan(
              text: value,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BreakdownSectionCard extends StatelessWidget {
  _BreakdownSectionCard({required this.section, required this.isLast});

  final _AnalyticsSection section;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final tone = section.total >= 0 ? AppColors.success : AppColors.error;

    return Container(
      padding: EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: isLast
              ? BorderSide.none
              : BorderSide(color: AppColors.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  trText(section.title),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              SizedBox(width: 12),
              Text(
                formatMoney(section.total),
                style: TextStyle(
                  color: tone,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          SizedBox(height: 4),
          Text(
            '${section.items.length} entries',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
          if (section.items.isNotEmpty) SizedBox(height: 12),
          for (var index = 0; index < section.items.length; index++)
            _BreakdownSectionItemTile(
              item: section.items[index],
              isLast: index == section.items.length - 1,
              highlighted: index.isEven,
            ),
        ],
      ),
    );
  }
}

class _BreakdownSectionItemTile extends StatelessWidget {
  _BreakdownSectionItemTile({
    required this.item,
    required this.isLast,
    required this.highlighted,
  });

  final _AnalyticsSectionItem item;
  final bool isLast;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final positive = item.amount >= 0;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.hover : Colors.transparent,
        border: Border(
          bottom: isLast
              ? BorderSide.none
              : BorderSide(color: AppColors.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  trText(item.label),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              SizedBox(width: 12),
              Text(
                formatMoney(item.amount),
                style: TextStyle(
                  color: positive ? AppColors.success : AppColors.error,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          if (item.subtitle.isNotEmpty) ...[
            SizedBox(height: 4),
            Text(
              trText(item.subtitle),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

LineChartBarData _analyticsLine({
  required List<_AnalyticsRow> rows,
  required double Function(_AnalyticsRow row) selector,
  required Color color,
  double fillOpacity = 0,
}) {
  return LineChartBarData(
    spots: List.generate(
      rows.length,
      (index) => FlSpot(index.toDouble(), selector(rows[index])),
    ),
    isCurved: false,
    color: color,
    barWidth: 2,
    dotData: FlDotData(show: false),
    belowBarData: BarAreaData(
      show: fillOpacity > 0,
      color: color.withValues(alpha: fillOpacity),
    ),
  );
}

BarChartRodData _barRod(double value, Color color) {
  return BarChartRodData(
    toY: value,
    color: color,
    width: 12,
    borderRadius: BorderRadius.circular(5),
  );
}

List<_AnalyticsRow> _buildHistoricalMonths({
  required List<Income> incomes,
  required List<Expense> expenses,
  required List<SalesDocument> estimates,
  required List<DocumentLine> details,
  required Map<String, Customer> customers,
  required Map<String, ExpenseCategory> categories,
  required Map<String, Product> products,
  required int months,
}) {
  final now = DateTime.now();
  final monthKeys = List.generate(
    months,
    (index) => DateTime(now.year, now.month - (months - 1 - index)),
  );
  final estimateUtilityByMonth = _approvedEstimateUtilityByMonth(
    estimates: estimates,
    details: details,
    products: products,
  );

  return monthKeys.map((monthKey) {
    final incomesOfMonth =
        incomes.where((item) => _sameMonth(item.date, monthKey)).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final expensesOfMonth =
        expenses.where((item) => _sameMonth(item.date, monthKey)).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final estimatesOfMonth = _approvedEstimateItemsForMonth(
      monthKey: monthKey,
      estimates: estimates,
      details: details,
      customers: customers,
      products: products,
    );
    final incomesMonth = incomesOfMonth.fold<double>(
      0,
      (sum, item) => sum + item.amount,
    );
    final expensesMonth = expensesOfMonth.fold<double>(
      0,
      (sum, item) => sum + item.amount,
    );
    final profitMonth = estimateUtilityByMonth[monthKey] ?? 0.0;

    return _AnalyticsRow(
      period: monthKey,
      label: DateFormat('MMM yy', currentIntlLocale()).format(monthKey),
      incomes: incomesMonth,
      expenses: expensesMonth,
      profitConfirmed: profitMonth,
      flowCashbox: incomesMonth - expensesMonth,
      moneyFree: profitMonth - expensesMonth,
      isProjected: false,
      sections: [
        _AnalyticsSection(
          title: 'Accepted estimates',
          total: estimatesOfMonth.fold<double>(
            0,
            (sum, item) => sum + item.amount,
          ),
          items: estimatesOfMonth,
        ),
        _AnalyticsSection(
          title: 'Collected income',
          total: incomesMonth,
          items: incomesOfMonth
              .map(
                (item) => _AnalyticsSectionItem(
                  label: customers[item.customerId]?.name ?? 'Recorded income',
                  subtitle:
                      '${DateFormat('MM/dd/yyyy', currentIntlLocale()).format(item.date)} • ${trText(item.paymentMethod.label)} • ${item.reference}',
                  amount: item.amount,
                ),
              )
              .toList(),
        ),
        _AnalyticsSection(
          title: 'Period expenses',
          total: -expensesMonth,
          items: expensesOfMonth
              .map(
                (item) => _AnalyticsSectionItem(
                  label:
                      categories[item.expenseCategoryId]?.name ??
                      item.expenseCategoryId,
                  subtitle:
                      '${DateFormat('MM/dd/yyyy', currentIntlLocale()).format(item.date)} • ${item.vendor} • ${item.description}',
                  amount: -item.amount,
                ),
              )
              .toList(),
        ),
      ],
    );
  }).toList();
}

List<_AnalyticsRow> _buildForecastMonths({
  required List<_AnalyticsRow> currentMonths,
  required List<RecurringExpense> recurringItems,
  required int horizon,
}) {
  final incomeSeries = currentMonths.map((item) => item.incomes).toList();
  final expenseSeries = currentMonths.map((item) => item.expenses).toList();
  final utilitySeries = currentMonths
      .map((item) => item.profitConfirmed)
      .toList();
  final recurringExpense = _monthlyRecurringExpenseEstimate(recurringItems);
  final incomeTrend = _growthTrend(incomeSeries);
  final expenseTrend = _growthTrend(expenseSeries);
  final utilityTrend = _growthTrend(utilitySeries);
  final rows = <_AnalyticsRow>[];
  var currentMonth = currentMonths.isEmpty
      ? DateTime(DateTime.now().year, DateTime.now().month)
      : currentMonths.last.period;

  for (var index = 0; index < horizon; index++) {
    currentMonth = DateTime(currentMonth.year, currentMonth.month + 1);
    final projectedIncomes = math
        .max(0, _weightedAverage(incomeSeries) * (1 + (incomeTrend * 0.35)))
        .toDouble();
    final projectedExpenses = math
        .max(
          recurringExpense,
          _weightedAverage(expenseSeries) * (1 + (expenseTrend * 0.25)),
        )
        .toDouble();
    final projectedUtility = math
        .max(0, _weightedAverage(utilitySeries) * (1 + (utilityTrend * 0.30)))
        .toDouble();

    final row = _AnalyticsRow(
      period: currentMonth,
      label: DateFormat('MMM yy', currentIntlLocale()).format(currentMonth),
      incomes: projectedIncomes,
      expenses: projectedExpenses,
      profitConfirmed: projectedUtility,
      flowCashbox: projectedIncomes - projectedExpenses,
      moneyFree: projectedUtility - projectedExpenses,
      isProjected: true,
      sections: [
        _AnalyticsSection(
          title: 'Projected income',
          total: projectedIncomes,
          items: [
            _AnalyticsSectionItem(
              label: 'Collected income trend',
              subtitle: 'Estimated using weighted average and recent trend',
              amount: projectedIncomes,
            ),
          ],
        ),
        _AnalyticsSection(
          title: 'Projected confirmed profit',
          total: projectedUtility,
          items: [
            _AnalyticsSectionItem(
              label: 'Estimated accepted estimates',
              subtitle: 'Model based on approvals and historical profit',
              amount: projectedUtility,
            ),
          ],
        ),
        _AnalyticsSection(
          title: 'Projected expenses',
          total: -projectedExpenses,
          items: [
            _AnalyticsSectionItem(
              label: 'Operating base and recurring expense',
              subtitle: 'Includes spending trend and active recurring charges',
              amount: -projectedExpenses,
            ),
          ],
        ),
      ],
    );
    rows.add(row);
    incomeSeries.add(projectedIncomes);
    expenseSeries.add(projectedExpenses);
    utilitySeries.add(projectedUtility);
  }

  return rows;
}

List<_AnalyticsRow> _buildForecastWeeks({
  required List<_AnalyticsRow> currentWeeks,
  required List<RecurringExpense> recurringItems,
  required int horizon,
}) {
  final incomeSeries = currentWeeks.map((item) => item.incomes).toList();
  final expenseSeries = currentWeeks.map((item) => item.expenses).toList();
  final utilitySeries = currentWeeks
      .map((item) => item.profitConfirmed)
      .toList();
  final recurringExpense = _weeklyRecurringExpenseEstimate(recurringItems);
  final incomeTrend = _growthTrend(incomeSeries);
  final expenseTrend = _growthTrend(expenseSeries);
  final utilityTrend = _growthTrend(utilitySeries);
  final rows = <_AnalyticsRow>[];
  var currentWeek = currentWeeks.isEmpty
      ? _startOfWeek(DateTime.now())
      : currentWeeks.last.period;

  for (var index = 0; index < horizon; index++) {
    currentWeek = currentWeek.add(Duration(days: 7));
    final projectedIncomes = math
        .max(0, _weightedAverage(incomeSeries) * (1 + (incomeTrend * 0.18)))
        .toDouble();
    final projectedExpenses = math
        .max(
          recurringExpense,
          _weightedAverage(expenseSeries) * (1 + (expenseTrend * 0.14)),
        )
        .toDouble();
    final projectedUtility = math
        .max(0, _weightedAverage(utilitySeries) * (1 + (utilityTrend * 0.15)))
        .toDouble();

    final row = _AnalyticsRow(
      period: currentWeek,
      label: 'Wk ${index + 1}',
      incomes: projectedIncomes,
      expenses: projectedExpenses,
      profitConfirmed: projectedUtility,
      flowCashbox: projectedIncomes - projectedExpenses,
      moneyFree: projectedUtility - projectedExpenses,
      isProjected: true,
      sections: [
        _AnalyticsSection(
          title: 'Projected income',
          total: projectedIncomes,
          items: [
            _AnalyticsSectionItem(
              label: 'Weekly income trend',
              subtitle: 'Projection based on recent weeks',
              amount: projectedIncomes,
            ),
          ],
        ),
        _AnalyticsSection(
          title: 'Projected confirmed profit',
          total: projectedUtility,
          items: [
            _AnalyticsSectionItem(
              label: 'Expected accepted estimates',
              subtitle: 'Estimated from recent behavior',
              amount: projectedUtility,
            ),
          ],
        ),
        _AnalyticsSection(
          title: 'Projected expenses',
          total: -projectedExpenses,
          items: [
            _AnalyticsSectionItem(
              label: 'Weekly operating load',
              subtitle: 'Includes active recurring items and spending trend',
              amount: -projectedExpenses,
            ),
          ],
        ),
      ],
    );
    rows.add(row);
    incomeSeries.add(projectedIncomes);
    expenseSeries.add(projectedExpenses);
    utilitySeries.add(projectedUtility);
  }

  return rows;
}

List<_AnalyticsRow> _buildWeeklyRows({
  required List<Income> incomes,
  required List<Expense> expenses,
  required List<SalesDocument> estimates,
  required List<DocumentLine> details,
  required Map<String, Product> products,
  required int weeks,
}) {
  final currentWeek = _startOfWeek(DateTime.now());
  final estimateUtilityByWeek = _approvedEstimateUtilityByWeek(
    estimates: estimates,
    details: details,
    products: products,
  );

  return List.generate(weeks, (index) {
    final weekStart = currentWeek.subtract(
      Duration(days: (weeks - 1 - index) * 7),
    );
    final weekEnd = weekStart.add(Duration(days: 6));
    final incomesWeek = incomes
        .where(
          (item) =>
              !item.date.isBefore(weekStart) && !item.date.isAfter(weekEnd),
        )
        .fold<double>(0, (sum, item) => sum + item.amount);
    final expensesWeek = expenses
        .where(
          (item) =>
              !item.date.isBefore(weekStart) && !item.date.isAfter(weekEnd),
        )
        .fold<double>(0, (sum, item) => sum + item.amount);
    final profitWeek = estimateUtilityByWeek[weekStart] ?? 0.0;

    return _AnalyticsRow(
      period: weekStart,
      label: DateFormat('MMM d', currentIntlLocale()).format(weekStart),
      incomes: incomesWeek,
      expenses: expensesWeek,
      profitConfirmed: profitWeek,
      flowCashbox: incomesWeek - expensesWeek,
      moneyFree: profitWeek - expensesWeek,
      isProjected: false,
      sections: const [],
    );
  });
}

Map<DateTime, double> _approvedEstimateUtilityByMonth({
  required List<SalesDocument> estimates,
  required List<DocumentLine> details,
  required Map<String, Product> products,
}) {
  final approved = {
    for (final item in estimates.where((item) => item.status.isClosedWon))
      item.id: item,
  };
  final map = <DateTime, double>{};

  for (final item in details) {
    final estimate = approved[item.estimateId];
    if (estimate == null) continue;
    final monthKey = DateTime(
      estimate.issueDate.year,
      estimate.issueDate.month,
    );
    final cost = (products[item.productId]?.cost ?? 0) * item.quantity;
    map.update(
      monthKey,
      (value) => value + (item.amount - cost),
      ifAbsent: () => item.amount - cost,
    );
  }

  return map;
}

List<_AnalyticsSectionItem> _approvedEstimateItemsForMonth({
  required DateTime monthKey,
  required List<SalesDocument> estimates,
  required List<DocumentLine> details,
  required Map<String, Customer> customers,
  required Map<String, Product> products,
}) {
  final approved = estimates
      .where(
        (item) =>
            item.status.isClosedWon && _sameMonth(item.issueDate, monthKey),
      )
      .toList();
  final items = <_AnalyticsSectionItem>[];

  for (final estimate in approved) {
    final lines = details
        .where((item) => item.estimateId == estimate.id)
        .toList();
    final utility = lines.fold<double>(0, (sum, line) {
      final cost = (products[line.productId]?.cost ?? 0) * line.quantity;
      return sum + (line.amount - cost);
    });
    items.add(
      _AnalyticsSectionItem(
        label: estimate.folio,
        subtitle:
            '${customers[estimate.customerId]?.name ?? estimate.customerId} • ${DateFormat('MM/dd/yyyy', currentIntlLocale()).format(estimate.issueDate)}',
        amount: utility,
      ),
    );
  }

  return items;
}

Map<DateTime, double> _approvedEstimateUtilityByWeek({
  required List<SalesDocument> estimates,
  required List<DocumentLine> details,
  required Map<String, Product> products,
}) {
  final approved = {
    for (final item in estimates.where((item) => item.status.isClosedWon))
      item.id: item,
  };
  final map = <DateTime, double>{};

  for (final item in details) {
    final estimate = approved[item.estimateId];
    if (estimate == null) continue;
    final weekKey = _startOfWeek(estimate.issueDate);
    final cost = (products[item.productId]?.cost ?? 0) * item.quantity;
    map.update(
      weekKey,
      (value) => value + (item.amount - cost),
      ifAbsent: () => item.amount - cost,
    );
  }

  return map;
}

double _weightedAverage(List<double> source) {
  if (source.isEmpty) return 0;
  final recent = source.length >= 3
      ? source.sublist(source.length - 3)
      : [...source];
  if (recent.length == 1) return recent.first;
  if (recent.length == 2) return recent[1] * 0.6 + recent[0] * 0.4;
  return recent[2] * 0.5 + recent[1] * 0.3 + recent[0] * 0.2;
}

double _growthTrend(List<double> source) {
  if (source.length < 2) return 0;
  final last = source[source.length - 1];
  final previous = source[source.length - 2];
  if (previous == 0) return 0;
  final growth = (last - previous) / previous;
  return growth.clamp(-0.18, 0.18);
}

double _monthlyRecurringExpenseEstimate(List<RecurringExpense> rows) {
  var total = 0.0;
  for (final item in rows.where((row) => row.active)) {
    total += switch (item.frequency) {
      RecurrenceFrequency.none => 0,
      RecurrenceFrequency.everyDay => item.amount * 30,
      RecurrenceFrequency.weekdays => item.amount * item.daysWeek.length * 4.2,
      RecurrenceFrequency.weekend => item.amount * 8.6,
      RecurrenceFrequency.everyWeek => item.amount * 4.33,
      RecurrenceFrequency.everyTwoWeeks => item.amount * 2.16,
      RecurrenceFrequency.everyFourWeeks => item.amount * 1.08,
      RecurrenceFrequency.everyMonth => item.amount,
      RecurrenceFrequency.everyTwoMonths => item.amount / 2,
      RecurrenceFrequency.everyThreeMonths => item.amount / 3,
      RecurrenceFrequency.everyFourMonths => item.amount / 4,
      RecurrenceFrequency.everySixMonths => item.amount / 6,
      RecurrenceFrequency.everyYear => item.amount / 12,
    };
  }
  return total;
}

double _weeklyRecurringExpenseEstimate(List<RecurringExpense> rows) {
  return _monthlyRecurringExpenseEstimate(rows) / 4.33;
}

bool _sameMonth(DateTime value, DateTime month) {
  return value.year == month.year && value.month == month.month;
}

DateTime _startOfWeek(DateTime value) {
  return DateTime(
    value.year,
    value.month,
    value.day,
  ).subtract(Duration(days: value.weekday - 1));
}

Map<String, double> _incomeByLinkedExpense(List<Income> incomes) {
  final map = <String, double>{};
  for (final item in incomes) {
    final expenseId = item.sourceExpenseId.trim();
    if (expenseId.isEmpty) continue;
    map[expenseId] = (map[expenseId] ?? 0) + item.amount;
  }
  return map;
}

class _AnalyticsRow {
  _AnalyticsRow({
    required this.period,
    required this.label,
    required this.incomes,
    required this.expenses,
    required this.profitConfirmed,
    required this.flowCashbox,
    required this.moneyFree,
    required this.isProjected,
    required this.sections,
  });

  final DateTime period;
  final String label;
  final double incomes;
  final double expenses;
  final double profitConfirmed;
  final double flowCashbox;
  final double moneyFree;
  final bool isProjected;
  final List<_AnalyticsSection> sections;

  double get coverageRatio => expenses == 0 ? 0 : incomes / expenses;
  double get burnMultiple =>
      profitConfirmed <= 0 ? 0 : expenses / profitConfirmed;
}

class _AnalyticsSection {
  _AnalyticsSection({
    required this.title,
    required this.total,
    required this.items,
  });

  final String title;
  final double total;
  final List<_AnalyticsSectionItem> items;
}

class _AnalyticsSectionItem {
  _AnalyticsSectionItem({
    required this.label,
    required this.subtitle,
    required this.amount,
  });

  final String label;
  final String subtitle;
  final double amount;
}

class _ProjectionRangeOption {
  const _ProjectionRangeOption({
    required this.label,
    required this.periodCount,
    required this.isWeekly,
  });

  final String label;
  final int periodCount;
  final bool isWeekly;
}

const projectionRangeOptions = <_ProjectionRangeOption>[
  _ProjectionRangeOption(label: '1 week', periodCount: 1, isWeekly: true),
  _ProjectionRangeOption(label: '2 weeks', periodCount: 2, isWeekly: true),
  _ProjectionRangeOption(label: '1 month', periodCount: 1, isWeekly: false),
  _ProjectionRangeOption(label: '2 months', periodCount: 2, isWeekly: false),
  _ProjectionRangeOption(label: '3 months', periodCount: 3, isWeekly: false),
  _ProjectionRangeOption(label: '4 months', periodCount: 4, isWeekly: false),
  _ProjectionRangeOption(label: '5 months', periodCount: 5, isWeekly: false),
  _ProjectionRangeOption(label: '6 months', periodCount: 6, isWeekly: false),
  _ProjectionRangeOption(label: '1 year', periodCount: 12, isWeekly: false),
];
