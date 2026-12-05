import 'dart:math' as math;

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/customers/application/customers_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/expenses/application/expenses_controller.dart';
import 'package:invoicevelo/features/incomes/application/incomes_controller.dart';
import 'package:invoicevelo/features/products/application/products_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:invoicevelo/shared/widgets/finance_icon_picker.dart';
import 'package:invoicevelo/shared/widgets/recurrence_fields.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/material.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class DashboardPage extends ConsumerStatefulWidget {
  DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  late DateTimeRange _selectedRange;
  bool _isRefreshing = true;
  int _contentVersion = 0;
  bool _didUserPickRange = false;
  bool _didAutoAdjustRange = false;

  @override
  void initState() {
    super.initState();
    _selectedRange = _buildSuggestedRange();
    _simulateDashboardRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final incomesCatalog =
        ref.watch(incomesControllerProvider).value ?? const <Income>[];
    final expensesCatalog =
        ref.watch(expensesControllerProvider).value ?? const <Expense>[];
    final customersCatalog =
        ref.watch(customersControllerProvider).value ?? const <Customer>[];
    final estimatesCatalog =
        ref.watch(estimatesControllerProvider).value ?? const <SalesDocument>[];
    final detailsCatalog =
        ref.watch(estimateLinesControllerProvider).value ??
        const <DocumentLine>[];
    final productsCatalog =
        ref.watch(productsControllerProvider).value ?? const <Product>[];
    final incomes =
        incomesCatalog
            .where((item) => _inDateRange(item.date, _selectedRange))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final expenses =
        expensesCatalog
            .where((item) => _inDateRange(item.date, _selectedRange))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final customers = customersCatalog;
    final estimates =
        estimatesCatalog
            .where((item) => _inDateRange(item.issueDate, _selectedRange))
            .toList()
          ..sort((a, b) => b.issueDate.compareTo(a.issueDate));
    final details = detailsCatalog;
    final products = productsCatalog;
    final productsMap = {for (final item in products) item.id: item};
    final customersMap = {for (final item in customers) item.id: item};
    final estimatesMap = {for (final item in estimates) item.id: item};
    final categoriesExpenseMap = {
      for (final item
          in (ref.watch(expenseCategoriesControllerProvider).value ??
              const <ExpenseCategory>[]))
        item.id: item,
    };
    final approvedEstimateIds = estimates
        .where((item) => item.status.isClosedWon)
        .map((item) => item.id)
        .toSet();

    final totalIncomes = incomes.fold<double>(
      0,
      (sum, item) => sum + item.amount,
    );
    final totalExpenses = expenses.fold<double>(
      0,
      (sum, item) => sum + item.amount,
    );
    final totalSaleCost = details.fold<double>(0, (sum, item) {
      if (!approvedEstimateIds.contains(item.estimateId)) return sum;
      final product = productsMap[item.productId];
      final costLine = (product?.cost ?? 0) * item.quantity;
      return sum + costLine;
    });
    final totalSaleGross = details.fold<double>(
      0,
      (sum, item) => approvedEstimateIds.contains(item.estimateId)
          ? sum + item.amount
          : sum,
    );
    final profitReal = totalSaleGross - totalSaleCost;
    final marginReal = totalSaleGross == 0
        ? 0.0
        : (profitReal / totalSaleGross) * 100;
    final healthFinancial = marginReal >= 35
        ? 'Healthy'
        : marginReal >= 20
        ? 'Attention'
        : 'Risk';

    final approvedEstimates = estimates
        .where((item) => item.status.isClosedWon)
        .toList();

    final incomesSeries = _buildWeeklySeries(
      incomes.map((item) => (item.date, item.amount)).toList(),
      range: _selectedRange,
    );
    final expensesSeries = _buildWeeklySeries(
      expenses.map((item) => (item.date, item.amount)).toList(),
      range: _selectedRange,
    );
    final profitSeriesData = _buildUtilitySeries(
      range: _selectedRange,
      details: details,
      estimates: estimatesMap,
      products: productsMap,
    );
    final profitSeries = profitSeriesData.$1;
    final marginSeries = List<double>.generate(profitSeries.length, (index) {
      final sale = profitSeriesData.$2[index];
      if (sale <= 0) return 0;
      return (profitSeries[index] / sale) * 100;
    });
    final topProductsProfit = _topProductsByUtility(
      details: details,
      products: productsMap,
      estimates: estimatesMap,
    );
    final approvedEstimateUtilityDetails = _buildApprovedEstimateUtilityDetails(
      details: details,
      estimates: estimatesMap,
      products: productsMap,
      customers: customersMap,
    );
    final estimateProbabilities = _buildEstimateProbabilityItems(
      estimates: estimates,
      customers: customersMap,
    );
    final clientProfitability = _buildClientProfitabilityItems(
      estimates: approvedEstimateUtilityDetails,
      customers: customersMap,
    );
    final incomeConcentration = _buildIncomeConcentrationSummary(
      incomes: incomes,
      customers: customersMap,
    );

    final activityBounds = _findActivityBounds(
      incomes: incomesCatalog,
      expenses: expensesCatalog,
      estimates: estimatesCatalog,
    );
    final hasDataOutsideRange =
        activityBounds != null &&
        (!_inDateRange(activityBounds.start, _selectedRange) ||
            !_inDateRange(activityBounds.end, _selectedRange));

    _maybeAutoAdjustRange(
      incomesCatalog: incomesCatalog,
      expensesCatalog: expensesCatalog,
      estimatesCatalog: estimatesCatalog,
      incomesInRange: incomes,
      expensesInRange: expenses,
      estimatesInRange: estimates,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 1320;
        final tablet = constraints.maxWidth >= 960;
        final dashboardContent = _isRefreshing
            ? _DashboardLoadingState(desktop: desktop, tablet: tablet)
            : Column(
                children: [
                  _DashboardReveal(
                    version: _contentVersion,
                    index: 0,
                    child: _KpiGrid(
                      incomesSeries: incomesSeries.$1,
                      expensesSeries: expensesSeries.$1,
                      profitSeries: profitSeries,
                      marginSeries: marginSeries,
                      totalIncomes: totalIncomes,
                      totalExpenses: totalExpenses,
                      profit: profitReal,
                      margin: marginReal,
                      incomes: incomes,
                      expenses: expenses,
                      approvedEstimateUtilityDetails:
                          approvedEstimateUtilityDetails,
                      approvedEstimatesCount: approvedEstimates.length,
                      customers: customersMap,
                      estimates: estimatesMap,
                      categoriesExpense: categoriesExpenseMap,
                    ),
                  ),
                  SizedBox(height: 12),
                  _DashboardReveal(
                    version: _contentVersion,
                    index: 1,
                    child: _QuickActionsPanel(),
                  ),
                  SizedBox(height: 12),
                  _DashboardReveal(
                    version: _contentVersion,
                    index: 2,
                    child: desktop
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _IncomesPanel(
                                  labels: incomesSeries.$2,
                                  values: incomesSeries.$1,
                                  totalIncomes: totalIncomes,
                                  numberSales: approvedEstimates.length,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: _ExpensesImpactPanel(
                                  labels: expensesSeries.$2,
                                  expensesSeries: expensesSeries.$1,
                                  totalExpenses: totalExpenses,
                                  margin: marginReal,
                                  healthFinancial: healthFinancial,
                                ),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              _IncomesPanel(
                                labels: incomesSeries.$2,
                                values: incomesSeries.$1,
                                totalIncomes: totalIncomes,
                                numberSales: approvedEstimates.length,
                              ),
                              SizedBox(height: 12),
                              _ExpensesImpactPanel(
                                labels: expensesSeries.$2,
                                expensesSeries: expensesSeries.$1,
                                totalExpenses: totalExpenses,
                                margin: marginReal,
                                healthFinancial: healthFinancial,
                              ),
                            ],
                          ),
                  ),
                  SizedBox(height: 12),
                  _DashboardReveal(
                    version: _contentVersion,
                    index: 3,
                    child: _TopProductsUtilityPanel(items: topProductsProfit),
                  ),
                  SizedBox(height: 12),
                  _DashboardReveal(
                    version: _contentVersion,
                    index: 4,
                    child: (desktop || tablet)
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _ClientProfitabilityPanel(
                                  items: clientProfitability,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: _IncomeConcentrationPanel(
                                  summary: incomeConcentration,
                                ),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              _ClientProfitabilityPanel(
                                items: clientProfitability,
                              ),
                              SizedBox(height: 12),
                              _IncomeConcentrationPanel(
                                summary: incomeConcentration,
                              ),
                            ],
                          ),
                  ),
                  SizedBox(height: 12),
                  _DashboardReveal(
                    version: _contentVersion,
                    index: 5,
                    child: desktop
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _PipelinePanel(
                                  items: estimateProbabilities,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: _RecentIncomePanel(
                                  incomes: incomes.take(6).toList(),
                                  customers: customersMap,
                                ),
                              ),
                            ],
                          )
                        : tablet
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _PipelinePanel(
                                  items: estimateProbabilities,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: _RecentIncomePanel(
                                  incomes: incomes.take(6).toList(),
                                  customers: customersMap,
                                ),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              _PipelinePanel(items: estimateProbabilities),
                              SizedBox(height: 12),
                              _RecentIncomePanel(
                                incomes: incomes.take(6).toList(),
                                customers: customersMap,
                              ),
                            ],
                          ),
                  ),
                ],
              );

        return SingleChildScrollView(
          child: Column(
            children: [
              PageHeader(
                title: 'Home',
                subtitle:
                    'Financial priority: income, expenses, profit, and commercial closing for the current range. Use Ctrl/Cmd + K to navigate or create without leaving the flow.',
                actions: [
                  OutlinedButton.icon(
                    onPressed: _pickDashboardRange,
                    icon: Icon(FontAwesomeIcons.calendarDays.data, size: 13),
                    label: Text(_rangeLabel(_selectedRange)),
                  ),
                  if (hasDataOutsideRange)
                    OutlinedButton(
                      onPressed: () => _showAllActivity(activityBounds),
                      child: Text(trText('View all')),
                    ),
                ],
              ),
              SizedBox(height: 14),
              AnimatedSwitcher(
                duration: Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: KeyedSubtree(
                  key: ValueKey(
                    '${_isRefreshing ? 'loading' : 'content'}-$_contentVersion',
                  ),
                  child: dashboardContent,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showAllActivity(DateTimeRange? bounds) async {
    if (bounds == null) return;
    setState(() {
      _didUserPickRange = true;
      _selectedRange = DateTimeRange(
        start: _startOfDay(bounds.start),
        end: _endOfDay(bounds.end),
      );
    });
    await _simulateDashboardRefresh(
      toast:
          '${trText('Dashboard actualizado para')} ${_rangeLabel(_selectedRange)}.',
    );
  }

  Future<void> _pickDashboardRange() async {
    final picked = await _showAppDateRangePicker(
      context,
      initialRange: _selectedRange,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _didUserPickRange = true;
      _selectedRange = DateTimeRange(
        start: _startOfDay(picked.start),
        end: _endOfDay(picked.end),
      );
    });
    await _simulateDashboardRefresh(
      toast:
          '${trText('Dashboard actualizado para')} ${_rangeLabel(_selectedRange)}.',
    );
  }

  DateTimeRange _buildSuggestedRange() {
    final now = DateTime.now();
    return DateTimeRange(
      start: _startOfDay(now.subtract(Duration(days: 49))),
      end: _endOfDay(now),
    );
  }

  void _maybeAutoAdjustRange({
    required List<Income> incomesCatalog,
    required List<Expense> expensesCatalog,
    required List<SalesDocument> estimatesCatalog,
    required List<Income> incomesInRange,
    required List<Expense> expensesInRange,
    required List<SalesDocument> estimatesInRange,
  }) {
    if (_didUserPickRange || _didAutoAdjustRange) return;
    if (incomesCatalog.isEmpty &&
        expensesCatalog.isEmpty &&
        estimatesCatalog.isEmpty) {
      return;
    }
    if (incomesInRange.isNotEmpty ||
        expensesInRange.isNotEmpty ||
        estimatesInRange.isNotEmpty) {
      return;
    }

    final latest = _findLatestActivityDate(
      incomes: incomesCatalog,
      expenses: expensesCatalog,
      estimates: estimatesCatalog,
    );
    if (latest == null) return;
    if (_inDateRange(latest, _selectedRange)) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_didUserPickRange || _didAutoAdjustRange) return;
      setState(() {
        _didAutoAdjustRange = true;
        _selectedRange = DateTimeRange(
          start: _startOfDay(latest.subtract(Duration(days: 49))),
          end: _endOfDay(latest),
        );
      });
      _simulateDashboardRefresh(
        toast:
            '${trText('Mostrando datos para')} ${_rangeLabel(_selectedRange)}.',
      );
    });
  }

  DateTime? _findLatestActivityDate({
    required List<Income> incomes,
    required List<Expense> expenses,
    required List<SalesDocument> estimates,
  }) {
    final candidates = <DateTime>[
      ...incomes.map((item) => item.date),
      ...expenses.map((item) => item.date),
      ...estimates.map((item) => item.issueDate),
    ];
    if (candidates.isEmpty) return null;
    return candidates.reduce((a, b) => a.isAfter(b) ? a : b);
  }

  DateTimeRange? _findActivityBounds({
    required List<Income> incomes,
    required List<Expense> expenses,
    required List<SalesDocument> estimates,
  }) {
    final candidates = <DateTime>[
      ...incomes.map((item) => item.date),
      ...expenses.map((item) => item.date),
      ...estimates.map((item) => item.issueDate),
    ];
    if (candidates.isEmpty) return null;
    final minDate = candidates.reduce((a, b) => a.isBefore(b) ? a : b);
    final maxDate = candidates.reduce((a, b) => a.isAfter(b) ? a : b);
    return DateTimeRange(start: minDate, end: maxDate);
  }

  Future<void> _simulateDashboardRefresh({String? toast}) async {
    if (mounted) {
      setState(() => _isRefreshing = true);
    }
    await Future<void>.delayed(Duration(milliseconds: 460));
    if (!mounted) return;
    setState(() {
      _isRefreshing = false;
      _contentVersion += 1;
    });
    if (toast != null) {
      ToastHelper.show(context, toast);
    }
  }
}

class _KpiGrid extends StatelessWidget {
  _KpiGrid({
    required this.incomesSeries,
    required this.expensesSeries,
    required this.profitSeries,
    required this.marginSeries,
    required this.totalIncomes,
    required this.totalExpenses,
    required this.profit,
    required this.margin,
    required this.incomes,
    required this.expenses,
    required this.approvedEstimateUtilityDetails,
    required this.approvedEstimatesCount,
    required this.customers,
    required this.estimates,
    required this.categoriesExpense,
  });

  final List<double> incomesSeries;
  final List<double> expensesSeries;
  final List<double> profitSeries;
  final List<double> marginSeries;
  final double totalIncomes;
  final double totalExpenses;
  final double profit;
  final double margin;
  final List<Income> incomes;
  final List<Expense> expenses;
  final List<_ApprovedEstimateUtilityDetail> approvedEstimateUtilityDetails;
  final int approvedEstimatesCount;
  final Map<String, Customer> customers;
  final Map<String, SalesDocument> estimates;
  final Map<String, ExpenseCategory> categoriesExpense;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 1320
        ? 4
        : width >= 960
        ? 2
        : 1;
    final cardHeight = width >= 1320
        ? 236.0
        : width >= 960
        ? 224.0
        : 206.0;

    return GridView.builder(
      shrinkWrap: true,
      physics: NeverScrollableScrollPhysics(),
      itemCount: 4,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
        mainAxisExtent: cardHeight,
      ),
      itemBuilder: (context, index) {
        final items = [
          _KpiCard(
            title: 'Income',
            value: formatMoney(totalIncomes),
            accent: AppColors.tileBlue,
            icon: Icons.payments_outlined,
            footer: _deltaLabel(incomesSeries),
            series: incomesSeries,
            percentMode: false,
            metaLabel: '${incomes.length} income entries',
            onViewMore: () => _openIncomeDetails(context),
          ),
          _KpiCard(
            title: 'Expenses',
            value: formatMoney(totalExpenses),
            accent: AppColors.tileOrange,
            icon: Icons.receipt_long_outlined,
            footer: _deltaLabel(expensesSeries),
            series: expensesSeries,
            percentMode: false,
            metaLabel: '${expenses.length} expenses',
            onViewMore: () => _openExpenseDetails(context, categoriesExpense),
          ),
          _KpiCard(
            title: 'Actual profit',
            value: formatMoney(profit),
            accent: AppColors.tileGreen,
            icon: Icons.trending_up_rounded,
            footer: _deltaLabel(profitSeries),
            series: profitSeries,
            percentMode: false,
            metaLabel: '$approvedEstimatesCount accepted estimates',
            onViewMore: () => _openApprovedEstimateDetails(context),
          ),
          _KpiCard(
            title: 'Actual margin',
            value: '${margin.toStringAsFixed(1)}%',
            accent: AppColors.tileDark,
            icon: Icons.percent_rounded,
            footer: _deltaLabel(marginSeries),
            series: marginSeries,
            percentMode: true,
          ),
        ];
        return AppStaggered(
          index: index,
          step: const Duration(milliseconds: 80),
          offset: const Offset(0, 24),
          scaleFrom: 0.95,
          child: AppHoverRise(child: items[index]),
        );
      },
    );
  }

  void _openIncomeDetails(BuildContext context) {
    showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: 'Latest income',
        child: _IncomeTimelineDialog(
          incomes: incomes,
          customers: customers,
          estimates: estimates,
        ),
      ),
    );
  }

  void _openExpenseDetails(
    BuildContext context,
    Map<String, ExpenseCategory> categories,
  ) {
    showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: 'Latest expenses',
        child: _ExpenseTimelineDialog(
          expenses: expenses,
          categories: categories,
        ),
      ),
    );
  }

  void _openApprovedEstimateDetails(BuildContext context) {
    showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: 'Accepted estimates with profit',
        child: _ApprovedEstimateTimelineDialog(
          items: approvedEstimateUtilityDetails,
        ),
      ),
    );
  }
}

class _IncomesPanel extends StatelessWidget {
  _IncomesPanel({
    required this.labels,
    required this.values,
    required this.totalIncomes,
    required this.numberSales,
  });

  final List<String> labels;
  final List<double> values;
  final double totalIncomes;
  final int numberSales;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Total income',
      trailing: _TopChip(
        icon: FontAwesomeIcons.arrowTrendUp.data,
        label: 'Income trend',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            text: TextSpan(
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              children: [
                TextSpan(text: '${trText('Total del rango')} '),
                TextSpan(
                  text: formatMoney(totalIncomes),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextSpan(text: '  |  '),
                TextSpan(text: '${trText('Cotizaciones aprobadas')} '),
                TextSpan(
                  text: '$numberSales',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 14),
          if (values.isEmpty)
            SizedBox(height: 290, child: Center(child: InlineEmptyMessage()))
          else
            SizedBox(
              height: 290,
              child: LineChart(
                _lineChartData(
                  labels: labels,
                  values: values,
                  color: AppColors.primary,
                  currency: true,
                ),
              ),
            ),
          SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(
                    'Sales pace: approved estimates converted into income for the current range.',
                  ),
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  trText(
                    'This view summarizes how much income came in and how active commercial closing was during the period.',
                  ),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpensesImpactPanel extends StatelessWidget {
  _ExpensesImpactPanel({
    required this.labels,
    required this.expensesSeries,
    required this.totalExpenses,
    required this.margin,
    required this.healthFinancial,
  });

  final List<String> labels;
  final List<double> expensesSeries;
  final double totalExpenses;
  final double margin;
  final String healthFinancial;

  @override
  Widget build(BuildContext context) {
    final impactColor = margin >= 35
        ? AppColors.success
        : margin >= 20
        ? AppColors.warning
        : AppColors.error;

    return SectionCard(
      title: 'Total expenses',
      trailing: _TopChip(
        icon: FontAwesomeIcons.arrowTrendDown.data,
        label: 'Expense trend',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            text: TextSpan(
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              children: [
                TextSpan(text: '${trText('Total del rango')} '),
                TextSpan(
                  text: formatMoney(totalExpenses),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 14),
          if (expensesSeries.isEmpty)
            SizedBox(height: 290, child: Center(child: InlineEmptyMessage()))
          else
            SizedBox(
              height: 290,
              child: LineChart(
                _lineChartData(
                  labels: labels,
                  values: expensesSeries,
                  color: AppColors.accent,
                  currency: true,
                ),
              ),
            ),
          SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${trText('Financial health')}: ${trText(healthFinancial)}',
                  style: TextStyle(
                    color: impactColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  '${trText('Margen actual')}: ${margin.toStringAsFixed(1)}%. ${trText(margin >= 20 ? 'Spending remains under control.' : 'It is advisable to review expenses to recover margin.')}',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardReveal extends StatelessWidget {
  _DashboardReveal({
    required this.version,
    required this.index,
    required this.child,
  });

  final int version;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey('$version-$index'),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 260 + (index * 60)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

class _DashboardLoadingState extends StatelessWidget {
  _DashboardLoadingState({required this.desktop, required this.tablet});

  final bool desktop;
  final bool tablet;

  @override
  Widget build(BuildContext context) {
    final kpiColumns = desktop
        ? 4
        : tablet
        ? 2
        : 1;
    return Column(
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
          itemCount: 4,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: kpiColumns,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            mainAxisExtent: desktop ? 224 : 206,
          ),
          // Same shape as the KPI tiles; the chart area flexes so the
          // skeleton never overflows its cell.
          itemBuilder: (_, __) => Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            decoration: BoxDecoration(
              color: AppColors.container,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 120, height: 14, radius: 8),
                SizedBox(height: 14),
                SkeletonBox(width: 160, height: 34, radius: 10),
                SizedBox(height: 10),
                SkeletonBox(width: 140, height: 12, radius: 8),
                SizedBox(height: 14),
                Expanded(
                  child: SkeletonBox(height: double.infinity, radius: 14),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        SectionCard(
          title: 'Quick actions',
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SkeletonBox(width: 150, height: 42, radius: 14),
              SkeletonBox(width: 160, height: 42, radius: 14),
              SkeletonBox(width: 170, height: 42, radius: 14),
              SkeletonBox(width: 170, height: 42, radius: 14),
            ],
          ),
        ),
        SizedBox(height: 12),
        desktop
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _LoadingPanel(height: 420)),
                  SizedBox(width: 12),
                  Expanded(child: _LoadingPanel(height: 420)),
                ],
              )
            : Column(
                children: [
                  _LoadingPanel(height: 340),
                  SizedBox(height: 12),
                  _LoadingPanel(height: 340),
                ],
              ),
        SizedBox(height: 12),
        _LoadingPanel(height: 310),
        SizedBox(height: 12),
        (desktop || tablet)
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _LoadingPanel(height: 300)),
                  SizedBox(width: 12),
                  Expanded(child: _LoadingPanel(height: 300)),
                ],
              )
            : Column(
                children: [
                  _LoadingPanel(height: 280),
                  SizedBox(height: 12),
                  _LoadingPanel(height: 280),
                ],
              ),
        SizedBox(height: 12),
        (desktop || tablet)
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _LoadingPanel(height: 310)),
                  SizedBox(width: 12),
                  Expanded(child: _LoadingPanel(height: 310)),
                ],
              )
            : Column(
                children: [
                  _LoadingPanel(height: 280),
                  SizedBox(height: 12),
                  _LoadingPanel(height: 280),
                ],
              ),
      ],
    );
  }
}

class _LoadingPanel extends StatelessWidget {
  _LoadingPanel({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: 180, height: 18, radius: 8),
          SizedBox(height: 10),
          SkeletonBox(width: 260, height: 12, radius: 8),
          SizedBox(height: 18),
          SkeletonBox(height: height, radius: 20),
        ],
      ),
    );
  }
}

class _PipelinePanel extends StatelessWidget {
  _PipelinePanel({required this.items});

  final List<_EstimateProbabilityItem> items;

  @override
  Widget build(BuildContext context) {
    final visibles = [...items]
      ..sort((a, b) {
        final byProbability = b.probability.compareTo(a.probability);
        if (byProbability != 0) return byProbability;
        return b.date.compareTo(a.date);
      });
    final prioritized = visibles.take(6).toList();
    final averageProbability = items.isEmpty
        ? 0.0
        : items.fold<double>(0, (sum, item) => sum + item.probability) /
              items.length;
    final approvedCount = items.where((item) => item.approved).length;
    final highConfidence = items
        .where((item) => item.probability >= 0.75)
        .length;

    return SectionCard(
      title: 'Priority estimates',
      trailing: _TopChip(
        icon: FontAwesomeIcons.fileInvoiceDollar.data,
        label: 'Follow-up',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _CompactMetricPill(
                label: 'Avg. probability',
                value: '${(averageProbability * 100).toStringAsFixed(0)}%',
                accent: averageProbability >= 0.7
                    ? AppColors.success
                    : AppColors.warning,
              ),
              _CompactMetricPill(
                label: 'Accepted',
                value: '$approvedCount/${items.length}',
                accent: AppColors.accent,
              ),
            ],
          ),
          SizedBox(height: 12),
          Text(
            items.isEmpty
                ? 'There is no pipeline to analyze in this range yet.'
                : '$highConfidence estimates have high confidence. The table only shows the most actionable ones.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.45,
            ),
          ),
          SizedBox(height: 14),
          if (prioritized.isEmpty)
            InlineEmptyMessage()
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: DataTable(
                        headingRowHeight: 44,
                        horizontalMargin: 14,
                        columnSpacing: 20,
                        dividerThickness: 1,
                        columns: [
                          DataColumn(label: Text(trText('Number'))),
                          DataColumn(label: Text(trText('Customer'))),
                          DataColumn(label: Text(trText('Total'))),
                          DataColumn(label: Text(trText('Probability'))),
                          DataColumn(label: Text(trText('Status'))),
                        ],
                        rows: prioritized
                            .map(
                              (item) => DataRow(
                                cells: [
                                  DataCell(Text(item.folio)),
                                  DataCell(Text(item.clientName)),
                                  DataCell(Text(formatMoney(item.total))),
                                  DataCell(
                                    SizedBox(
                                      width: 168,
                                      child: _ProbabilityIndicator(
                                        probability: item.probability,
                                      ),
                                    ),
                                  ),
                                  DataCell(StatusBadge(status: item.status)),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _RecentIncomePanel extends StatelessWidget {
  _RecentIncomePanel({required this.incomes, required this.customers});

  final List<Income> incomes;
  final Map<String, Customer> customers;

  @override
  Widget build(BuildContext context) {
    return AppDataTable(
      title: trText('Latest income'),
      trailing: _TopChip(
        icon: FontAwesomeIcons.receipt.data,
        label: trText('Collections'),
      ),
      emptyTitle: trText(
        'There is no recent income in the selected range yet.',
      ),
      emptySubtitle: trText(
        'When payments come in, this view will show the latest activity without cluttering the dashboard.',
      ),
      columns: [
        DataColumn(label: Text(trText('Customer'))),
        DataColumn(label: Text(trText('Date'))),
        DataColumn(label: Text(trText('Method'))),
        DataColumn(label: Text(trText('Amount'))),
        DataColumn(label: Text(trText('Reference'))),
      ],
      rows: incomes
          .map(
            (item) => DataRow(
              cells: [
                DataCell(
                  Text(customers[item.customerId]?.name ?? item.customerId),
                ),
                DataCell(
                  Text(
                    DateFormat(
                      'MM/dd/yyyy',
                      currentIntlLocale(),
                    ).format(item.date),
                  ),
                ),
                DataCell(Text(_paymentMethodLabel(item.paymentMethod))),
                DataCell(Text(formatMoney(item.amount))),
                DataCell(Text(item.reference)),
              ],
            ),
          )
          .toList(),
    );
  }
}

class _CompactMetricPill extends StatelessWidget {
  _CompactMetricPill({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: accent,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProbabilityIndicator extends StatelessWidget {
  _ProbabilityIndicator({required this.probability});

  final double probability;

  @override
  Widget build(BuildContext context) {
    final clamped = probability.clamp(0.0, 1.0).toDouble();
    final color = clamped >= 0.8
        ? AppColors.success
        : clamped >= 0.55
        ? AppColors.warning
        : AppColors.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${(clamped * 100).toStringAsFixed(0)}%',
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
        SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: clamped),
            duration: Duration(milliseconds: 500),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) {
              return LinearProgressIndicator(
                value: value,
                minHeight: 8,
                backgroundColor: AppColors.border,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  _KpiCard({
    required this.title,
    required this.value,
    required this.accent,
    required this.footer,
    required this.series,
    required this.percentMode,
    this.icon,
    this.metaLabel,
    this.onViewMore,
  });

  final String title;
  final String value;
  final Color accent;
  final IconData? icon;
  final String footer;
  final List<double> series;
  final bool percentMode;
  final String? metaLabel;
  final VoidCallback? onViewMore;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 1180;
    const fg = Colors.white;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  trText(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: fg,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onViewMore != null)
                AppPressable(
                  onTap: onViewMore,
                  hoverScale: 1.25,
                  pressScale: 0.85,
                  lift: 4,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.arrow_outward_rounded,
                      size: 18,
                      color: fg,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedNumberText(
              value,
              style: const TextStyle(
                color: fg,
                fontSize: 40,
                fontWeight: FontWeight.w500,
                letterSpacing: -1.2,
                height: 1,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            [
              trText(footer),
              if (metaLabel != null) trText(metaLabel!),
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg.withValues(alpha: 0.92),
              fontSize: compact ? 12 : 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 6),
          SizedBox(
            height: compact ? 56 : 62,
            child: series.isEmpty
                ? const SizedBox.shrink()
                : Align(
                    alignment: Alignment.bottomCenter,
                    child: LineChart(
                      LineChartData(
                        minY: percentMode ? 0 : null,
                        gridData: FlGridData(show: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: List.generate(
                              series.length,
                              (index) =>
                                  FlSpot(index.toDouble(), series[index]),
                            ),
                            isCurved: true,
                            preventCurveOverShooting: true,
                            color: Colors.white,
                            barWidth: 2,
                            dotData: FlDotData(show: false),
                            belowBarData: BarAreaData(
                              show: true,
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                        ],
                        lineTouchData: LineTouchData(
                          handleBuiltInTouches: true,
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipColor: (_) => AppColors.ink,
                            getTooltipItems: (spots) => spots
                                .map(
                                  (spot) => LineTooltipItem(
                                    percentMode
                                        ? '${spot.y.toStringAsFixed(1)}%'
                                        : formatMoney(spot.y),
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
          ),
        ],
      ),
    );
  }
}

class _TopChip extends StatelessWidget {
  _TopChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: AppColors.textSecondary),
        SizedBox(width: 8),
        Flexible(
          child: Text(
            trText(label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickActionsPanel extends StatelessWidget {
  _QuickActionsPanel();

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Quick actions',
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          _QuickActionButton(
            icon: FontAwesomeIcons.users.data,
            label: 'New customer',
            route: RoutePaths.customers,
          ),
          _QuickActionButton(
            icon: FontAwesomeIcons.boxOpen.data,
            label: 'New product',
            route: RoutePaths.products,
          ),
          _QuickActionButton(
            icon: FontAwesomeIcons.fileInvoiceDollar.data,
            label: 'New estimate',
            route: RoutePaths.estimates,
          ),
          _QuickActionButton(
            icon: FontAwesomeIcons.wallet.data,
            label: 'Record income',
            route: RoutePaths.incomes,
          ),
          _QuickActionButton(
            icon: FontAwesomeIcons.receipt.data,
            label: 'Record expense',
            route: RoutePaths.expenses,
          ),
        ],
      ),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.icon,
    required this.label,
    required this.route,
  });

  final IconData icon;
  final String label;
  final String route;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => context.go('$route?create=1'),
      icon: Icon(icon, size: 13),
      label: Text(trText(label)),
    );
  }
}

class _IncomeTimelineDialog extends StatelessWidget {
  _IncomeTimelineDialog({
    required this.incomes,
    required this.customers,
    required this.estimates,
  });

  final List<Income> incomes;
  final Map<String, Customer> customers;
  final Map<String, SalesDocument> estimates;

  @override
  Widget build(BuildContext context) {
    return _FilterableIncomeTimelineDialog(
      incomes: incomes,
      customers: customers,
      estimates: estimates,
    );
  }
}

class _ExpenseTimelineDialog extends StatelessWidget {
  _ExpenseTimelineDialog({required this.expenses, required this.categories});

  final List<Expense> expenses;
  final Map<String, ExpenseCategory> categories;

  @override
  Widget build(BuildContext context) {
    return _FilterableExpenseTimelineDialog(
      expenses: expenses,
      categories: categories,
    );
  }
}

class _FilterableIncomeTimelineDialog extends StatefulWidget {
  _FilterableIncomeTimelineDialog({
    required this.incomes,
    required this.customers,
    required this.estimates,
  });

  final List<Income> incomes;
  final Map<String, Customer> customers;
  final Map<String, SalesDocument> estimates;

  @override
  State<_FilterableIncomeTimelineDialog> createState() =>
      _FilterableIncomeTimelineDialogState();
}

class _FilterableIncomeTimelineDialogState
    extends State<_FilterableIncomeTimelineDialog> {
  String _query = '';
  DateTimeRange? _selectedRange;

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.incomes]
      ..sort((a, b) => b.date.compareTo(a.date));
    final filtered = sorted.where((item) {
      if (_selectedRange != null && !_inDateRange(item.date, _selectedRange!)) {
        return false;
      }
      return _matchesQuery(_query, [
        widget.customers[item.customerId]?.name ?? item.customerId,
        widget.estimates[item.estimateId]?.folio ?? item.estimateId,
        _paymentMethodLabel(item.paymentMethod),
        item.reference,
        item.notes,
        _recurrenceSummary(item.recurring, item.recurrence, item.daysWeek),
      ]);
    }).toList();

    return _TimelineShell(
      searchHint: 'Filter by customer, invoice, reference or method',
      query: _query,
      onQueryChanged: (value) => setState(() => _query = value),
      rangeLabel: _selectedRange == null
          ? trText('Entire current range')
          : _rangeLabel(_selectedRange!),
      onPickRange: sorted.isEmpty ? null : () => _pickRange(sorted),
      onClearRange: _selectedRange == null
          ? null
          : () => setState(() => _selectedRange = null),
      summaryLabel: '${filtered.length} of ${sorted.length} income entries',
      emptyLabel: 'No income entries match the filter.',
      children: filtered
          .map(
            (item) => _TimelineRow(
              color: AppColors.success,
              leading: FinanceIconAvatar(
                iconKey: item.iconKey,
                size: 38,
                iconColor: AppColors.success,
              ),
              title: widget.customers[item.customerId]?.name ?? item.customerId,
              amount: formatMoney(item.amount),
              operationLabel:
                  'Income via ${_paymentMethodLabel(item.paymentMethod)}',
              timestampLabel: _dateTimeLabel(item.date),
              detailLines: [
                'Quote ${widget.estimates[item.estimateId]?.folio ?? item.estimateId}',
                '${trText('Referencia')} ${item.reference.isEmpty ? trText('no reference') : item.reference}',
                _recurrenceSummary(
                  item.recurring,
                  item.recurrence,
                  item.daysWeek,
                ),
                if (item.notes.isNotEmpty) '${trText('Notas')} ${item.notes}',
              ],
            ),
          )
          .toList(),
    );
  }

  Future<void> _pickRange(List<Income> sorted) async {
    final picked = await _showAppDateRangePicker(
      context,
      initialRange:
          _selectedRange ??
          DateTimeRange(
            start: _startOfDay(sorted.last.date),
            end: _endOfDay(sorted.first.date),
          ),
      firstDate: _startOfDay(sorted.last.date),
      lastDate: _endOfDay(sorted.first.date),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedRange = DateTimeRange(
        start: _startOfDay(picked.start),
        end: _endOfDay(picked.end),
      );
    });
  }
}

class _FilterableExpenseTimelineDialog extends StatefulWidget {
  _FilterableExpenseTimelineDialog({
    required this.expenses,
    required this.categories,
  });

  final List<Expense> expenses;
  final Map<String, ExpenseCategory> categories;

  @override
  State<_FilterableExpenseTimelineDialog> createState() =>
      _FilterableExpenseTimelineDialogState();
}

class _FilterableExpenseTimelineDialogState
    extends State<_FilterableExpenseTimelineDialog> {
  String _query = '';
  DateTimeRange? _selectedRange;

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.expenses]
      ..sort((a, b) => b.date.compareTo(a.date));
    final filtered = sorted.where((item) {
      if (_selectedRange != null && !_inDateRange(item.date, _selectedRange!)) {
        return false;
      }
      return _matchesQuery(_query, [
        widget.categories[item.expenseCategoryId]?.name ??
            item.expenseCategoryId,
        item.vendor,
        item.description,
        item.reference,
        item.notes,
        _recurrenceSummary(item.recurring, item.recurrence, item.daysWeek),
      ]);
    }).toList();

    return _TimelineShell(
      searchHint: 'Filter by category, vendor, reference or description',
      query: _query,
      onQueryChanged: (value) => setState(() => _query = value),
      rangeLabel: _selectedRange == null
          ? trText('Entire current range')
          : _rangeLabel(_selectedRange!),
      onPickRange: sorted.isEmpty ? null : () => _pickRange(sorted),
      onClearRange: _selectedRange == null
          ? null
          : () => setState(() => _selectedRange = null),
      summaryLabel: '${filtered.length} of ${sorted.length} expense entries',
      emptyLabel: 'No expense entries match the filter.',
      children: filtered
          .map(
            (item) => _TimelineRow(
              color: AppColors.error,
              leading: FinanceIconAvatar(
                iconKey: item.iconKey,
                size: 38,
                iconColor: AppColors.error,
              ),
              title:
                  widget.categories[item.expenseCategoryId]?.name ??
                  item.expenseCategoryId,
              amount: formatMoney(item.amount),
              operationLabel: item.vendor.isEmpty
                  ? trText('Registered expense')
                  : 'Expense with ${item.vendor}',
              timestampLabel: _dateTimeLabel(item.date),
              detailLines: [
                item.description,
                '${trText('Referencia')} ${item.reference.isEmpty ? trText('no reference') : item.reference}',
                _recurrenceSummary(
                  item.recurring,
                  item.recurrence,
                  item.daysWeek,
                ),
                if (item.notes.isNotEmpty) '${trText('Notas')} ${item.notes}',
              ],
            ),
          )
          .toList(),
    );
  }

  Future<void> _pickRange(List<Expense> sorted) async {
    final picked = await _showAppDateRangePicker(
      context,
      initialRange:
          _selectedRange ??
          DateTimeRange(
            start: _startOfDay(sorted.last.date),
            end: _endOfDay(sorted.first.date),
          ),
      firstDate: _startOfDay(sorted.last.date),
      lastDate: _endOfDay(sorted.first.date),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedRange = DateTimeRange(
        start: _startOfDay(picked.start),
        end: _endOfDay(picked.end),
      );
    });
  }
}

class _ApprovedEstimateTimelineDialog extends StatelessWidget {
  _ApprovedEstimateTimelineDialog({required this.items});

  final List<_ApprovedEstimateUtilityDetail> items;

  @override
  Widget build(BuildContext context) {
    return _FilterableApprovedEstimateTimelineDialog(items: items);
  }
}

class _FilterableApprovedEstimateTimelineDialog extends StatefulWidget {
  _FilterableApprovedEstimateTimelineDialog({required this.items});

  final List<_ApprovedEstimateUtilityDetail> items;

  @override
  State<_FilterableApprovedEstimateTimelineDialog> createState() =>
      _FilterableApprovedEstimateTimelineDialogState();
}

class _FilterableApprovedEstimateTimelineDialogState
    extends State<_FilterableApprovedEstimateTimelineDialog> {
  String _query = '';
  DateTimeRange? _selectedRange;

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.items]..sort((a, b) => b.date.compareTo(a.date));
    final filtered = sorted.where((item) {
      if (_selectedRange != null && !_inDateRange(item.date, _selectedRange!)) {
        return false;
      }
      return _matchesQuery(_query, [
        item.folio,
        item.clientName,
        formatMoney(item.total),
        formatMoney(item.utility),
      ]);
    }).toList();

    return _TimelineShell(
      searchHint: 'Filter by customer, number or amount',
      query: _query,
      onQueryChanged: (value) => setState(() => _query = value),
      rangeLabel: _selectedRange == null
          ? trText('Entire current range')
          : _rangeLabel(_selectedRange!),
      onPickRange: sorted.isEmpty ? null : () => _pickRange(sorted),
      onClearRange: _selectedRange == null
          ? null
          : () => setState(() => _selectedRange = null),
      summaryLabel: '${filtered.length} of ${sorted.length} accepted estimates',
      emptyLabel: 'No approved quotes match the filter.',
      children: filtered
          .map(
            (item) => _TimelineRow(
              color: AppColors.primary,
              leading: SizedBox(
                width: 38,
                height: 38,
                child: Icon(
                  Icons.request_quote_rounded,
                  color: AppColors.primary,
                  size: 22,
                ),
              ),
              title: item.clientName,
              amount: formatMoney(item.total),
              operationLabel: 'Accepted estimate ${item.folio}',
              timestampLabel: _dateTimeLabel(item.date),
              detailLines: [
                'Profit ${formatMoney(item.utility)} • Margin ${item.margin.toStringAsFixed(1)}%',
                '${trText('Costo estimado')} ${formatMoney(item.cost)}',
                '${trText('Partidas')} ${item.lines}',
              ],
            ),
          )
          .toList(),
    );
  }

  Future<void> _pickRange(List<_ApprovedEstimateUtilityDetail> sorted) async {
    final picked = await _showAppDateRangePicker(
      context,
      initialRange:
          _selectedRange ??
          DateTimeRange(
            start: _startOfDay(sorted.last.date),
            end: _endOfDay(sorted.first.date),
          ),
      firstDate: _startOfDay(sorted.last.date),
      lastDate: _endOfDay(sorted.first.date),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedRange = DateTimeRange(
        start: _startOfDay(picked.start),
        end: _endOfDay(picked.end),
      );
    });
  }
}

class _TimelineShell extends StatelessWidget {
  _TimelineShell({
    required this.searchHint,
    required this.query,
    required this.onQueryChanged,
    required this.rangeLabel,
    required this.onPickRange,
    required this.summaryLabel,
    required this.emptyLabel,
    required this.children,
    this.onClearRange,
  });

  final String searchHint;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final String rangeLabel;
  final VoidCallback? onPickRange;
  final VoidCallback? onClearRange;
  final String summaryLabel;
  final String emptyLabel;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final listContent = children.isEmpty
        ? Center(
            child: Text(
              query.isEmpty ? trText(emptyLabel) : 'No results for "$query".',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        : ListView.separated(
            itemCount: children.length,
            separatorBuilder: (_, __) => SizedBox(height: 10),
            itemBuilder: (context, index) => children[index],
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 860;
        final boundedHeight = constraints.maxHeight.isFinite;
        return Column(
          mainAxisSize: boundedHeight ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (narrow) ...[
              SearchField(hint: searchHint, onChanged: onQueryChanged),
              SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: onPickRange,
                    icon: Icon(Icons.date_range_rounded, size: 18),
                    label: Text(trText(rangeLabel)),
                  ),
                  if (onClearRange != null)
                    TextButton(
                      onPressed: onClearRange,
                      child: Text(trText('Clear range')),
                    ),
                ],
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: SearchField(
                      hint: searchHint,
                      onChanged: onQueryChanged,
                    ),
                  ),
                  SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: onPickRange,
                    icon: Icon(Icons.date_range_rounded, size: 18),
                    label: Text(trText(rangeLabel)),
                  ),
                  if (onClearRange != null) SizedBox(width: 6),
                  if (onClearRange != null)
                    TextButton(
                      onPressed: onClearRange,
                      child: Text(trText('Clear range')),
                    ),
                ],
              ),
            SizedBox(height: 12),
            Text(
              trText(summaryLabel),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
            SizedBox(height: 14),
            if (boundedHeight)
              Expanded(child: listContent)
            else
              SizedBox(height: 420, child: listContent),
          ],
        );
      },
    );
  }
}

class _TimelineRow extends StatelessWidget {
  _TimelineRow({
    required this.color,
    required this.leading,
    required this.title,
    required this.amount,
    required this.operationLabel,
    required this.timestampLabel,
    required this.detailLines,
  });

  final Color color;
  final Widget leading;
  final String title;
  final String amount;
  final String operationLabel;
  final String timestampLabel;
  final List<String> detailLines;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            leading,
            Container(
              width: 2,
              height: 74,
              margin: EdgeInsets.symmetric(vertical: 6),
              color: AppColors.border,
            ),
          ],
        ),
        SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trText(title),
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            trText(operationLabel),
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            trText(timestampLabel),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 12),
                    Container(
                      padding: EdgeInsets.zero,
                      decoration: BoxDecoration(color: Colors.transparent),
                      child: Text(
                        amount,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10),
                ...detailLines
                    .where((line) => line.trim().isNotEmpty)
                    .map(
                      (line) => Padding(
                        padding: EdgeInsets.only(bottom: 4),
                        child: Text(
                          trText(line),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TopProductsUtilityPanel extends StatelessWidget {
  _TopProductsUtilityPanel({required this.items});

  final List<_ProductUtilityItem> items;

  // Pro: shown blurred under an upgrade card on Free.
  @override
  Widget build(BuildContext context) => ProGate(
    feature: ProFeature.advancedDashboard,
    compact: true,
    child: _buildPanel(context),
  );

  Widget _buildPanel(BuildContext context) {
    final visible = items.take(4).toList();
    return SectionCard(
      title: 'Top products by profit',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (visible.isEmpty)
            InlineEmptyMessage()
          else
            SizedBox(
              height: 250,
              child: BarChart(
                BarChartData(
                  maxY:
                      visible.map((item) => item.utility).reduce(math.max) *
                      1.18,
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
                          if (index < 0 || index >= visible.length) {
                            return SizedBox.shrink();
                          }
                          return Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              visible[index].shortLabel,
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
                  barGroups: List.generate(
                    visible.length,
                    (index) => BarChartGroupData(
                      x: index,
                      barRods: [
                        BarChartRodData(
                          toY: visible[index].utility,
                          color: AppColors.primary,
                          width: 20,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ],
                    ),
                  ),
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => AppColors.ink,
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        return BarTooltipItem(
                          formatMoney(rod.toY),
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

class _ClientProfitabilityPanel extends StatelessWidget {
  _ClientProfitabilityPanel({required this.items});

  final List<_ClientProfitabilityItem> items;

  // Pro: shown blurred under an upgrade card on Free.
  @override
  Widget build(BuildContext context) => ProGate(
    feature: ProFeature.advancedDashboard,
    compact: true,
    child: _buildPanel(context),
  );

  Widget _buildPanel(BuildContext context) {
    final visible = items.take(4).toList();
    return SectionCard(
      title: 'Customer profitability',
      trailing: _TopChip(
        icon: FontAwesomeIcons.handshakeAngle.data,
        label: 'Key customers',
      ),
      child: visible.isEmpty
          ? InlineEmptyMessage()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(
                    'We show only the customers with the best confirmed profit to keep the analysis readable.',
                  ),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                  ),
                ),
                SizedBox(height: 14),
                for (var index = 0; index < visible.length; index++) ...[
                  _ClientProfitabilityTile(item: visible[index], index: index),
                  if (index != visible.length - 1) SizedBox(height: 10),
                ],
              ],
            ),
    );
  }
}

class _ClientProfitabilityTile extends StatelessWidget {
  _ClientProfitabilityTile({required this.item, required this.index});

  final _ClientProfitabilityItem item;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              rankingMedalIcon(index),
              if (index < 3) SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.clientName,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.zero,
                decoration: BoxDecoration(color: Colors.transparent),
                child: Text(
                  '${item.margin.toStringAsFixed(1)}% margin',
                  style: TextStyle(
                    color: item.marginColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _ClientMetricTag(
                label: trText('Income'),
                value: formatMoney(item.revenue),
              ),
              _ClientMetricTag(
                label: trText('Cost'),
                value: formatMoney(item.cost),
              ),
              _ClientMetricTag(
                label: trText('Frequency'),
                value: item.frequencyLabel,
                accent: AppColors.primary,
              ),
            ],
          ),
          SizedBox(height: 10),
          Text(
            'Confirmed profit ${formatMoney(item.utility)} across ${item.purchaseCount} accepted estimates.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClientMetricTag extends StatelessWidget {
  _ClientMetricTag({required this.label, required this.value, this.accent});

  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            trText(label),
            style: TextStyle(
              color: AppColors.textMuted,
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
          SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              color: accent ?? AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _IncomeConcentrationPanel extends StatelessWidget {
  _IncomeConcentrationPanel({required this.summary});

  final _IncomeConcentrationSummary summary;

  // Pro: shown blurred under an upgrade card on Free.
  @override
  Widget build(BuildContext context) => ProGate(
    feature: ProFeature.advancedDashboard,
    compact: true,
    child: _buildPanel(context),
  );

  Widget _buildPanel(BuildContext context) {
    return SectionCard(
      title: 'Income concentration',
      trailing: _TopChip(
        icon: FontAwesomeIcons.chartPie.data,
        label: 'Dependency',
      ),
      child: summary.totalIncome <= 0
          ? InlineEmptyMessage()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(
                    'We summarize exposure to a few customers with two clear indicators to keep the reading focused.',
                  ),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                  ),
                ),
                SizedBox(height: 14),
                _ShareIndicator(
                  label: trText('Top 3 customers'),
                  share: summary.top3Share,
                  accent: summary.dependencyColor,
                ),
                SizedBox(height: 12),
                _ShareIndicator(
                  label: trText('Top 5 customers'),
                  share: summary.top5Share,
                  accent: AppColors.primary,
                ),
                SizedBox(height: 14),
                Text(
                  trText(
                    '${summary.dependencyLabel}. ${summary.dependencyNarrative}',
                  ),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
                SizedBox(height: 14),
                for (
                  var index = 0;
                  index < summary.leadingClients.length;
                  index++
                ) ...[
                  _IncomeShareRow(item: summary.leadingClients[index]),
                  if (index != summary.leadingClients.length - 1)
                    SizedBox(height: 10),
                ],
              ],
            ),
    );
  }
}

class _ShareIndicator extends StatelessWidget {
  _ShareIndicator({
    required this.label,
    required this.share,
    required this.accent,
  });

  final String label;
  final double share;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final clamped = share.clamp(0.0, 1.0).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                trText(label),
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ),
            Text(
              '${(clamped * 100).toStringAsFixed(0)}%',
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ],
        ),
        SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: clamped),
            duration: Duration(milliseconds: 560),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) {
              return LinearProgressIndicator(
                value: value,
                minHeight: 10,
                backgroundColor: AppColors.border,
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _IncomeShareRow extends StatelessWidget {
  _IncomeShareRow({required this.item});

  final _IncomeShareClient item;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              item.clientName,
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
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          SizedBox(width: 12),
          Text(
            '${(item.share * 100).toStringAsFixed(0)}%',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

LineChartData _lineChartData({
  required List<String> labels,
  required List<double> values,
  required Color color,
  required bool currency,
}) {
  final maxY = values.isEmpty ? 10.0 : values.reduce(math.max) * 1.18;

  return LineChartData(
    minY: 0,
    maxY: maxY <= 0 ? 10.0 : maxY.toDouble(),
    gridData: FlGridData(
      show: true,
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) =>
          FlLine(color: AppColors.border, strokeWidth: 1, dashArray: [3, 5]),
    ),
    borderData: FlBorderData(show: false),
    titlesData: FlTitlesData(
      topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 56,
          getTitlesWidget: (value, meta) => hideOffGridAxisLabel(value, meta)
              ? const SizedBox.shrink()
              : Text(
                  currency ? formatMoneyAxis(value) : value.toStringAsFixed(1),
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
            if (index < 0 || index >= labels.length) {
              return SizedBox.shrink();
            }
            if (!shouldShowChartLabel(index, labels.length, maxLabels: 4)) {
              return SizedBox.shrink();
            }
            return Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                labels[index],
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
      LineChartBarData(
        spots: List.generate(
          values.length,
          (index) => FlSpot(index.toDouble(), values[index]),
        ),
        isCurved: true,
        preventCurveOverShooting: true,
        color: color,
        barWidth: 2,
        dotData: FlDotData(show: false),
        belowBarData: BarAreaData(
          show: true,
          color: color.withValues(alpha: 0.10),
        ),
      ),
    ],
    lineTouchData: LineTouchData(
      handleBuiltInTouches: true,
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (_) => AppColors.ink,
        getTooltipItems: (spots) => spots
            .map(
              (spot) => LineTooltipItem(
                currency ? formatMoney(spot.y) : spot.y.toStringAsFixed(1),
                TextStyle(color: AppColors.white, fontWeight: FontWeight.w700),
              ),
            )
            .toList(),
      ),
    ),
  );
}

(List<double>, List<String>) _buildWeeklySeries(
  List<(DateTime, double)> source, {
  required DateTimeRange range,
}) {
  final start = _startOfDay(range.start);
  final end = _endOfDay(range.end);
  final values = List<double>.filled(8, 0);
  final labels = List<String>.filled(8, '');
  final formatter = DateFormat('MMM d', currentIntlLocale());
  final totalDays = math.max(1, end.difference(start).inDays + 1);
  final bucketSize = math.max(1, (totalDays / values.length).ceil());

  for (var index = 0; index < 8; index++) {
    final bucketStart = start.add(Duration(days: index * bucketSize));
    labels[index] = formatter.format(
      bucketStart.isAfter(end) ? end : bucketStart,
    );
  }

  for (final item in source) {
    if (!_inDateRange(item.$1, range)) continue;
    final diff = item.$1.difference(start).inDays;
    if (diff < 0) continue;
    final bucket = math.min(values.length - 1, diff ~/ bucketSize);
    if (bucket >= 0 && bucket < values.length) {
      values[bucket] += item.$2;
    }
  }

  return (values, labels);
}

(List<double>, List<double>) _buildUtilitySeries({
  required DateTimeRange range,
  required List<DocumentLine> details,
  required Map<String, SalesDocument> estimates,
  required Map<String, Product> products,
}) {
  final start = _startOfDay(range.start);
  final end = _endOfDay(range.end);
  final utility = List<double>.filled(8, 0);
  final revenue = List<double>.filled(8, 0);
  final totalDays = math.max(1, end.difference(start).inDays + 1);
  final bucketSize = math.max(1, (totalDays / utility.length).ceil());

  for (final item in details) {
    final estimate = estimates[item.estimateId];
    if (estimate == null) continue;
    if (!estimate.status.isClosedWon) continue;
    if (!_inDateRange(estimate.issueDate, range)) continue;
    final diff = estimate.issueDate.difference(start).inDays;
    if (diff < 0) continue;
    final bucket = math.min(utility.length - 1, diff ~/ bucketSize);
    if (bucket < 0 || bucket >= utility.length) continue;
    final product = products[item.productId];
    final cost = (product?.cost ?? 0) * item.quantity;
    final profitLine = item.amount - cost;
    utility[bucket] += profitLine;
    revenue[bucket] += item.amount;
  }

  return (utility, revenue);
}

List<_ProductUtilityItem> _topProductsByUtility({
  required List<DocumentLine> details,
  required Map<String, Product> products,
  required Map<String, SalesDocument> estimates,
}) {
  final map = <String, _MutableProductUtility>{};
  for (final item in details) {
    final estimate = estimates[item.estimateId];
    if (estimate == null || !estimate.status.isClosedWon) {
      continue;
    }
    final product = products[item.productId];
    final key = item.productId;
    final current = map.putIfAbsent(
      key,
      () => _MutableProductUtility(name: product?.name ?? item.concept),
    );
    final cost = (product?.cost ?? 0) * item.quantity;
    current.utility += item.amount - cost;
  }

  return map.values
      .map(
        (item) => _ProductUtilityItem(name: item.name, utility: item.utility),
      )
      .toList()
    ..sort((a, b) => b.utility.compareTo(a.utility));
}

List<_ApprovedEstimateUtilityDetail> _buildApprovedEstimateUtilityDetails({
  required List<DocumentLine> details,
  required Map<String, SalesDocument> estimates,
  required Map<String, Product> products,
  required Map<String, Customer> customers,
}) {
  final grouped = <String, _MutableEstimateUtility>{};

  for (final item in details) {
    final estimate = estimates[item.estimateId];
    if (estimate == null || !estimate.status.isClosedWon) {
      continue;
    }

    final current = grouped.putIfAbsent(
      estimate.id,
      () => _MutableEstimateUtility(
        clientId: estimate.customerId,
        folio: estimate.folio,
        clientName: customers[estimate.customerId]?.name ?? estimate.customerId,
        date: estimate.issueDate,
      ),
    );

    final cost = (products[item.productId]?.cost ?? 0) * item.quantity;
    current.cost += cost;
    current.revenue += item.amount;
    current.lines += 1;
  }

  return grouped.values
      .map(
        (item) => _ApprovedEstimateUtilityDetail(
          clientId: item.clientId,
          folio: item.folio,
          clientName: item.clientName,
          date: item.date,
          total: item.revenue,
          cost: item.cost,
          utility: item.revenue - item.cost,
          lines: item.lines,
        ),
      )
      .toList()
    ..sort((a, b) => b.date.compareTo(a.date));
}

List<_EstimateProbabilityItem> _buildEstimateProbabilityItems({
  required List<SalesDocument> estimates,
  required Map<String, Customer> customers,
}) {
  final now = DateTime.now();
  return estimates
      .map(
        (estimate) => _EstimateProbabilityItem(
          folio: estimate.folio,
          clientName:
              customers[estimate.customerId]?.name ?? estimate.customerId,
          date: estimate.issueDate,
          total: estimate.total,
          probability: _estimateCloseProbability(estimate, now),
          status: estimate.status,
        ),
      )
      .toList();
}

double _estimateCloseProbability(SalesDocument estimate, DateTime now) {
  switch (estimate.status) {
    case DocumentStatus.accepted:
    case DocumentStatus.converted:
    case DocumentStatus.paid:
      return 1.0;
    case DocumentStatus.declined:
    case DocumentStatus.expired:
    case DocumentStatus.voided:
      return 0.06;
    default:
      break;
  }

  var probability = estimate.status == DocumentStatus.sent ? 0.64 : 0.34;
  final daysSinceEmission = now.difference(estimate.issueDate).inDays;
  final daysUntilExpiration = estimate.dueDate.difference(now).inDays;

  if (daysSinceEmission <= 4) probability += 0.08;
  if (daysSinceEmission >= 12) probability -= 0.06;
  if (daysUntilExpiration <= 3) probability += 0.05;
  if (daysUntilExpiration < 0) probability -= 0.18;
  if (estimate.total >= 6000 && estimate.total <= 16000) {
    probability += 0.03;
  }
  if (estimate.total > 22000) probability -= 0.04;

  return probability.clamp(0.08, 0.96).toDouble();
}

List<_ClientProfitabilityItem> _buildClientProfitabilityItems({
  required List<_ApprovedEstimateUtilityDetail> estimates,
  required Map<String, Customer> customers,
}) {
  final grouped = <String, _MutableClientProfitability>{};

  for (final estimate in estimates) {
    final current = grouped.putIfAbsent(
      estimate.clientId,
      () => _MutableClientProfitability(
        clientId: estimate.clientId,
        clientName: customers[estimate.clientId]?.name ?? estimate.clientName,
      ),
    );
    current.revenue += estimate.total;
    current.cost += estimate.cost;
    current.purchaseCount += 1;
  }

  return grouped.values
      .map(
        (item) => _ClientProfitabilityItem(
          clientId: item.clientId,
          clientName: item.clientName,
          revenue: item.revenue,
          cost: item.cost,
          purchaseCount: item.purchaseCount,
        ),
      )
      .toList()
    ..sort((a, b) => b.utility.compareTo(a.utility));
}

_IncomeConcentrationSummary _buildIncomeConcentrationSummary({
  required List<Income> incomes,
  required Map<String, Customer> customers,
}) {
  final totals = <String, double>{};
  var totalIncome = 0.0;

  for (final income in incomes) {
    totals.update(
      income.customerId,
      (value) => value + income.amount,
      ifAbsent: () => income.amount,
    );
    totalIncome += income.amount;
  }

  final ranked = totals.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final leadingClients = ranked
      .take(3)
      .map(
        (entry) => _IncomeShareClient(
          clientName: customers[entry.key]?.name ?? entry.key,
          amount: entry.value,
          share: totalIncome == 0 ? 0 : entry.value / totalIncome,
        ),
      )
      .toList();
  final top3Share = totalIncome == 0
      ? 0.0
      : ranked.take(3).fold<double>(0, (sum, item) => sum + item.value) /
            totalIncome;
  final top5Share = totalIncome == 0
      ? 0.0
      : ranked.take(5).fold<double>(0, (sum, item) => sum + item.value) /
            totalIncome;

  return _IncomeConcentrationSummary(
    totalIncome: totalIncome,
    top3Share: top3Share,
    top5Share: top5Share,
    leadingClients: leadingClients,
  );
}

String _deltaLabel(List<double> series) {
  if (series.length < 2) return trText('No previous-period data.');
  final current = series.last;
  final previous = series[series.length - 2];
  if (previous == 0) return trText('No previous-period data.');
  final delta = ((current - previous) / previous) * 100;
  final arrow = delta >= 0 ? '↑' : '↓';
  final value = delta.abs().toStringAsFixed(0);
  return '$arrow ${delta >= 0 ? '+' : '-'}$value% ${trText('vs periodo anterior')}';
}

String _paymentMethodLabel(PaymentMethod method) => trText(method.label);

class _ProductUtilityItem {
  _ProductUtilityItem({required this.name, required this.utility});

  final String name;
  final double utility;

  String get shortLabel =>
      name.length <= 10 ? name : '${name.substring(0, 10)}...';
}

class _MutableProductUtility {
  _MutableProductUtility({required this.name});

  final String name;
  double utility = 0;
}

class _ApprovedEstimateUtilityDetail {
  _ApprovedEstimateUtilityDetail({
    required this.clientId,
    required this.folio,
    required this.clientName,
    required this.date,
    required this.total,
    required this.cost,
    required this.utility,
    required this.lines,
  });

  final String clientId;
  final String folio;
  final String clientName;
  final DateTime date;
  final double total;
  final double cost;
  final double utility;
  final int lines;

  double get margin => total == 0 ? 0 : (utility / total) * 100;
}

class _MutableEstimateUtility {
  _MutableEstimateUtility({
    required this.clientId,
    required this.folio,
    required this.clientName,
    required this.date,
  });

  final String clientId;
  final String folio;
  final String clientName;
  final DateTime date;
  double revenue = 0;
  double cost = 0;
  int lines = 0;
}

class _EstimateProbabilityItem {
  _EstimateProbabilityItem({
    required this.folio,
    required this.clientName,
    required this.date,
    required this.total,
    required this.probability,
    required this.status,
  });

  final String folio;
  final String clientName;
  final DateTime date;
  final double total;
  final double probability;
  final DocumentStatus status;

  double get expectedRevenue => total * probability;
  bool get approved => status.isClosedWon;
}

class _MutableClientProfitability {
  _MutableClientProfitability({
    required this.clientId,
    required this.clientName,
  });

  final String clientId;
  final String clientName;
  double revenue = 0;
  double cost = 0;
  int purchaseCount = 0;
}

class _ClientProfitabilityItem {
  _ClientProfitabilityItem({
    required this.clientId,
    required this.clientName,
    required this.revenue,
    required this.cost,
    required this.purchaseCount,
  });

  final String clientId;
  final String clientName;
  final double revenue;
  final double cost;
  final int purchaseCount;

  double get utility => revenue - cost;
  double get margin => revenue == 0 ? 0 : (utility / revenue) * 100;
  Color get marginColor => margin >= 35
      ? AppColors.success
      : margin >= 18
      ? AppColors.warning
      : AppColors.error;
  String get frequencyLabel {
    if (purchaseCount >= 4) return trText('High');
    if (purchaseCount >= 2) return trText('Medium');
    return trText('Occasional');
  }
}

class _IncomeConcentrationSummary {
  _IncomeConcentrationSummary({
    required this.totalIncome,
    required this.top3Share,
    required this.top5Share,
    required this.leadingClients,
  });

  final double totalIncome;
  final double top3Share;
  final double top5Share;
  final List<_IncomeShareClient> leadingClients;

  String get dependencyLabel {
    if (top3Share >= 0.68) return trText('High dependency');
    if (top3Share >= 0.5) return trText('Moderate dependency');
    return trText('Healthy dependency');
  }

  String get dependencyNarrative {
    if (top3Share >= 0.68) {
      return trText(
        'It is advisable to diversify the pipeline to avoid exposure to only a few customers.',
      );
    }
    if (top3Share >= 0.5) {
      return trText(
        'There is visible concentration, but there is still room to balance the portfolio.',
      );
    }
    return trText(
      'The distribution looks balanced and reduces commercial risk.',
    );
  }

  Color get dependencyColor => top3Share >= 0.68
      ? AppColors.error
      : top3Share >= 0.5
      ? AppColors.warning
      : AppColors.success;
}

class _IncomeShareClient {
  _IncomeShareClient({
    required this.clientName,
    required this.amount,
    required this.share,
  });

  final String clientName;
  final double amount;
  final double share;
}

String _dateTimeLabel(DateTime value) {
  return DateFormat('MM/dd/yyyy • h:mm a', currentIntlLocale()).format(value);
}

String _rangeLabel(DateTimeRange range) {
  return '${DateFormat('MMM d, yyyy', currentIntlLocale()).format(range.start)} - ${DateFormat('MMM d, yyyy', currentIntlLocale()).format(range.end)}';
}

String _recurrenceSummary(
  bool recurring,
  RecurrenceFrequency frequency,
  List<int> daysWeek,
) {
  if (!recurring || frequency == RecurrenceFrequency.none) {
    return trText('One-time operation');
  }
  if (frequency == RecurrenceFrequency.weekdays) {
    return '${trText('Recurrente')} ${weekdaySummary(daysWeek)}';
  }
  return '${trText('Recurrente')} ${trText(frequency.label)}';
}

bool _matchesQuery(String query, Iterable<String> values) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  return values.any((value) => value.toLowerCase().contains(normalized));
}

bool _inDateRange(DateTime value, DateTimeRange range) {
  final current = value;
  return !current.isBefore(_startOfDay(range.start)) &&
      !current.isAfter(_endOfDay(range.end));
}

DateTime _startOfDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime _endOfDay(DateTime value) =>
    DateTime(value.year, value.month, value.day, 23, 59, 59, 999);

Future<DateTimeRange?> _showAppDateRangePicker(
  BuildContext context, {
  required DateTimeRange initialRange,
  DateTime? firstDate,
  DateTime? lastDate,
}) {
  final now = DateTime.now();
  return showDateRangePicker(
    context: context,
    initialDateRange: DateTimeRange(
      start: _startOfDay(initialRange.start),
      end: _endOfDay(initialRange.end),
    ),
    firstDate: firstDate ?? DateTime(now.year - 5, 1, 1),
    lastDate: lastDate ?? DateTime(now.year + 2, 12, 31),
    helpText: trText('Select a range'),
    cancelText: trText('Cancel'),
    confirmText: trText('Apply'),
    saveText: trText('Apply'),
    locale: currentAppLocale(),
  );
}
