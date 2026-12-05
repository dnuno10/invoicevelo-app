import 'dart:math' as math;

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/expenses/application/expenses_controller.dart';
import 'package:invoicevelo/features/incomes/application/incomes_controller.dart';
import 'package:invoicevelo/features/vendors/application/vendors_controller.dart';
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

class ExpensesPage extends ConsumerStatefulWidget {
  ExpensesPage({super.key});

  @override
  ConsumerState<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends ConsumerState<ExpensesPage> {
  bool _handledCreateRoute = false;
  bool _showProjection = false;
  bool _isProcessingRecurring = false;
  _ProjectionOption _selectedProjection = expenseProjectionOptions[2];
  DateTimeRange? _selectedDateRange;
  final Set<String> _selectedExpenseIds = <String>{};
  String _categoryFilter = filterAllId;
  String _vendorFilter = filterAllId;
  String _dateFilter = dateFilterAll;

  Future<void> _pickDateRange(List<Expense> expenses) async {
    if (expenses.isEmpty) return;
    final orderedDates = expenses.map((item) => item.date).toList()..sort();
    final firstDate = DateUtils.dateOnly(orderedDates.first);
    final lastDate = DateUtils.dateOnly(orderedDates.last);
    final defaultStart = DateUtils.dateOnly(
      lastDate.subtract(Duration(days: 49)),
    );
    final initialRange =
        _selectedDateRange ??
        DateTimeRange(
          start: defaultStart.isBefore(firstDate) ? firstDate : defaultStart,
          end: lastDate,
        );

    final picked = await showDateRangePicker(
      context: context,
      firstDate: firstDate,
      lastDate: lastDate,
      initialDateRange: initialRange,
      currentDate: lastDate,
      helpText: trText('Select the range'),
      saveText: trText('Apply'),
      locale: currentAppLocale(),
    );
    if (picked == null) return;
    setState(() => _selectedDateRange = picked);
  }

  @override
  Widget build(BuildContext context) {
    final expensesAsync = ref.watch(expensesControllerProvider);
    final recurringItemsAsync = ref.watch(recurringExpensesControllerProvider);
    final shouldCreate =
        GoRouterState.of(context).uri.queryParameters['create'] == '1';

    if (!shouldCreate) {
      _handledCreateRoute = false;
    } else if (!_handledCreateRoute) {
      _handledCreateRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openForm(context);
        if (mounted) {
          context.go(RoutePaths.expenses);
        }
      });
    }

    return expensesAsync.when(
      loading: () => ListView(
        children: [
          PageHeader(
            title: 'Expenses',
            subtitle: '',
            actions: [
              ...buildImportExportHeaderActions(
                context,
                entityLabel: 'expense entries',
              ),
              OutlinedButton.icon(
                onPressed: _isProcessingRecurring
                    ? null
                    : () => _processRecurringExpenses(),
                icon: _isProcessingRecurring
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.sync_rounded),
                label: Text(trText('Process recurring')),
              ),
              ElevatedButton.icon(
                onPressed: () => _openForm(context),
                icon: Icon(Icons.add),
                label: Text(trText('New expense')),
              ),
            ],
          ),
          SizedBox(height: 12),
          LoadingStateWidget(message: 'Loading expenses...'),
        ],
      ),
      error: (_, __) => ListView(
        children: [
          PageHeader(
            title: 'Expenses',
            subtitle: '',
            actions: [
              ...buildImportExportHeaderActions(
                context,
                entityLabel: 'expense entries',
              ),
              OutlinedButton.icon(
                onPressed: _isProcessingRecurring
                    ? null
                    : () => _processRecurringExpenses(),
                icon: _isProcessingRecurring
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.sync_rounded),
                label: Text(trText('Process recurring')),
              ),
              ElevatedButton.icon(
                onPressed: () => _openForm(context),
                icon: Icon(Icons.add),
                label: Text(trText('New expense')),
              ),
            ],
          ),
          SizedBox(height: 12),
          ErrorStateWidget(
            message: 'Could not load expenses.',
            onRetry: () => ref.invalidate(expensesControllerProvider),
          ),
        ],
      ),
      data: (expenses) {
        if (expenses.isEmpty) {
          return ListView(
            children: [
              PageHeader(
                title: 'Expenses',
                subtitle: '',
                actions: [
                  ...buildImportExportHeaderActions(
                    context,
                    entityLabel: 'expense entries',
                  ),
                  OutlinedButton.icon(
                    onPressed: _isProcessingRecurring
                        ? null
                        : () => _processRecurringExpenses(),
                    icon: _isProcessingRecurring
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.sync_rounded),
                    label: Text(trText('Process recurring')),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openForm(context),
                    icon: Icon(Icons.add),
                    label: Text(trText('New expense')),
                  ),
                ],
              ),
              SizedBox(height: 12),
              EmptyStateWidget(
                title: 'No expenses yet',
                subtitle: 'Record your first expense to see results.',
                action: ElevatedButton.icon(
                  onPressed: () => _openForm(context),
                  icon: Icon(Icons.add),
                  label: Text(trText('New expense')),
                ),
              ),
            ],
          );
        }

        final categoriesCatalog =
            ref.watch(expenseCategoriesControllerProvider).value ??
            const <ExpenseCategory>[];
        final incomesCatalog =
            ref.watch(incomesControllerProvider).value ?? const <Income>[];
        final linkedIncomeByExpense = _incomeByLinkedExpense(incomesCatalog);
        final categories = {
          for (final item in categoriesCatalog) item.id: item,
        };
        final orderedDates = expenses.map((item) => item.date).toList()..sort();
        final lastDate = DateUtils.dateOnly(orderedDates.last);
        final firstDate = DateUtils.dateOnly(orderedDates.first);
        final defaultRange = DateTimeRange(
          start: lastDate.subtract(Duration(days: 49)).isBefore(firstDate)
              ? firstDate
              : lastDate.subtract(Duration(days: 49)),
          end: lastDate,
        );
        final activeRange = _selectedDateRange ?? defaultRange;
        final filteredExpenses = _filterExpensesByRange(expenses, activeRange);
        final totalExpenses = filteredExpenses.fold<double>(
          0,
          (sum, item) => sum + item.amount,
        );
        final totalIncomes = incomesCatalog.fold<double>(
          0,
          (sum, item) => sum + item.amount,
        );
        final profit = totalIncomes - totalExpenses;
        final margin = totalIncomes == 0 ? 0.0 : (profit / totalIncomes) * 100;
        final health = margin >= 35
            ? 'Healthy'
            : margin >= 20
            ? 'Attention'
            : 'Risk';
        final series = _buildExpenseSeriesForRange(
          filteredExpenses,
          activeRange,
        );
        final recurringItems =
            recurringItemsAsync.value ?? const <RecurringExpense>[];
        final projectedSeries = _buildProjectedExpenseSeries(
          expenses: filteredExpenses,
          recurringItems: recurringItems,
          option: _selectedProjection,
        );
        final chartValues = _showProjection
            ? projectedSeries.values
            : series.$1;
        final chartLabels = _showProjection
            ? projectedSeries.labels
            : series.$2;
        final chartTotal = _showProjection
            ? projectedSeries.total
            : totalExpenses;
        final range = _selectedDateRange == null
            ? trText('Last 8 weeks')
            : _formatDateRange(activeRange);
        final baseLabel = _selectedDateRange == null
            ? trText('Base last 8 weeks')
            : 'Base $range';
        final expensesTable = expenses.where((expense) {
          if (_categoryFilter != filterAllId &&
              expense.expenseCategoryId != _categoryFilter) {
            return false;
          }
          if (_vendorFilter != filterAllId &&
              expense.vendor.trim() != _vendorFilter) {
            return false;
          }
          return matchesDateFilter(expense.date, _dateFilter);
        }).toList();
        final rankingCategories = _expenseByCategory(expenses, categories);
        final rankingVendors = _expenseByProvider(expenses);
        final linkedExpenseTotal = expenses.fold<double>(
          0,
          (sum, expense) =>
              sum +
              (linkedIncomeByExpense.containsKey(expense.id)
                  ? expense.amount
                  : 0),
        );
        final linkedIncomeTotal = linkedIncomeByExpense.values.fold<double>(
          0,
          (sum, value) => sum + value,
        );
        final linkedDelta = linkedIncomeTotal - linkedExpenseTotal;
        final linkedCoverage = linkedExpenseTotal == 0
            ? 0.0
            : linkedIncomeTotal / linkedExpenseTotal;

        return ListView(
          children: [
            PageHeader(
              title: 'Expenses',
              subtitle: '',
              actions: [
                ...buildImportExportHeaderActions(
                  context,
                  entityLabel: 'expense entries',
                ),
                OutlinedButton.icon(
                  onPressed: _isProcessingRecurring
                      ? null
                      : () => _processRecurringExpenses(),
                  icon: _isProcessingRecurring
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.sync_rounded),
                  label: Text(trText('Process recurring')),
                ),
                ElevatedButton.icon(
                  onPressed: () => _openForm(context),
                  icon: Icon(Icons.add),
                  label: Text(trText('New expense')),
                ),
              ],
            ),
            SizedBox(height: 14),
            SectionCard(
              title: 'Total expenses',
              trailing: _RangeLabel(label: _showProjection ? baseLabel : range),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final stacked = constraints.maxWidth < 920;
                      final summary = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _showProjection
                                ? trText('Projected scenario')
                                : trText('Actual historical'),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            formatMoney(chartTotal),
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 30,
                              height: 1,
                            ),
                          ),
                          SizedBox(height: 8),
                          Wrap(
                            spacing: 14,
                            runSpacing: 8,
                            children: [
                              _ChartMetaItem(
                                icon: Icons.schedule_rounded,
                                label: _showProjection ? baseLabel : range,
                                accent: AppColors.accent,
                              ),
                              _ChartMetaItem(
                                icon: Icons.receipt_long_outlined,
                                label: _showProjection
                                    ? 'Horizon ${_selectedProjection.label}'
                                    : '${filteredExpenses.length} expenses recorded',
                                accent: AppColors.accent,
                              ),
                            ],
                          ),
                          SizedBox(height: 10),
                          Text(
                            _showProjection
                                ? 'Estimated from recent history and active recurring expenses.'
                                : 'Expenses recorded during the period.',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1.45,
                            ),
                          ),
                        ],
                      );

                      if (stacked) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            summary,
                            SizedBox(height: 16),
                            _ProjectionToolbar(
                              projected: _showProjection,
                              selectedOption: _selectedProjection,
                              options: expenseProjectionOptions,
                              accent: AppColors.accent,
                              rangeLabel: range,
                              hasCustomRange: _selectedDateRange != null,
                              onToggleProjection: () {
                                setState(
                                  () => _showProjection = !_showProjection,
                                );
                              },
                              onOptionSelected: (value) {
                                setState(() => _selectedProjection = value);
                              },
                              onPickDateRange: () => _pickDateRange(expenses),
                              onClearDateRange: () {
                                setState(() => _selectedDateRange = null);
                              },
                            ),
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: summary),
                          SizedBox(width: 18),
                          _ProjectionToolbar(
                            projected: _showProjection,
                            selectedOption: _selectedProjection,
                            options: expenseProjectionOptions,
                            accent: AppColors.accent,
                            rangeLabel: range,
                            hasCustomRange: _selectedDateRange != null,
                            onToggleProjection: () {
                              setState(
                                () => _showProjection = !_showProjection,
                              );
                            },
                            onOptionSelected: (value) {
                              setState(() => _selectedProjection = value);
                            },
                            onPickDateRange: () => _pickDateRange(expenses),
                            onClearDateRange: () {
                              setState(() => _selectedDateRange = null);
                            },
                          ),
                        ],
                      );
                    },
                  ),
                  SizedBox(height: 22),
                  SizedBox(
                    height: 280,
                    child: LineChart(
                      _expenseLineChartData(
                        labels: chartLabels,
                        values: chartValues,
                      ),
                    ),
                  ),
                  SizedBox(height: 10),
                  if (_showProjection) ...[
                    Text(
                      'Estimated recurring base: ${formatMoney(_selectedProjection.isWeekly ? _weeklyRecurringExpenseEstimate(recurringItems) : _monthlyRecurringExpenseEstimate(recurringItems))} per ${_selectedProjection.isWeekly ? 'week' : 'month'}.',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                        fontSize: 12,
                        height: 1.5,
                      ),
                    ),
                  ] else ...[
                    Text(
                      '${trText('Financial health')}: ${trText(health)}',
                      style: TextStyle(
                        color: margin >= 35
                            ? AppColors.success
                            : margin >= 20
                            ? AppColors.warning
                            : AppColors.error,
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
                ],
              ),
            ),
            SizedBox(height: 10),
            SectionCard(
              title: 'Linked expense impact',
              child: Wrap(
                spacing: 20,
                runSpacing: 8,
                children: [
                  _ChartMetaItem(
                    icon: Icons.account_tree_outlined,
                    label: 'Linked income: ${formatMoney(linkedIncomeTotal)}',
                    accent: AppColors.primary,
                  ),
                  _ChartMetaItem(
                    icon: Icons.compare_arrows_rounded,
                    label: 'Difference: ${formatMoney(linkedDelta)}',
                    accent: linkedDelta >= 0
                        ? AppColors.success
                        : AppColors.error,
                  ),
                  _ChartMetaItem(
                    icon: Icons.track_changes_rounded,
                    label: 'Coverage: ${linkedCoverage.toStringAsFixed(2)}x',
                    accent: AppColors.accent,
                  ),
                ],
              ),
            ),
            SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 1180;
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _CategoryDistributionCard(
                          rows: rankingCategories,
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: _RankingExpenseTable(
                          title: 'Expenses by vendor',
                          rows: rankingVendors,
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: SectionCard(
                          title: 'Recurring expenses',
                          child: recurringItemsAsync.when(
                            loading: LoadingSkeleton.new,
                            error: (_, __) => Text(trText('Error')),
                            data: (rows) => Column(
                              children: rows
                                  .map(
                                    (row) => ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: FinanceIconAvatar(
                                        iconKey: row.iconKey,
                                      ),
                                      title: Text(row.name),
                                      subtitle: Text(
                                        _recurrenceDescription(
                                          row.frequency,
                                          row.daysWeek,
                                        ),
                                      ),
                                      trailing: Text(formatMoney(row.amount)),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    _CategoryDistributionCard(rows: rankingCategories),
                    SizedBox(height: 10),
                    _RankingExpenseTable(
                      title: 'Expenses by vendor',
                      rows: rankingVendors,
                    ),
                    SizedBox(height: 10),
                    SectionCard(
                      title: 'Recurring expenses',
                      child: recurringItemsAsync.when(
                        loading: LoadingSkeleton.new,
                        error: (_, __) => Text(trText('Error')),
                        data: (rows) => Column(
                          children: rows
                              .map(
                                (row) => ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: FinanceIconAvatar(
                                    iconKey: row.iconKey,
                                  ),
                                  title: Text(row.name),
                                  subtitle: Text(
                                    _recurrenceDescription(
                                      row.frequency,
                                      row.daysWeek,
                                    ),
                                  ),
                                  trailing: Text(formatMoney(row.amount)),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            SizedBox(height: 10),
            FilterBar(
              children: [
                SizedBox(
                  width: 220,
                  child: SelectField<String>(
                    label: 'Category',
                    value: _categoryFilter,
                    options: [
                      filterAllId,
                      ...(categories.values.toList()..sort(
                            (a, b) => a.name.toLowerCase().compareTo(
                              b.name.toLowerCase(),
                            ),
                          ))
                          .map((item) => item.id),
                    ],
                    labelOf: (id) => id == filterAllId
                        ? trText('All')
                        : (categories[id]?.name ?? id),
                    onChanged: (value) =>
                        setState(() => _categoryFilter = value ?? filterAllId),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: SelectField<String>(
                    label: 'Vendor',
                    value: _vendorFilter,
                    options: [
                      filterAllId,
                      ...({
                        for (final expense in expenses)
                          if (expense.vendor.trim().isNotEmpty)
                            expense.vendor.trim(),
                      }.toList()..sort(
                        (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
                      )),
                    ],
                    labelOf: (value) =>
                        value == filterAllId ? trText('All') : value,
                    onChanged: (value) =>
                        setState(() => _vendorFilter = value ?? filterAllId),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: SelectField<String>(
                    label: 'Date',
                    value: _dateFilter,
                    options: dateFilterOptions,
                    onChanged: (value) =>
                        setState(() => _dateFilter = value ?? dateFilterAll),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            Builder(
              builder: (context) {
                final expenses = expensesTable;
                final allSelected =
                    _selectedExpenseIds.length == expenses.length;
                final partiallySelected =
                    _selectedExpenseIds.isNotEmpty && !allSelected;

                return AppDataTable(
                  toolbar: _selectedExpenseIds.isEmpty
                      ? null
                      : TableSelectionToolbar(
                          count: _selectedExpenseIds.length,
                          entityLabel: 'expense',
                          onEdit: _selectedExpenseIds.length == 1
                              ? () {
                                  final expense = expenses.firstWhere(
                                    (item) =>
                                        item.id == _selectedExpenseIds.first,
                                  );
                                  _openForm(context, expense);
                                }
                              : null,
                          onDelete: _deleteSelectedExpenses,
                          onClear: () =>
                              setState(() => _selectedExpenseIds.clear()),
                        ),
                  columns: [
                    DataColumn(
                      label: Checkbox(
                        value: allSelected
                            ? true
                            : partiallySelected
                            ? null
                            : false,
                        tristate: true,
                        onChanged: (value) {
                          setState(() {
                            if (value ?? false) {
                              _selectedExpenseIds
                                ..clear()
                                ..addAll(expenses.map((item) => item.id));
                            } else {
                              _selectedExpenseIds.clear();
                            }
                          });
                        },
                      ),
                    ),
                    DataColumn(label: Text(trText('Category'))),
                    DataColumn(label: Text(trText('Amount'))),
                    DataColumn(label: Text(trText('Date'))),
                    DataColumn(label: Text(trText('Vendor'))),
                    DataColumn(label: Text(trText('Reference'))),
                    DataColumn(label: Text(trText('Linked income'))),
                    DataColumn(label: Text(trText('Impact'))),
                    DataColumn(label: Text(trText('Description'))),
                    DataColumn(label: Text(trText('Notes'))),
                    DataColumn(label: Text(trText('Actions'))),
                  ],
                  rows: expenses
                      .map(
                        (item) => DataRow(
                          selected: _selectedExpenseIds.contains(item.id),
                          cells: [
                            DataCell(
                              Checkbox(
                                value: _selectedExpenseIds.contains(item.id),
                                onChanged: (value) {
                                  setState(() {
                                    if (value ?? false) {
                                      _selectedExpenseIds.add(item.id);
                                    } else {
                                      _selectedExpenseIds.remove(item.id);
                                    }
                                  });
                                },
                              ),
                            ),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FinanceIconAvatar(
                                    iconKey: item.iconKey,
                                    size: 28,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    categories[item.expenseCategoryId]?.name ??
                                        item.expenseCategoryId,
                                  ),
                                ],
                              ),
                            ),
                            DataCell(
                              AmountBadge(amount: item.amount, positive: false),
                            ),
                            DataCell(
                              Text(
                                DateFormat(
                                  'MM/dd/yyyy',
                                  currentIntlLocale(),
                                ).format(item.date),
                              ),
                            ),
                            DataCell(Text(item.vendor)),
                            DataCell(Text(item.reference)),
                            DataCell(
                              Text(
                                formatMoney(
                                  linkedIncomeByExpense[item.id] ?? 0,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                formatMoney(
                                  (linkedIncomeByExpense[item.id] ?? 0) -
                                      item.amount,
                                ),
                                style: TextStyle(
                                  color:
                                      ((linkedIncomeByExpense[item.id] ?? 0) -
                                              item.amount) >=
                                          0
                                      ? AppColors.success
                                      : AppColors.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            DataCell(Text(item.description)),
                            DataCell(Text(item.notes)),
                            DataCell(
                              RowActionMenu(
                                onSelected: (action) => _onRowAction(
                                  context,
                                  item: item,
                                  action: action,
                                ),
                                actions: [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text(trText('Edit')),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text(trText('Delete')),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _processRecurringExpenses() async {
    if (_isProcessingRecurring) return;
    if (!await requirePro(context, ref, ProFeature.recurringExpenses)) return;
    if (!mounted) return;
    setState(() => _isProcessingRecurring = true);
    try {
      final created = await ref
          .read(expensesRepositoryProvider)
          .processRecurringItems();
      if (!mounted) return;
      ref.invalidate(expensesControllerProvider);
      ref.invalidate(recurringExpensesControllerProvider);
      ToastHelper.showSuccess(
        context,
        created > 0
            ? '$created recurring expenses generated.'
            : 'There were no pending recurring expenses.',
      );
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not process recurring expenses.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isProcessingRecurring = false);
      }
    }
  }

  void _openForm(BuildContext context, [Expense? item]) {
    showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: item == null ? 'New expense' : 'Edit expense',
        child: _ExpenseForm(item: item),
      ),
    );
  }

  Future<void> _onRowAction(
    BuildContext context, {
    required Expense item,
    required String action,
  }) async {
    if (action == 'edit') {
      _openForm(context, item);
      return;
    }

    if (action == 'delete') {
      final confirmed = await showDeleteConfirmation(
        context,
        entityLabel: 'expense',
        dependencyEntityType: 'gasto',
        dependencyIds: [item.id],
        onConfirmAsync: () async {
          try {
            await ref.read(expensesRepositoryProvider).delete(item.id);
            if (!context.mounted) return;
            ref.invalidate(expensesControllerProvider);
            ref.invalidate(incomesControllerProvider);
            ToastHelper.showSuccess(context, 'Expense deleted.');
          } catch (error) {
            if (!context.mounted) rethrow;
            ToastHelper.showError(
              context,
              buildActionErrorMessage(error, 'Could not delete the expense.'),
            );
            rethrow;
          }
        },
      );
      if (!confirmed) return;
    }
  }

  Future<void> _deleteSelectedExpenses() async {
    final count = _selectedExpenseIds.length;
    if (count == 0) return;

    final confirmed = await showDeleteConfirmation(
      context,
      entityLabel: count == 1 ? 'gasto' : 'selected expenses',
      title: count == 1 ? 'Delete expense' : 'Delete expenses',
      message: count == 1
          ? 'Delete this expense?'
          : 'Delete the $count selected expenses?',
      dependencyEntityType: 'gasto',
      dependencyIds: _selectedExpenseIds.toList(),
      onConfirmAsync: () async {
        try {
          final ids = _selectedExpenseIds.toList();
          for (final id in ids) {
            await ref.read(expensesRepositoryProvider).delete(id);
          }
          if (!mounted) return;
          ref.invalidate(expensesControllerProvider);
          ref.invalidate(incomesControllerProvider);
          setState(() => _selectedExpenseIds.clear());
          ToastHelper.showSuccess(
            context,
            count == 1 ? 'Expense deleted.' : '$count expenses deleted.',
          );
        } catch (error) {
          if (!mounted) rethrow;
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not delete the expenses.'),
          );
          rethrow;
        }
      },
    );
    if (!confirmed) return;
  }
}

class _ExpenseForm extends ConsumerStatefulWidget {
  _ExpenseForm({this.item});

  final Expense? item;

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  late final ScrollController _scrollController;
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _dateController;
  late final TextEditingController _recurrenceStartDateController;
  late final TextEditingController _referenceController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _notesController;
  late final FocusNode _titleFocusNode;
  late final FocusNode _categoryFocusNode;
  late final FocusNode _amountFocusNode;
  late final FocusNode _dateFocusNode;
  late final FocusNode _vendorFocusNode;
  late final FocusNode _referenceFocusNode;
  late final FocusNode _descriptionFocusNode;
  late final FocusNode _notesFocusNode;
  String _categoryValue = '';
  String _categoryDisplayLabel = '';
  String _vendorIdValue = '';
  String _vendorDisplayLabel = '';
  bool _recurring = false;
  RecurrenceFrequency _recurrence = RecurrenceFrequency.none;
  final Set<int> _daysWeek = <int>{};
  String _iconKey = 'shopping_cart';
  PaymentMethod _paymentMethod = PaymentMethod.ach;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _titleFocusNode = FocusNode();
    _categoryFocusNode = FocusNode();
    _amountFocusNode = FocusNode();
    _dateFocusNode = FocusNode();
    _vendorFocusNode = FocusNode();
    _referenceFocusNode = FocusNode();
    _descriptionFocusNode = FocusNode();
    _notesFocusNode = FocusNode();
    final item = widget.item;
    _categoryValue = item?.expenseCategoryId ?? '';
    _vendorIdValue = item?.vendorId ?? '';
    _vendorDisplayLabel = item?.vendor ?? '';
    _titleController = seededTextController(item?.title ?? '');
    _amountController = seededTextController(
      item == null
          ? '0.00'
          : formatNumericValue(
              item.amount,
              decimalDigits: 2,
              useGrouping: true,
            ),
    );
    _dateController = seededTextController(
      DateFormat('yyyy-MM-dd').format(item?.date ?? DateTime.now()),
    );
    _recurrenceStartDateController = seededTextController(
      DateFormat(
        'yyyy-MM-dd',
      ).format(item?.recurrenceStartDate ?? item?.date ?? DateTime.now()),
    );
    _referenceController = seededTextController(item?.reference);
    _descriptionController = seededTextController(item?.description ?? '');
    _notesController = seededTextController(item?.notes);
    _recurring = item?.recurring ?? false;
    _recurrence = item?.recurrence ?? RecurrenceFrequency.none;
    _daysWeek
      ..clear()
      ..addAll(item?.daysWeek ?? const <int>[]);
    _iconKey = item?.iconKey ?? 'shopping_cart';
    _paymentMethod = item?.paymentMethod ?? PaymentMethod.ach;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _titleController.dispose();
    _amountController.dispose();
    _dateController.dispose();
    _recurrenceStartDateController.dispose();
    _referenceController.dispose();
    _descriptionController.dispose();
    _notesController.dispose();
    _titleFocusNode.dispose();
    _categoryFocusNode.dispose();
    _amountFocusNode.dispose();
    _dateFocusNode.dispose();
    _vendorFocusNode.dispose();
    _referenceFocusNode.dispose();
    _descriptionFocusNode.dispose();
    _notesFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categoriesCatalog =
        ref.watch(expenseCategoriesControllerProvider).value ??
        const <ExpenseCategory>[];
    final vendorsAsync = ref.watch(vendorsCatalogControllerProvider);
    final categoryOptions = categoriesCatalog
        .map(
          (item) => _CategoryOption(
            value: item.id,
            label: item.scheduleCLine.trim().isEmpty
                ? item.name
                : '${item.name} · Sch. C ${item.scheduleCLine}',
          ),
        )
        .toList();
    final categorySelectOptions = _ensureSelectedCategoryOption(
      options: categoryOptions,
      currentValue: _categoryValue,
      fallbackLabel: _categoryDisplayLabel.isNotEmpty
          ? _categoryDisplayLabel
          : _categoryValue,
    );

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Scrollbar(
              controller: _scrollController,
              child: SingleChildScrollView(
                controller: _scrollController,
                child: Column(
                  children: [
                    SectionCard(
                      title: 'Expense details',
                      titleIcon: FontAwesomeIcons.receipt.data,
                      headerBackgroundColor: AppColors.background,
                      child: Column(
                        children: [
                          FormFieldWrapper(
                            label: 'Expense icon',
                            child: Focus(
                              canRequestFocus: false,
                              skipTraversal: true,
                              child: FinanceIconPicker(
                                selectedKey: _iconKey,
                                onChanged: (value) =>
                                    setState(() => _iconKey = value),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          FocusTraversalOrder(
                            order: NumericFocusOrder(1),
                            child: FormFieldWrapper(
                              label: 'Title',
                              child: TextField(
                                focusNode: _titleFocusNode,
                                controller: _titleController,
                                textInputAction: TextInputAction.next,
                                decoration: InputDecoration(
                                  hintText: trText('Expense title'),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          ResponsiveFieldPair(
                            first: FocusTraversalOrder(
                              order: NumericFocusOrder(2),
                              child: FormFieldWrapper(
                                label: 'Category',
                                child: _CategoryLookupField(
                                  focusNode: _categoryFocusNode,
                                  value: _categoryValue,
                                  options: categorySelectOptions,
                                  emptyLabel: 'Uncategorized',
                                  hintText: 'Select a category',
                                  emptyStateMessage:
                                      'No expense categories yet.',
                                  buttonLabel: 'Add category',
                                  onAddPressed: _createExpenseCategory,
                                  onChanged: (value) => setState(() {
                                    _categoryValue = value;
                                    _categoryDisplayLabel = '';
                                  }),
                                ),
                              ),
                            ),
                            second: FocusTraversalOrder(
                              order: NumericFocusOrder(3),
                              child: CurrencyInput(
                                controller: _amountController,
                                label: 'Amount',
                                focusNode: _amountFocusNode,
                                textInputAction: TextInputAction.next,
                              ),
                            ),
                          ),
                          if (_categoryValue.trim().isNotEmpty)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Wrap(
                                spacing: 8,
                                children: [
                                  Focus(
                                    canRequestFocus: false,
                                    skipTraversal: true,
                                    child: TextButton.icon(
                                      onPressed: _editExpenseCategory,
                                      icon: Icon(Icons.edit_rounded, size: 16),
                                      label: Text(trText('Edit category')),
                                    ),
                                  ),
                                  Focus(
                                    canRequestFocus: false,
                                    skipTraversal: true,
                                    child: TextButton.icon(
                                      onPressed: _deleteExpenseCategory,
                                      icon: Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                      ),
                                      label: Text(trText('Delete category')),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: 12),
                    SectionCard(
                      title: 'Follow-up',
                      titleIcon: FontAwesomeIcons.calendarCheck.data,
                      headerBackgroundColor: AppColors.background,
                      child: Column(
                        children: [
                          _ResponsiveFormRow(
                            left: FocusTraversalOrder(
                              order: NumericFocusOrder(4),
                              child: FormFieldWrapper(
                                label: 'Date',
                                child: TextField(
                                  focusNode: _dateFocusNode,
                                  controller: _dateController,
                                  readOnly: true,
                                  onTap: _pickMovementDate,
                                  decoration: InputDecoration(
                                    hintText: trText('YYYY-MM-DD'),
                                    suffixIcon: const Icon(
                                      Icons.calendar_month_rounded,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            right: FocusTraversalOrder(
                              order: NumericFocusOrder(5),
                              child: FormFieldWrapper(
                                label: 'Vendor',
                                child: vendorsAsync.when(
                                  loading: () => SizedBox(
                                    height: 20,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                  error: (_, __) => EmptyFieldState(
                                    hintText: 'Unable to load vendors.',
                                    message:
                                        'You can leave this field empty or try loading vendors again.',
                                    buttonLabel: 'Add vendor',
                                    onPressed: _goToCreateProvider,
                                  ),
                                  data: (vendors) {
                                    if (vendors.isEmpty) {
                                      return EmptyFieldState(
                                        hintText: 'No vendors registered.',
                                        message:
                                            'Leave this empty, or add a vendor to link it to this expense.',
                                        buttonLabel: 'Add vendor',
                                        onPressed: _goToCreateProvider,
                                      );
                                    }

                                    final resolvedVendorId = _resolveVendorId(
                                      vendors,
                                    );
                                    return DropdownButtonFormField<String>(
                                      focusNode: _vendorFocusNode,
                                      value: resolvedVendorId ?? '',
                                      isExpanded: true,
                                      menuMaxHeight: 320,
                                      borderRadius: appMenuBorderRadius,
                                      dropdownColor: AppColors.muted,
                                      elevation: 0,
                                      icon: appDropdownIcon,
                                      style: appDropdownTextStyle,
                                      decoration: appDropdownDecoration(
                                        helperText: 'Optional field.',
                                      ),
                                      items: [
                                        DropdownMenuItem<String>(
                                          value: '',
                                          child: Text(
                                            'None',
                                            overflow: TextOverflow.ellipsis,
                                            style: appDropdownTextStyle,
                                          ),
                                        ),
                                        ...vendors.map(
                                          (vendor) => DropdownMenuItem<String>(
                                            value: vendor.id,
                                            child: Text(
                                              _providerOptionLabel(vendor),
                                              overflow: TextOverflow.ellipsis,
                                              style: appDropdownTextStyle,
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged: (value) => setState(() {
                                        final nextId = value ?? '';
                                        _vendorIdValue = nextId;
                                        if (nextId.trim().isEmpty) {
                                          _vendorDisplayLabel = '';
                                          return;
                                        }
                                        for (final vendor in vendors) {
                                          if (vendor.id == nextId) {
                                            _vendorDisplayLabel =
                                                _providerOptionLabel(vendor);
                                            return;
                                          }
                                        }
                                        _vendorDisplayLabel = '';
                                      }),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          FormFieldWrapper(
                            label: 'Paid with',
                            child: DropdownButtonFormField<PaymentMethod>(
                              initialValue: _paymentMethod,
                              isExpanded: true,
                              items: [
                                for (final m in PaymentMethod.values)
                                  DropdownMenuItem(
                                    value: m,
                                    child: Text(m.label),
                                  ),
                              ],
                              onChanged: (value) => setState(
                                () => _paymentMethod = value ?? _paymentMethod,
                              ),
                            ),
                          ),
                          if (_vendorIdValue.trim().isNotEmpty &&
                              (_paymentMethod == PaymentMethod.card ||
                                  _paymentMethod == PaymentMethod.paypal))
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'Card and PayPal payments are reported by the processor on Form 1099-K and do not count toward this vendor\'s 1099-NEC.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          SizedBox(height: 12),
                          _ResponsiveFormRow(
                            left: FocusTraversalOrder(
                              order: NumericFocusOrder(6),
                              child: FormFieldWrapper(
                                label: 'Reference',
                                child: TextField(
                                  focusNode: _referenceFocusNode,
                                  controller: _referenceController,
                                  textInputAction: TextInputAction.next,
                                  decoration: InputDecoration(
                                    hintText: trText(
                                      'Receipt, check # or bill number',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            right: FocusTraversalOrder(
                              order: NumericFocusOrder(7),
                              child: FormFieldWrapper(
                                label: 'Description',
                                child: TextField(
                                  focusNode: _descriptionFocusNode,
                                  controller: _descriptionController,
                                  textInputAction: TextInputAction.next,
                                  decoration: InputDecoration(
                                    hintText: trText('Short description'),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          FocusTraversalOrder(
                            order: NumericFocusOrder(8),
                            child: FormFieldWrapper(
                              label: 'Notes',
                              child: TextField(
                                focusNode: _notesFocusNode,
                                controller: _notesController,
                                textInputAction: TextInputAction.next,
                                maxLines: 4,
                                decoration: InputDecoration(
                                  hintText: trText('Internal expense notes'),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 12),
                    RecurrenceConfigurationCard(
                      title: 'Expense recurrence',
                      titleIcon: FontAwesomeIcons.arrowsRotate.data,
                      isRecurring: _recurring,
                      frequency: _recurrence,
                      selectedWeekdays: _daysWeek,
                      startDateController: _recurrenceStartDateController,
                      startDateLabel: 'Start date',
                      startDateHelperText:
                          'The next occurrence is calculated from this date.',
                      onStartDateTap: _pickRecurrenceStartDate,
                      onRecurringChanged: (value) async {
                        // Recurring expenses are Pro (existing ones stay).
                        if (value &&
                            !(widget.item?.recurring ?? false) &&
                            !await requirePro(
                              context,
                              ref,
                              ProFeature.recurringExpenses,
                            )) {
                          return;
                        }
                        if (!mounted) return;
                        setState(() {
                          _recurring = value;
                          if (!value) {
                            _recurrence = RecurrenceFrequency.none;
                            _daysWeek.clear();
                          }
                        });
                      },
                      onFrequencyChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _recurrence = value;
                          if (!value.supportsWeekdaySelection) {
                            _daysWeek.clear();
                          }
                        });
                      },
                      onToggleWeekday: (value) {
                        setState(() {
                          if (_daysWeek.contains(value)) {
                            _daysWeek.remove(value);
                          } else {
                            _daysWeek.add(value);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 10,
              children: [
                OutlinedButton(
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(trText('Cancel')),
                ),
                ElevatedButton.icon(
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          widget.item == null
                              ? Icons.add_rounded
                              : Icons.save_rounded,
                        ),
                  label: Text(
                    widget.item == null ? 'Record expense' : 'Save expense',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final now = DateTime.now();
    final movementDate = DateTime.tryParse(_dateController.text.trim()) ?? now;
    final recurrenceStartDate =
        DateTime.tryParse(_recurrenceStartDateController.text.trim()) ??
        movementDate;
    final item = Expense(
      id: widget.item?.id ?? 'gas-${now.microsecondsSinceEpoch}',
      title: _titleController.text.trim(),
      expenseCategoryId: _categoryValue.trim(),
      amount: parseNumericText(_amountController.text) ?? 0,
      date: movementDate,
      recurrenceStartDate: _recurring ? recurrenceStartDate : null,
      description: _descriptionController.text.trim(),
      vendorId: _vendorIdValue.trim(),
      vendor: _resolveProviderLabelForSave(),
      reference: _referenceController.text.trim(),
      notes: _notesController.text.trim(),
      recurring: _recurring,
      recurrence: _recurring ? _recurrence : RecurrenceFrequency.none,
      daysWeek: _recurring
          ? (() {
              final days = _daysWeek.toList();
              days.sort();
              return days;
            })()
          : const [],
      iconKey: _iconKey,
      paymentMethod: _paymentMethod,
      createdAt: widget.item?.createdAt ?? now,
      updatedAt: now,
    );

    setState(() => _isSaving = true);
    try {
      await ref.read(expensesRepositoryProvider).upsert(item);
      ref.invalidate(expensesControllerProvider);
      ref.invalidate(recurringExpensesControllerProvider);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        widget.item == null ? 'Expense recorded.' : 'Expense updated.',
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the expense.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  String _providerOptionLabel(Vendor vendor) {
    final name = vendor.name.trim();
    if (name.isNotEmpty) return name;
    final company = vendor.company.trim();
    if (company.isNotEmpty) return company;
    return vendor.id;
  }

  String? _resolveVendorId(List<Vendor> vendors) {
    final selected = _vendorIdValue.trim();
    if (selected.isNotEmpty) {
      return vendors.any((item) => item.id == selected) ? selected : null;
    }

    final existingLabel = _vendorDisplayLabel.trim().toLowerCase();
    if (existingLabel.isEmpty) return null;
    for (final vendor in vendors) {
      if (_providerOptionLabel(vendor).trim().toLowerCase() == existingLabel) {
        return vendor.id;
      }
    }
    return null;
  }

  String _resolveProviderLabelForSave() {
    final selected = _vendorIdValue.trim();
    if (selected.isEmpty) return '';
    final vendors =
        ref.read(vendorsCatalogControllerProvider).value ?? const <Vendor>[];
    for (final vendor in vendors) {
      if (vendor.id == selected) {
        return _providerOptionLabel(vendor);
      }
    }
    return _vendorDisplayLabel.trim();
  }

  void _goToCreateProvider() {
    context.go('${RoutePaths.vendors}?create=1');
  }

  Future<void> _pickMovementDate() async {
    final initialDate =
        DateTime.tryParse(_dateController.text.trim()) ?? DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      currentDate: initialDate,
      locale: currentAppLocale(),
      helpText: trText('Select a date'),
      cancelText: trText('Cancel'),
      confirmText: trText('OK'),
    );
    if (picked == null || !mounted) return;
    assignControllerText(
      _dateController,
      DateFormat('yyyy-MM-dd').format(picked),
    );
  }

  Future<void> _pickRecurrenceStartDate() async {
    final initialDate =
        DateTime.tryParse(_recurrenceStartDateController.text.trim()) ??
        DateTime.tryParse(_dateController.text.trim()) ??
        DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      currentDate: initialDate,
      locale: currentAppLocale(),
      helpText: trText('Select a date'),
      cancelText: trText('Cancel'),
      confirmText: trText('OK'),
    );
    if (picked == null || !mounted) return;
    assignControllerText(
      _recurrenceStartDateController,
      DateFormat('yyyy-MM-dd').format(picked),
    );
  }

  List<_CategoryOption> _ensureSelectedCategoryOption({
    required List<_CategoryOption> options,
    required String currentValue,
    required String fallbackLabel,
  }) {
    final normalizedValue = currentValue.trim();
    if (normalizedValue.isEmpty) {
      return options;
    }
    for (final option in options) {
      if (option.value == normalizedValue) {
        return options;
      }
    }
    return [
      _CategoryOption(value: normalizedValue, label: fallbackLabel),
      ...options,
    ];
  }

  Future<void> _createExpenseCategory() async {
    final nameController = TextEditingController();
    final descriptionController = TextEditingController();
    final result = await showDialog<Map<String, String>?>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(trText('New expense category')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: trText('Name'),
                    hintText: trText('e.g. Operations'),
                  ),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: descriptionController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: trText('Description'),
                    hintText: trText('Optional'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(trText('Cancel')),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(dialogContext).pop({
                  'nombre': nameController.text.trim(),
                  'descripcion': descriptionController.text.trim(),
                });
              },
              child: Text(trText('Save')),
            ),
          ],
        );
      },
    );
    if (!mounted || result == null) return;

    final name = (result['nombre'] ?? '').trim();
    final description = (result['descripcion'] ?? '').trim();
    if (name.isEmpty) {
      ToastHelper.showWarning(context, 'Enter the category name.');
      return;
    }

    try {
      final categoryId = await ref
          .read(expensesRepositoryProvider)
          .createCategory(name: name, description: description);
      ref.invalidate(expenseCategoriesControllerProvider);
      if (!mounted) return;
      setState(() {
        _categoryValue = categoryId;
        _categoryDisplayLabel = name;
      });
      ToastHelper.showSuccess(context, 'Expense category created.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(
          error,
          'Could not create the expense category.',
        ),
      );
    }
  }

  bool _looksLikeUuid(String value) {
    return RegExp(
      r'^[0-9a-fA-F]{8}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{12}$',
    ).hasMatch(value.trim());
  }

  Future<void> _editExpenseCategory() async {
    final categoryId = _categoryValue.trim();
    if (!_looksLikeUuid(categoryId)) {
      ToastHelper.showWarning(
        context,
        'This category cannot be edited because it has no valid ID.',
      );
      return;
    }

    final categories =
        ref.read(expenseCategoriesControllerProvider).value ??
        const <ExpenseCategory>[];
    final current = categories.where((item) => item.id == categoryId);
    if (current.isEmpty) {
      ToastHelper.showWarning(context, 'The selected category was not found.');
      return;
    }
    final category = current.first;

    final nameController = TextEditingController(text: category.name);
    final descriptionController = TextEditingController(
      text: category.description,
    );
    final result = await showDialog<Map<String, String>?>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(trText('Edit expense category')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: InputDecoration(labelText: trText('Name')),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: descriptionController,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: trText('Description')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(trText('Cancel')),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(dialogContext).pop({
                  'nombre': nameController.text.trim(),
                  'descripcion': descriptionController.text.trim(),
                });
              },
              child: Text(trText('Save')),
            ),
          ],
        );
      },
    );
    if (!mounted || result == null) return;

    final name = (result['nombre'] ?? '').trim();
    final description = (result['descripcion'] ?? '').trim();
    if (name.isEmpty) {
      ToastHelper.showWarning(context, 'Enter the category name.');
      return;
    }

    try {
      await ref
          .read(expensesRepositoryProvider)
          .updateCategory(id: categoryId, name: name, description: description);
      ref.invalidate(expenseCategoriesControllerProvider);
      if (!mounted) return;
      setState(() => _categoryDisplayLabel = name);
      ToastHelper.showSuccess(context, 'Expense category updated.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(
          error,
          'Could not update the expense category.',
        ),
      );
    }
  }

  Future<void> _deleteExpenseCategory() async {
    final categoryId = _categoryValue.trim();
    if (!_looksLikeUuid(categoryId)) {
      ToastHelper.showWarning(
        context,
        'This category cannot be deleted because it has no valid ID.',
      );
      return;
    }

    final confirm = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(trText('Delete category')),
        content: Text(trText('Delete this expense category?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(trText('Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(trText('Delete')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      await ref.read(expensesRepositoryProvider).deleteCategory(categoryId);
      ref.invalidate(expenseCategoriesControllerProvider);
      if (!mounted) return;
      setState(() {
        _categoryValue = '';
        _categoryDisplayLabel = '';
      });
      ToastHelper.showSuccess(context, 'Expense category deleted.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(
          error,
          'Could not delete the expense category.',
        ),
      );
    }
  }
}

class _ResponsiveFormRow extends StatelessWidget {
  _ResponsiveFormRow({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          return Column(children: [left, SizedBox(height: 12), right]);
        }

        return Row(
          children: [
            Expanded(child: left),
            SizedBox(width: 12),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

class _CategoryOption {
  _CategoryOption({required this.value, required this.label});

  final String value;
  final String label;
}

class _CategoryLookupField extends StatelessWidget {
  _CategoryLookupField({
    this.focusNode,
    required this.value,
    required this.options,
    required this.emptyLabel,
    required this.hintText,
    required this.emptyStateMessage,
    required this.buttonLabel,
    required this.onAddPressed,
    required this.onChanged,
  });

  final FocusNode? focusNode;
  final String value;
  final List<_CategoryOption> options;
  final String emptyLabel;
  final String hintText;
  final String emptyStateMessage;
  final String buttonLabel;
  final VoidCallback onAddPressed;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) {
      return _CategoryLookupEmptyState(
        message: emptyStateMessage,
        buttonLabel: buttonLabel,
        onPressed: onAddPressed,
      );
    }

    final selectedValue = options.any((option) => option.value == value)
        ? value
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          focusNode: focusNode,
          initialValue: selectedValue,
          isExpanded: true,
          menuMaxHeight: 320,
          borderRadius: appMenuBorderRadius,
          dropdownColor: AppColors.muted,
          elevation: 0,
          icon: appDropdownIcon,
          style: appDropdownTextStyle,
          decoration: appDropdownDecoration(hintText: hintText),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(
                trText(emptyLabel),
                overflow: TextOverflow.ellipsis,
                style: appDropdownTextStyle,
              ),
            ),
            ...options.map(
              (option) => DropdownMenuItem(
                value: option.value,
                child: Text(
                  trText(option.label),
                  overflow: TextOverflow.ellipsis,
                  style: appDropdownTextStyle,
                ),
              ),
            ),
          ],
          onChanged: (nextValue) => onChanged(nextValue ?? ''),
        ),
        SizedBox(height: 8),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          child: TextButton.icon(
            onPressed: onAddPressed,
            icon: Icon(Icons.add_rounded, size: 16),
            label: Text(trText(buttonLabel)),
          ),
        ),
      ],
    );
  }
}

class _CategoryLookupEmptyState extends StatelessWidget {
  _CategoryLookupEmptyState({
    required this.message,
    required this.buttonLabel,
    required this.onPressed,
  });

  final String message;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            trText(message),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.4,
            ),
          ),
          SizedBox(height: 10),
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            child: TextButton.icon(
              onPressed: onPressed,
              icon: Icon(Icons.add_rounded, size: 16),
              label: Text(trText(buttonLabel)),
            ),
          ),
        ],
      ),
    );
  }
}

class _RangeLabel extends StatelessWidget {
  _RangeLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      trText(label),
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _ChartMetaItem extends StatelessWidget {
  _ChartMetaItem({
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: accent),
        SizedBox(width: 6),
        Flexible(
          child: Text(
            trText(label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _ProjectionToolbar extends StatelessWidget {
  _ProjectionToolbar({
    required this.projected,
    required this.selectedOption,
    required this.options,
    required this.accent,
    required this.rangeLabel,
    required this.hasCustomRange,
    required this.onToggleProjection,
    required this.onOptionSelected,
    required this.onPickDateRange,
    required this.onClearDateRange,
  });

  final bool projected;
  final _ProjectionOption selectedOption;
  final List<_ProjectionOption> options;
  final Color accent;
  final String rangeLabel;
  final bool hasCustomRange;
  final VoidCallback onToggleProjection;
  final ValueChanged<_ProjectionOption> onOptionSelected;
  final VoidCallback onPickDateRange;
  final VoidCallback onClearDateRange;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 16,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _ProjectionModeButton(
          label: 'Historical',
          icon: Icons.show_chart_rounded,
          active: !projected,
          accent: accent,
          onPressed: projected ? onToggleProjection : null,
        ),
        _ProjectionModeButton(
          label: 'Projection',
          icon: Icons.auto_graph_rounded,
          active: projected,
          accent: accent,
          onPressed: projected ? null : onToggleProjection,
        ),
        _DateRangeButton(
          label: rangeLabel,
          accent: accent,
          onPressed: onPickDateRange,
        ),
        if (hasCustomRange)
          _ProjectionResetButton(
            label: 'Clear range',
            accent: accent,
            onPressed: onClearDateRange,
          ),
        if (projected)
          PopupMenuButton<_ProjectionOption>(
            tooltip: 'Change projection',
            offset: Offset(0, 8),
            onSelected: onOptionSelected,
            itemBuilder: (context) => options
                .map(
                  (option) => PopupMenuItem<_ProjectionOption>(
                    value: option,
                    child: Text(trText(option.label)),
                  ),
                )
                .toList(),
            child: _ProjectionOptionButton(
              label: selectedOption.label,
              accent: accent,
            ),
          ),
      ],
    );
  }
}

class _DateRangeButton extends StatelessWidget {
  _DateRangeButton({
    required this.label,
    required this.accent,
    required this.onPressed,
  });

  final String label;
  final Color accent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: AppColors.textPrimary,
      ),
      icon: Icon(Icons.date_range_rounded, size: 16, color: accent),
      label: Text(
        trText(label),
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ProjectionModeButton extends StatelessWidget {
  _ProjectionModeButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.accent,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool active;
  final Color accent;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed ?? () {},
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: active ? accent : AppColors.textSecondary,
      ),
      icon: Icon(icon, size: 16),
      label: Text(
        trText(label),
        style: TextStyle(
          fontSize: 13,
          fontWeight: active ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
    );
  }
}

class _ProjectionResetButton extends StatelessWidget {
  _ProjectionResetButton({
    required this.label,
    required this.accent,
    required this.onPressed,
  });

  final String label;
  final Color accent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: accent,
      ),
      child: Text(
        trText(label),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ProjectionOptionButton extends StatelessWidget {
  _ProjectionOptionButton({required this.label, required this.accent});

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          trText(label),
          style: TextStyle(
            color: accent,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        SizedBox(width: 4),
        Icon(Icons.expand_more_rounded, color: accent, size: 18),
      ],
    );
  }
}

class _ProjectionOption {
  const _ProjectionOption({
    required this.label,
    required this.periodCount,
    required this.isWeekly,
  });

  final String label;
  final int periodCount;
  final bool isWeekly;
}

class _ProjectedChartData {
  _ProjectedChartData({
    required this.labels,
    required this.values,
    required this.total,
  });

  final List<String> labels;
  final List<double> values;
  final double total;
}

const expenseProjectionOptions = <_ProjectionOption>[
  _ProjectionOption(label: '1 week', periodCount: 1, isWeekly: true),
  _ProjectionOption(label: '2 weeks', periodCount: 2, isWeekly: true),
  _ProjectionOption(label: '1 month', periodCount: 1, isWeekly: false),
  _ProjectionOption(label: '2 months', periodCount: 2, isWeekly: false),
  _ProjectionOption(label: '3 months', periodCount: 3, isWeekly: false),
  _ProjectionOption(label: '4 months', periodCount: 4, isWeekly: false),
  _ProjectionOption(label: '5 months', periodCount: 5, isWeekly: false),
  _ProjectionOption(label: '6 months', periodCount: 6, isWeekly: false),
  _ProjectionOption(label: '1 year', periodCount: 12, isWeekly: false),
];

class _CategoryDistributionCard extends StatelessWidget {
  _CategoryDistributionCard({required this.rows});

  final List<_ExpenseRankingItem> rows;

  @override
  Widget build(BuildContext context) {
    final visible = rows.take(4).toList();
    final colors = [
      AppColors.primary,
      AppColors.accent,
      AppColors.success,
      AppColors.warning,
    ];

    return SectionCard(
      title: 'Expenses by category',
      child: Column(
        children: [
          SizedBox(
            height: 188,
            child: visible.isEmpty
                ? Center(
                    child: Text(
                      'No category data',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : PieChart(
                    PieChartData(
                      centerSpaceRadius: 42,
                      sectionsSpace: 3,
                      sections: List.generate(
                        visible.length,
                        (index) => PieChartSectionData(
                          value: visible[index].amount,
                          color: colors[index % colors.length],
                          title: '',
                          radius: 17,
                        ),
                      ),
                    ),
                  ),
          ),
          SizedBox(height: 6),
          ...List.generate(visible.length, (index) {
            final item = visible[index];
            return Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  if (index < 3) ...[
                    rankingMedalIcon(index),
                    SizedBox(width: 8),
                  ],
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: colors[index % colors.length],
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.name,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    formatMoney(item.amount),
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _RankingExpenseTable extends StatelessWidget {
  _RankingExpenseTable({required this.title, required this.rows});

  final String title;
  final List<_ExpenseRankingItem> rows;

  @override
  Widget build(BuildContext context) {
    return AppDataTable(
      title: title,
      columns: [
        DataColumn(label: Text(trText('Name'))),
        DataColumn(label: Text(trText('Moves'))),
        DataColumn(label: Text(trText('Expense'))),
      ],
      rows: rows
          .take(6)
          .toList()
          .asMap()
          .entries
          .map(
            (entry) => DataRow(
              cells: [
                DataCell(
                  Row(
                    children: [
                      if (entry.key < 3) ...[
                        rankingMedalIcon(entry.key),
                        SizedBox(width: 8),
                      ],
                      Expanded(child: Text(entry.value.name)),
                    ],
                  ),
                ),
                DataCell(Text('${entry.value.count}')),
                DataCell(Text(formatMoney(entry.value.amount))),
              ],
            ),
          )
          .toList(),
    );
  }
}

class _ExpenseRankingItem {
  _ExpenseRankingItem({
    required this.name,
    required this.amount,
    required this.count,
  });

  final String name;
  final double amount;
  final int count;
}

LineChartData _expenseLineChartData({
  required List<String> labels,
  required List<double> values,
}) {
  final maxY = values.isEmpty ? 10.0 : values.reduce(math.max) * 1.18;
  final singleValue = values.length == 1;
  final spots = singleValue
      ? [FlSpot(0, values.first), FlSpot(1, values.first)]
      : List.generate(
          values.length,
          (index) => FlSpot(index.toDouble(), values[index]),
        );
  return LineChartData(
    minY: 0,
    minX: 0,
    maxX: spots.length <= 1 ? 1 : (spots.length - 1).toDouble(),
    maxY: maxY <= 0 ? 10.0 : maxY,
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
        spots: spots,
        isCurved: values.length > 2,
        preventCurveOverShooting: true,
        color: AppColors.accent,
        barWidth: 2,
        dotData: FlDotData(
          show: singleValue,
          getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
            radius: 4.5,
            color: AppColors.accent,
            strokeWidth: 2,
            strokeColor: AppColors.white,
          ),
        ),
        belowBarData: BarAreaData(
          show: !singleValue,
          color: AppColors.accent.withValues(alpha: 0.10),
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
                formatMoney(spot.y),
                TextStyle(color: AppColors.white, fontWeight: FontWeight.w700),
              ),
            )
            .toList(),
      ),
    ),
  );
}

(List<double>, List<String>) _buildExpenseSeriesForRange(
  List<Expense> expenses,
  DateTimeRange range,
) {
  final start = DateUtils.dateOnly(range.start);
  final end = DateUtils.dateOnly(range.end);
  final totalDays = end.difference(start).inDays + 1;

  if (totalDays <= 14) {
    final labels = <String>[];
    final values = <double>[];
    for (var index = 0; index < totalDays; index++) {
      final currentDay = start.add(Duration(days: index));
      labels.add(DateFormat('MMM d', currentIntlLocale()).format(currentDay));
      values.add(
        expenses
            .where((item) => DateUtils.isSameDay(item.date, currentDay))
            .fold<double>(0, (sum, item) => sum + item.amount),
      );
    }
    return (values, labels);
  }

  if (totalDays <= 120) {
    final labels = <String>[];
    final values = <double>[];
    final weekCount = (totalDays / 7).ceil();
    for (var index = 0; index < weekCount; index++) {
      final weekStart = start.add(Duration(days: index * 7));
      final weekEnd = weekStart.add(Duration(days: 6));
      labels.add(DateFormat('MMM d', currentIntlLocale()).format(weekStart));
      values.add(
        expenses
            .where(
              (item) =>
                  !item.date.isBefore(weekStart) &&
                  !item.date.isAfter(end.isBefore(weekEnd) ? end : weekEnd),
            )
            .fold<double>(0, (sum, item) => sum + item.amount),
      );
    }
    return (values, labels);
  }

  final labels = <String>[];
  final values = <double>[];
  var currentMonth = DateTime(start.year, start.month);
  final lastMonth = DateTime(end.year, end.month);

  while (!currentMonth.isAfter(lastMonth)) {
    final nextMonth = DateTime(currentMonth.year, currentMonth.month + 1);
    labels.add(DateFormat('MMM yy', currentIntlLocale()).format(currentMonth));
    values.add(
      expenses
          .where(
            (item) =>
                !item.date.isBefore(start) &&
                item.date.isBefore(nextMonth) &&
                !item.date.isAfter(end),
          )
          .where((item) => _sameMonth(item.date, currentMonth))
          .fold<double>(0, (sum, item) => sum + item.amount),
    );
    currentMonth = nextMonth;
  }

  return (values, labels);
}

_ProjectedChartData _buildProjectedExpenseSeries({
  required List<Expense> expenses,
  required List<RecurringExpense> recurringItems,
  required _ProjectionOption option,
}) {
  return option.isWeekly
      ? _buildProjectedExpenseWeeks(
          expenses,
          recurringItems,
          option.periodCount,
        )
      : _buildProjectedExpenseMonths(
          expenses,
          recurringItems,
          option.periodCount,
        );
}

_ProjectedChartData _buildProjectedExpenseWeeks(
  List<Expense> expenses,
  List<RecurringExpense> recurringItems,
  int horizon,
) {
  final current = _buildHistoricalExpenseWeeks(expenses, weeks: 8);
  final source = [...current.values];
  final trend = _growthTrend(source);
  final recurringBase = _weeklyRecurringExpenseEstimate(recurringItems);
  final labels = <String>[];
  final values = <double>[];
  var currentWeek = _startOfWeek(DateTime.now());

  for (var index = 0; index < horizon; index++) {
    currentWeek = currentWeek.add(Duration(days: 7));
    final projected = math.max(
      recurringBase,
      _weightedAverage(source) * (1 + (trend * 0.14)),
    );
    source.add(projected);
    labels.add(DateFormat('MMM d', currentIntlLocale()).format(currentWeek));
    values.add(projected.toDouble());
  }

  return _ProjectedChartData(
    labels: labels,
    values: values,
    total: values.fold<double>(0, (sum, item) => sum + item),
  );
}

_ProjectedChartData _buildProjectedExpenseMonths(
  List<Expense> expenses,
  List<RecurringExpense> recurringItems,
  int horizon,
) {
  final current = _buildHistoricalExpenseMonths(expenses, months: 6);
  final source = [...current.values];
  final trend = _growthTrend(source);
  final recurringBase = _monthlyRecurringExpenseEstimate(recurringItems);
  final labels = <String>[];
  final values = <double>[];
  var currentMonth = DateTime(DateTime.now().year, DateTime.now().month);

  for (var index = 0; index < horizon; index++) {
    currentMonth = DateTime(currentMonth.year, currentMonth.month + 1);
    final projected = math.max(
      recurringBase,
      _weightedAverage(source) * (1 + (trend * 0.25)),
    );
    source.add(projected);
    labels.add(DateFormat('MMM yy', currentIntlLocale()).format(currentMonth));
    values.add(projected.toDouble());
  }

  return _ProjectedChartData(
    labels: labels,
    values: values,
    total: values.fold<double>(0, (sum, item) => sum + item),
  );
}

_ProjectedChartData _buildHistoricalExpenseWeeks(
  List<Expense> expenses, {
  required int weeks,
}) {
  final currentWeek = _startOfWeek(DateTime.now());
  final labels = <String>[];
  final values = <double>[];

  for (var index = 0; index < weeks; index++) {
    final weekStart = currentWeek.subtract(
      Duration(days: (weeks - 1 - index) * 7),
    );
    final weekEnd = weekStart.add(Duration(days: 6));
    labels.add(DateFormat('MMM d', currentIntlLocale()).format(weekStart));
    values.add(
      expenses
          .where(
            (item) =>
                !item.date.isBefore(weekStart) && !item.date.isAfter(weekEnd),
          )
          .fold<double>(0, (sum, item) => sum + item.amount),
    );
  }

  return _ProjectedChartData(
    labels: labels,
    values: values,
    total: values.fold<double>(0, (sum, item) => sum + item),
  );
}

_ProjectedChartData _buildHistoricalExpenseMonths(
  List<Expense> expenses, {
  required int months,
}) {
  if (expenses.isEmpty) {
    final currentMonth = DateTime(DateTime.now().year, DateTime.now().month);
    return _ProjectedChartData(
      labels: [DateFormat('MMM yy', currentIntlLocale()).format(currentMonth)],
      values: const [0],
      total: 0,
    );
  }

  final monthTotals = <DateTime, double>{};
  for (final item in expenses) {
    final key = DateTime(item.date.year, item.date.month);
    monthTotals.update(
      key,
      (value) => value + item.amount,
      ifAbsent: () => item.amount,
    );
  }

  final orderedMonths = monthTotals.keys.toList()..sort();
  final visibleMonths = orderedMonths.length > months
      ? orderedMonths.sublist(orderedMonths.length - months)
      : orderedMonths;
  final labels = <String>[];
  final values = <double>[];

  for (final monthKey in visibleMonths) {
    labels.add(DateFormat('MMM yy', currentIntlLocale()).format(monthKey));
    values.add(monthTotals[monthKey] ?? 0);
  }

  return _ProjectedChartData(
    labels: labels,
    values: values,
    total: values.fold<double>(0, (sum, item) => sum + item),
  );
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
  return ((last - previous) / previous).clamp(-0.18, 0.18);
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

List<Expense> _filterExpensesByRange(
  List<Expense> expenses,
  DateTimeRange? range,
) {
  if (range == null) return expenses;
  final start = DateUtils.dateOnly(range.start);
  final end = DateUtils.dateOnly(
    range.end,
  ).add(Duration(hours: 23, minutes: 59, seconds: 59));
  return expenses
      .where((item) => !item.date.isBefore(start) && !item.date.isAfter(end))
      .toList();
}

String _formatDateRange(DateTimeRange range) {
  final formatter = DateFormat('MMM d, yyyy', currentIntlLocale());
  return '${formatter.format(range.start)} - ${formatter.format(range.end)}';
}

DateTime _startOfWeek(DateTime value) {
  return DateTime(
    value.year,
    value.month,
    value.day,
  ).subtract(Duration(days: value.weekday - 1));
}

List<_ExpenseRankingItem> _expenseByCategory(
  List<Expense> expenses,
  Map<String, ExpenseCategory> categories,
) {
  final map = <String, _ExpenseMutableRanking>{};
  for (final item in expenses) {
    final ranking = map.putIfAbsent(
      item.expenseCategoryId,
      () => _ExpenseMutableRanking(
        name:
            categories[item.expenseCategoryId]?.name ?? item.expenseCategoryId,
      ),
    );
    ranking.amount += item.amount;
    ranking.count += 1;
  }
  return map.values
      .map(
        (item) => _ExpenseRankingItem(
          name: item.name,
          amount: item.amount,
          count: item.count,
        ),
      )
      .toList()
    ..sort((a, b) => b.amount.compareTo(a.amount));
}

List<_ExpenseRankingItem> _expenseByProvider(List<Expense> expenses) {
  final map = <String, _ExpenseMutableRanking>{};
  for (final item in expenses) {
    final ranking = map.putIfAbsent(
      item.vendor,
      () => _ExpenseMutableRanking(name: item.vendor),
    );
    ranking.amount += item.amount;
    ranking.count += 1;
  }
  return map.values
      .map(
        (item) => _ExpenseRankingItem(
          name: item.name,
          amount: item.amount,
          count: item.count,
        ),
      )
      .toList()
    ..sort((a, b) => b.amount.compareTo(a.amount));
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

String _recurrenceDescription(
  RecurrenceFrequency frequency,
  List<int> daysWeek,
) {
  if (frequency.supportsWeekdaySelection) {
    return '${frequency.label} • ${weekdaySummary(daysWeek)}';
  }
  return frequency.label;
}

class _ExpenseMutableRanking {
  _ExpenseMutableRanking({required this.name});

  final String name;
  double amount = 0;
  int count = 0;
}
