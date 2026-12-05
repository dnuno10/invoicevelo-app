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
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class IncomesPage extends ConsumerStatefulWidget {
  IncomesPage({super.key});

  @override
  ConsumerState<IncomesPage> createState() => _IncomesPageState();
}

class _IncomesPageState extends ConsumerState<IncomesPage> {
  bool _handledCreateRoute = false;
  bool _showProjection = false;
  _ProjectionOption _selectedProjection = incomeProjectionOptions[2];
  DateTimeRange? _selectedDateRange;
  final Set<String> _selectedIncomeIds = <String>{};
  String _customerFilter = filterAllId;
  String _methodFilter = 'All';
  String _dateFilter = dateFilterAll;

  Future<void> _pickDateRange(List<Income> incomes) async {
    if (incomes.isEmpty) return;
    final orderedDates = incomes.map((item) => item.date).toList()..sort();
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
    final incomesAsync = ref.watch(incomesControllerProvider);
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
          context.go(RoutePaths.incomes);
        }
      });
    }

    return incomesAsync.when(
      loading: () => ListView(
        children: [
          PageHeader(
            title: 'Income',
            subtitle: '',
            actions: [
              ...buildImportExportHeaderActions(
                context,
                entityLabel: 'income entries',
              ),
              ElevatedButton.icon(
                onPressed: () => _openForm(context),
                icon: Icon(Icons.add),
                label: Text(trText('New income')),
              ),
            ],
          ),
          SizedBox(height: 12),
          LoadingStateWidget(message: 'Loading income...'),
        ],
      ),
      error: (_, __) => ListView(
        children: [
          PageHeader(
            title: 'Income',
            subtitle: '',
            actions: [
              ...buildImportExportHeaderActions(
                context,
                entityLabel: 'income entries',
              ),
              ElevatedButton.icon(
                onPressed: () => _openForm(context),
                icon: Icon(Icons.add),
                label: Text(trText('New income')),
              ),
            ],
          ),
          SizedBox(height: 12),
          ErrorStateWidget(
            message: 'Could not load income.',
            onRetry: () => ref.invalidate(incomesControllerProvider),
          ),
        ],
      ),
      data: (incomes) {
        if (incomes.isEmpty) {
          return ListView(
            children: [
              PageHeader(
                title: 'Income',
                subtitle: '',
                actions: [
                  ...buildImportExportHeaderActions(
                    context,
                    entityLabel: 'income entries',
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openForm(context),
                    icon: Icon(Icons.add),
                    label: Text(trText('New income')),
                  ),
                ],
              ),
              SizedBox(height: 12),
              EmptyStateWidget(
                title: 'No income yet',
                subtitle: 'Record your first income to see results.',
                action: ElevatedButton.icon(
                  onPressed: () => _openForm(context),
                  icon: Icon(Icons.add),
                  label: Text(trText('New income')),
                ),
              ),
            ],
          );
        }

        final customersCatalog =
            ref.watch(customersControllerProvider).value ?? const <Customer>[];
        final estimatesCatalog =
            ref.watch(estimatesControllerProvider).value ??
            const <SalesDocument>[];
        final expensesCatalog =
            ref.watch(expensesControllerProvider).value ?? const <Expense>[];
        final productsCatalog =
            ref.watch(productsControllerProvider).value ?? const <Product>[];
        final detailsCatalog =
            ref.watch(estimateLinesControllerProvider).value ??
            const <DocumentLine>[];
        final customers = {for (final item in customersCatalog) item.id: item};
        final estimates = {for (final item in estimatesCatalog) item.id: item};
        final expenses = {for (final item in expensesCatalog) item.id: item};
        final products = {for (final item in productsCatalog) item.id: item};
        final orderedDates = incomes.map((item) => item.date).toList()..sort();
        final lastDate = DateUtils.dateOnly(orderedDates.last);
        final firstDate = DateUtils.dateOnly(orderedDates.first);
        final defaultRange = DateTimeRange(
          start: lastDate.subtract(Duration(days: 49)).isBefore(firstDate)
              ? firstDate
              : lastDate.subtract(Duration(days: 49)),
          end: lastDate,
        );
        final activeRange = _selectedDateRange ?? defaultRange;
        final filteredIncomes = _filterIncomesByRange(incomes, activeRange);
        final totalIncomes = filteredIncomes.fold<double>(
          0,
          (sum, item) => sum + item.amount,
        );
        final numberSales = filteredIncomes.length;
        final series = _buildIncomeSeriesForRange(filteredIncomes, activeRange);
        final projectedSeries = _buildProjectedIncomeSeries(
          filteredIncomes,
          _selectedProjection,
        );
        final chartValues = _showProjection
            ? projectedSeries.values
            : series.$1;
        final chartLabels = _showProjection
            ? projectedSeries.labels
            : series.$2;
        final chartTotal = _showProjection
            ? projectedSeries.total
            : totalIncomes;
        final range = _selectedDateRange == null
            ? trText('Last 8 weeks')
            : _formatDateRange(activeRange);
        final baseLabel = _selectedDateRange == null
            ? trText('Base last 8 weeks')
            : 'Base $range';
        final incomesTable = incomes.where((income) {
          if (_customerFilter != filterAllId &&
              income.customerId != _customerFilter) {
            return false;
          }
          if (_methodFilter != 'All' &&
              income.paymentMethod.key != _methodFilter) {
            return false;
          }
          return matchesDateFilter(income.date, _dateFilter);
        }).toList();
        final rankingCustomers = _incomeByClient(incomes, customers);
        final rankingProducts = _incomeByProduct(
          detailsCatalog,
          estimates,
          products,
        );

        return ListView(
          children: [
            PageHeader(
              title: 'Income',
              subtitle: '',
              actions: [
                ...buildImportExportHeaderActions(
                  context,
                  entityLabel: 'income entries',
                ),
                ElevatedButton.icon(
                  onPressed: () => _openForm(context),
                  icon: Icon(Icons.add),
                  label: Text(trText('New income')),
                ),
              ],
            ),
            SizedBox(height: 14),
            SectionCard(
              title: 'Total income',
              trailing: _RangeChip(label: _showProjection ? baseLabel : range),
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
                          Text(
                            _showProjection
                                ? 'Projection based on collection history and the recent trend.'
                                : 'Income recorded in the current period.',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1.45,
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
                                accent: AppColors.primary,
                              ),
                              _ChartMetaItem(
                                icon: Icons.payments_outlined,
                                label: _showProjection
                                    ? 'Horizon ${_selectedProjection.label}'
                                    : '$numberSales income entries recorded',
                                accent: AppColors.primary,
                              ),
                            ],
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
                              options: incomeProjectionOptions,
                              accent: AppColors.primary,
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
                              onPickDateRange: () => _pickDateRange(incomes),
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
                            options: incomeProjectionOptions,
                            accent: AppColors.primary,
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
                            onPickDateRange: () => _pickDateRange(incomes),
                            onClearDateRange: () {
                              setState(() => _selectedDateRange = null);
                            },
                          ),
                        ],
                      );
                    },
                  ),
                  SizedBox(height: 20),
                  SizedBox(
                    height: 280,
                    child: LineChart(
                      _incomeChartData(
                        labels: chartLabels,
                        values: chartValues,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 1100;
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _RankingIncomeTable(
                          title: 'Income by customer',
                          valueLabel: 'Income',
                          rows: rankingCustomers,
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: _RankingIncomeTable(
                          title: 'By product',
                          valueLabel: 'Estimated income',
                          rows: rankingProducts,
                          countLabel: 'Lineas',
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    _RankingIncomeTable(
                      title: 'Income by customer',
                      valueLabel: 'Income',
                      rows: rankingCustomers,
                    ),
                    SizedBox(height: 12),
                    _RankingIncomeTable(
                      title: 'By product',
                      valueLabel: 'Estimated income',
                      rows: rankingProducts,
                      countLabel: 'Lineas',
                    ),
                  ],
                );
              },
            ),
            SizedBox(height: 12),
            FilterBar(
              children: [
                SizedBox(
                  width: 220,
                  child: SelectField<String>(
                    label: 'Customer',
                    value: _customerFilter,
                    options: [
                      filterAllId,
                      ...(customers.values.toList()..sort(
                            (a, b) =>
                                _incomeCustomerLabel(a).toLowerCase().compareTo(
                                  _incomeCustomerLabel(b).toLowerCase(),
                                ),
                          ))
                          .map((item) => item.id),
                    ],
                    labelOf: (id) => id == filterAllId
                        ? trText('All')
                        : (customers[id] == null
                              ? id
                              : _incomeCustomerLabel(customers[id]!)),
                    onChanged: (value) =>
                        setState(() => _customerFilter = value ?? filterAllId),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: SelectField<String>(
                    label: 'Method',
                    value: _methodFilter,
                    options: [
                      'All',
                      ...PaymentMethod.values.map((item) => item.key),
                    ],
                    labelOf: (value) => value == 'All'
                        ? trText('All')
                        : PaymentMethod.values
                              .firstWhere((item) => item.key == value)
                              .label,
                    onChanged: (value) =>
                        setState(() => _methodFilter = value ?? 'All'),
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
            SizedBox(height: 12),
            Builder(
              builder: (context) {
                final incomes = incomesTable;
                final allSelected = _selectedIncomeIds.length == incomes.length;
                final partiallySelected =
                    _selectedIncomeIds.isNotEmpty && !allSelected;

                return AppDataTable(
                  toolbar: _selectedIncomeIds.isEmpty
                      ? null
                      : TableSelectionToolbar(
                          count: _selectedIncomeIds.length,
                          entityLabel: 'income',
                          onEdit: _selectedIncomeIds.length == 1
                              ? () {
                                  final income = incomes.firstWhere(
                                    (item) =>
                                        item.id == _selectedIncomeIds.first,
                                  );
                                  _openForm(context, income);
                                }
                              : null,
                          onDelete: _deleteSelectedIncomes,
                          onClear: () =>
                              setState(() => _selectedIncomeIds.clear()),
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
                              _selectedIncomeIds
                                ..clear()
                                ..addAll(incomes.map((item) => item.id));
                            } else {
                              _selectedIncomeIds.clear();
                            }
                          });
                        },
                      ),
                    ),
                    DataColumn(label: Text(trText('Customer'))),
                    DataColumn(label: Text(trText('Estimate'))),
                    DataColumn(label: Text(trText('Expense source'))),
                    DataColumn(label: Text(trText('Amount'))),
                    DataColumn(label: Text(trText('Payment method'))),
                    DataColumn(label: Text(trText('Date'))),
                    DataColumn(label: Text(trText('Reference'))),
                    DataColumn(label: Text(trText('Notes'))),
                    DataColumn(label: Text(trText('Actions'))),
                  ],
                  rows: incomes
                      .map(
                        (item) => DataRow(
                          selected: _selectedIncomeIds.contains(item.id),
                          cells: [
                            DataCell(
                              Checkbox(
                                value: _selectedIncomeIds.contains(item.id),
                                onChanged: (value) {
                                  setState(() {
                                    if (value ?? false) {
                                      _selectedIncomeIds.add(item.id);
                                    } else {
                                      _selectedIncomeIds.remove(item.id);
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
                                    customers[item.customerId]?.name ??
                                        item.customerId,
                                  ),
                                ],
                              ),
                            ),
                            DataCell(
                              Text(
                                item.estimateId.trim().isEmpty
                                    ? trText('Not linked')
                                    : (estimates[item.estimateId]?.folio ??
                                          item.estimateId),
                              ),
                            ),
                            DataCell(
                              Text(
                                item.sourceExpenseId.trim().isEmpty
                                    ? trText('Not linked')
                                    : (item.sourceExpenseName.trim().isNotEmpty
                                          ? item.sourceExpenseName
                                          : _expenseSourceLabel(
                                              expenses[item.sourceExpenseId],
                                            )),
                              ),
                            ),
                            DataCell(
                              AmountBadge(amount: item.amount, positive: true),
                            ),
                            DataCell(
                              Text(_paymentMethodLabel(item.paymentMethod)),
                            ),
                            DataCell(
                              Text(
                                DateFormat(
                                  'MM/dd/yyyy',
                                  currentIntlLocale(),
                                ).format(item.date),
                              ),
                            ),
                            DataCell(Text(item.reference)),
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

  void _openForm(BuildContext context, [Income? item]) {
    showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: item == null ? 'New income' : 'Edit income',
        child: _IncomeForm(item: item),
      ),
    );
  }

  Future<void> _onRowAction(
    BuildContext context, {
    required Income item,
    required String action,
  }) async {
    if (action == 'edit') {
      _openForm(context, item);
      return;
    }

    if (action == 'delete') {
      final confirmed = await showDeleteConfirmation(
        context,
        entityLabel: 'income',
        dependencyEntityType: 'ingreso',
        dependencyIds: [item.id],
        onConfirmAsync: () async {
          try {
            await ref.read(incomesRepositoryProvider).delete(item.id);
            if (!context.mounted) return;
            ref.invalidate(incomesControllerProvider);
            ToastHelper.showSuccess(context, 'Income deleted.');
          } catch (error) {
            if (!context.mounted) rethrow;
            ToastHelper.showError(
              context,
              buildActionErrorMessage(
                error,
                'Could not delete the income entry.',
              ),
            );
            rethrow;
          }
        },
      );
      if (!confirmed) return;
    }
  }

  Future<void> _deleteSelectedIncomes() async {
    final count = _selectedIncomeIds.length;
    if (count == 0) return;

    final confirmed = await showDeleteConfirmation(
      context,
      entityLabel: count == 1 ? 'ingreso' : 'selected income entries',
      title: count == 1 ? 'Delete income' : 'Delete income entries',
      message: count == 1
          ? 'Delete this income entry?'
          : 'Delete the $count selected income entries?',
      dependencyEntityType: 'ingreso',
      dependencyIds: _selectedIncomeIds.toList(),
      onConfirmAsync: () async {
        try {
          final ids = _selectedIncomeIds.toList();
          for (final id in ids) {
            await ref.read(incomesRepositoryProvider).delete(id);
          }
          if (!mounted) return;
          ref.invalidate(incomesControllerProvider);
          setState(() => _selectedIncomeIds.clear());
          ToastHelper.showSuccess(
            context,
            count == 1 ? 'Income deleted.' : '$count income entries deleted.',
          );
        } catch (error) {
          if (!mounted) rethrow;
          ToastHelper.showError(
            context,
            buildActionErrorMessage(
              error,
              'Could not delete the income entries.',
            ),
          );
          rethrow;
        }
      },
    );
    if (!confirmed) return;
  }
}

class _IncomeForm extends ConsumerStatefulWidget {
  _IncomeForm({this.item});

  final Income? item;

  @override
  ConsumerState<_IncomeForm> createState() => _IncomeFormState();
}

class _IncomeFormState extends ConsumerState<_IncomeForm> {
  late final ScrollController _scrollController;
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _dateController;
  late final TextEditingController _recurrenceStartDateController;
  late final TextEditingController _referenceController;
  late final TextEditingController _notesController;
  late final FocusNode _titleFocusNode;
  late final FocusNode _customerFocusNode;
  late final FocusNode _estimateFocusNode;
  late final FocusNode _sourceExpenseFocusNode;
  late final FocusNode _categoryFocusNode;
  late final FocusNode _amountFocusNode;
  late final FocusNode _paymentMethodFocusNode;
  late final FocusNode _dateFocusNode;
  late final FocusNode _referenceFocusNode;
  late final FocusNode _notesFocusNode;
  PaymentMethod _paymentMethod = PaymentMethod.ach;
  bool _recurring = false;
  RecurrenceFrequency _recurrence = RecurrenceFrequency.none;
  final Set<int> _daysWeek = <int>{};
  String _iconKey = 'wallet';
  String _categoryValue = '';
  String _categoryDisplayLabel = '';
  String _customerValue = '';
  String _estimateValue = '';
  String _sourceExpenseValue = '';
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _titleFocusNode = FocusNode();
    _customerFocusNode = FocusNode();
    _estimateFocusNode = FocusNode();
    _sourceExpenseFocusNode = FocusNode();
    _categoryFocusNode = FocusNode();
    _amountFocusNode = FocusNode();
    _paymentMethodFocusNode = FocusNode();
    _dateFocusNode = FocusNode();
    _referenceFocusNode = FocusNode();
    _notesFocusNode = FocusNode();
    final item = widget.item;
    _categoryValue = item?.incomeCategoryId ?? '';
    _customerValue = item?.customerId ?? '';
    _estimateValue = item?.estimateId ?? '';
    _sourceExpenseValue = item?.sourceExpenseId ?? '';
    _titleController = seededTextController(item?.title ?? '');
    _amountController = seededTextController('0.00');
    if (item != null) {
      assignControllerText(
        _amountController,
        formatNumericValue(item.amount, decimalDigits: 2, useGrouping: true),
      );
    }
    _dateController = seededTextController(
      DateFormat('yyyy-MM-dd').format(item?.date ?? DateTime.now()),
    );
    _recurrenceStartDateController = seededTextController(
      DateFormat(
        'yyyy-MM-dd',
      ).format(item?.recurrenceStartDate ?? item?.date ?? DateTime.now()),
    );
    _referenceController = seededTextController(item?.reference);
    _notesController = seededTextController(item?.notes);
    _paymentMethod = item?.paymentMethod ?? PaymentMethod.ach;
    _recurring = item?.recurring ?? false;
    _recurrence = item?.recurrence ?? RecurrenceFrequency.none;
    _daysWeek
      ..clear()
      ..addAll(item?.daysWeek ?? const <int>[]);
    _iconKey = item?.iconKey ?? 'wallet';
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _titleController.dispose();
    _amountController.dispose();
    _dateController.dispose();
    _recurrenceStartDateController.dispose();
    _referenceController.dispose();
    _notesController.dispose();
    _titleFocusNode.dispose();
    _customerFocusNode.dispose();
    _estimateFocusNode.dispose();
    _sourceExpenseFocusNode.dispose();
    _categoryFocusNode.dispose();
    _amountFocusNode.dispose();
    _paymentMethodFocusNode.dispose();
    _dateFocusNode.dispose();
    _referenceFocusNode.dispose();
    _notesFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customersCatalog =
        ref.watch(customersControllerProvider).value ?? const <Customer>[];
    final expenseCategoriesCatalog =
        ref.watch(expenseCategoriesControllerProvider).value ??
        const <ExpenseCategory>[];
    final expenseCategoriesById = {
      for (final category in expenseCategoriesCatalog) category.id: category,
    };
    final categoriesCatalog =
        ref.watch(incomeCategoriesControllerProvider).value ??
        const <IncomeCategory>[];
    final estimatesCatalog =
        ref.watch(estimatesControllerProvider).value ?? const <SalesDocument>[];
    final expensesCatalog =
        ref.watch(expensesControllerProvider).value ?? const <Expense>[];
    final categoryOptions = categoriesCatalog
        .map((item) => _LookupOption(value: item.id, label: item.name))
        .toList();
    final categorySelectOptions = _ensureSelectedLookupOption(
      options: categoryOptions,
      currentValue: _categoryValue,
      fallbackLabel: _categoryDisplayLabel.isNotEmpty
          ? _categoryDisplayLabel
          : _categoryValue,
    );
    final customerOptions = customersCatalog
        .map(
          (item) =>
              _LookupOption(value: item.id, label: _clientOptionLabel(item)),
        )
        .toList();
    final customerSelectOptions = _ensureSelectedLookupOption(
      options: customerOptions,
      currentValue: _customerValue,
      fallbackLabel: _customerValue,
    );
    final estimateOptions = estimatesCatalog
        .map(
          (item) => _LookupOption(
            value: item.id,
            label: item.folio.trim().isEmpty ? item.id : item.folio,
          ),
        )
        .toList();
    final estimateSelectOptions = _ensureSelectedLookupOption(
      options: estimateOptions,
      currentValue: _estimateValue,
      fallbackLabel: _estimateValue,
    );
    final expenseOptions = expensesCatalog
        .map(
          (item) => _LookupOption(
            value: item.id,
            label: _expenseLinkLabel(
              item,
              categoriesById: expenseCategoriesById,
            ),
          ),
        )
        .toList();
    final expenseSelectOptions = _ensureSelectedLookupOption(
      options: expenseOptions,
      currentValue: _sourceExpenseValue,
      fallbackLabel: _sourceExpenseValue,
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
                      title: 'Income details',
                      titleIcon: FontAwesomeIcons.wallet.data,
                      headerBackgroundColor: AppColors.background,
                      child: Column(
                        children: [
                          FormFieldWrapper(
                            label: 'Income icon',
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
                                  hintText: trText('Income title'),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          _ResponsiveFormRow(
                            left: FocusTraversalOrder(
                              order: NumericFocusOrder(2),
                              child: FormFieldWrapper(
                                label: 'Customer',
                                child: _LookupSelectField(
                                  focusNode: _customerFocusNode,
                                  value: _customerValue,
                                  options: customerSelectOptions,
                                  emptyLabel: 'No linked customer',
                                  hintText: 'Select a customer',
                                  emptyStateMessage:
                                      'No customers yet. You can continue without linking one.',
                                  buttonLabel: 'Add customer',
                                  onAddPressed: _goToCreateClient,
                                  onChanged: (value) =>
                                      setState(() => _customerValue = value),
                                ),
                              ),
                            ),
                            right: FocusTraversalOrder(
                              order: NumericFocusOrder(3),
                              child: FormFieldWrapper(
                                label: 'Estimate',
                                child: _LookupSelectField(
                                  focusNode: _estimateFocusNode,
                                  value: _estimateValue,
                                  options: estimateSelectOptions,
                                  emptyLabel: 'No linked invoice',
                                  hintText: 'Select an invoice',
                                  emptyStateMessage:
                                      'No invoices yet. You can continue without linking one.',
                                  buttonLabel: 'Add estimate',
                                  onAddPressed: _goToCreateEstimate,
                                  onChanged: (value) =>
                                      setState(() => _estimateValue = value),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          FocusTraversalOrder(
                            order: NumericFocusOrder(4),
                            child: FormFieldWrapper(
                              label: 'Expense source',
                              child: _LookupSelectField(
                                focusNode: _sourceExpenseFocusNode,
                                value: _sourceExpenseValue,
                                options: expenseSelectOptions,
                                emptyLabel: 'No linked expense',
                                hintText: 'Link this income to an expense',
                                emptyStateMessage: 'No expenses to link.',
                                buttonLabel: 'Add expense',
                                onAddPressed: _goToCreateExpense,
                                onChanged: (value) =>
                                    setState(() => _sourceExpenseValue = value),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          FocusTraversalOrder(
                            order: NumericFocusOrder(5),
                            child: FormFieldWrapper(
                              label: 'Category',
                              child: _LookupSelectField(
                                focusNode: _categoryFocusNode,
                                value: _categoryValue,
                                options: categorySelectOptions,
                                emptyLabel: 'Uncategorized',
                                hintText: 'Select a category',
                                emptyStateMessage: 'No income categories yet.',
                                buttonLabel: 'Add category',
                                onAddPressed: _createIncomeCategory,
                                onChanged: (value) => setState(() {
                                  _categoryValue = value;
                                  _categoryDisplayLabel = '';
                                }),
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
                                      onPressed: _editIncomeCategory,
                                      icon: Icon(Icons.edit_rounded, size: 16),
                                      label: Text(trText('Edit category')),
                                    ),
                                  ),
                                  Focus(
                                    canRequestFocus: false,
                                    skipTraversal: true,
                                    child: TextButton.icon(
                                      onPressed: _deleteIncomeCategory,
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
                          SizedBox(height: 12),
                          _ResponsiveFormRow(
                            left: FocusTraversalOrder(
                              order: NumericFocusOrder(6),
                              child: CurrencyInput(
                                controller: _amountController,
                                label: 'Amount',
                                focusNode: _amountFocusNode,
                                textInputAction: TextInputAction.next,
                              ),
                            ),
                            right: FocusTraversalOrder(
                              order: NumericFocusOrder(7),
                              child: FormFieldWrapper(
                                label: 'Payment method',
                                child: DropdownButtonFormField<PaymentMethod>(
                                  focusNode: _paymentMethodFocusNode,
                                  initialValue: _paymentMethod,
                                  isExpanded: true,
                                  menuMaxHeight: 320,
                                  borderRadius: appMenuBorderRadius,
                                  dropdownColor: AppColors.muted,
                                  elevation: 0,
                                  icon: appDropdownIcon,
                                  style: appDropdownTextStyle,
                                  decoration: appDropdownDecoration(),
                                  items: PaymentMethod.values
                                      .map(
                                        (method) => DropdownMenuItem(
                                          value: method,
                                          child: Text(
                                            trText(method.label),
                                            overflow: TextOverflow.ellipsis,
                                            style: appDropdownTextStyle,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (value) {
                                    if (value == null) return;
                                    setState(() => _paymentMethod = value);
                                  },
                                ),
                              ),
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
                              order: NumericFocusOrder(8),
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
                              order: NumericFocusOrder(9),
                              child: FormFieldWrapper(
                                label: 'Reference',
                                child: TextField(
                                  focusNode: _referenceFocusNode,
                                  controller: _referenceController,
                                  textInputAction: TextInputAction.next,
                                  decoration: InputDecoration(
                                    hintText: trText('Folio or bank reference'),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 12),
                          FocusTraversalOrder(
                            order: NumericFocusOrder(10),
                            child: FormFieldWrapper(
                              label: 'Notes',
                              child: TextField(
                                focusNode: _notesFocusNode,
                                controller: _notesController,
                                textInputAction: TextInputAction.next,
                                maxLines: 4,
                                decoration: InputDecoration(
                                  hintText: trText('Additional comments'),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 12),
                    RecurrenceConfigurationCard(
                      title: 'Income recurrence',
                      titleIcon: FontAwesomeIcons.arrowsRotate.data,
                      isRecurring: _recurring,
                      frequency: _recurrence,
                      selectedWeekdays: _daysWeek,
                      startDateController: _recurrenceStartDateController,
                      startDateLabel: 'Start date',
                      startDateHelperText:
                          'The next occurrence is calculated from this date.',
                      onStartDateTap: _pickRecurrenceStartDate,
                      onRecurringChanged: (value) {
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
                    widget.item == null ? 'Record income' : 'Save income',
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
    final expenseById = {
      for (final item
          in (ref.read(expensesControllerProvider).value ?? const <Expense>[]))
        item.id: item,
    };
    final categoriesCatalog =
        ref.read(expenseCategoriesControllerProvider).value ??
        const <ExpenseCategory>[];
    final categoriesById = {
      for (final category in categoriesCatalog) category.id: category,
    };
    final expenseLabel = _sourceExpenseValue.trim().isEmpty
        ? ''
        : _expenseLinkLabel(
            expenseById[_sourceExpenseValue.trim()],
            categoriesById: categoriesById,
          );
    final item = Income(
      id: widget.item?.id ?? 'ing-${now.microsecondsSinceEpoch}',
      title: _titleController.text.trim(),
      incomeCategoryId: _categoryValue.trim(),
      customerId: _customerValue.trim(),
      documentId: _estimateValue.trim(),
      amount: parseNumericText(_amountController.text) ?? 0,
      paymentMethod: _paymentMethod,
      date: movementDate,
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
      recurrenceStartDate: _recurring ? recurrenceStartDate : null,
      iconKey: _iconKey,
      sourceExpenseId: _sourceExpenseValue.trim(),
      sourceExpenseName: expenseLabel,
      createdAt: widget.item?.createdAt ?? now,
      updatedAt: now,
    );

    setState(() => _isSaving = true);
    try {
      await ref.read(incomesRepositoryProvider).upsert(item);
      ref.invalidate(incomesControllerProvider);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        widget.item == null ? 'Income recorded.' : 'Income updated.',
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the income entry.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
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

  List<_LookupOption> _ensureSelectedLookupOption({
    required List<_LookupOption> options,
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
      _LookupOption(value: normalizedValue, label: fallbackLabel),
      ...options,
    ];
  }

  String _clientOptionLabel(Customer customer) {
    final name = customer.name.trim();
    final company = customer.company.trim();
    if (name.isNotEmpty &&
        company.isNotEmpty &&
        name.toLowerCase() != company.toLowerCase()) {
      return '$name · $company';
    }
    if (name.isNotEmpty) return name;
    if (company.isNotEmpty) return company;
    return customer.id;
  }

  void _goToCreateClient() {
    Navigator.of(context).pop();
    context.go('${RoutePaths.customers}?create=1');
  }

  void _goToCreateExpense() {
    Navigator.of(context).pop();
    context.go('${RoutePaths.expenses}?create=1');
  }

  Future<void> _createIncomeCategory() async {
    final nameController = TextEditingController();
    final descriptionController = TextEditingController();
    final result = await showDialog<Map<String, String>?>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(trText('New income category')),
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
                    hintText: trText('e.g. Service sales'),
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
          .read(incomesRepositoryProvider)
          .createCategory(name: name, description: description);
      ref.invalidate(incomeCategoriesControllerProvider);
      if (!mounted) return;
      setState(() {
        _categoryValue = categoryId;
        _categoryDisplayLabel = name;
      });
      ToastHelper.showSuccess(context, 'Income category created.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not create the income category.'),
      );
    }
  }

  bool _looksLikeUuid(String value) {
    return RegExp(
      r'^[0-9a-fA-F]{8}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{12}$',
    ).hasMatch(value.trim());
  }

  Future<void> _editIncomeCategory() async {
    final categoryId = _categoryValue.trim();
    if (!_looksLikeUuid(categoryId)) {
      ToastHelper.showWarning(
        context,
        'This category cannot be edited because it has no valid ID.',
      );
      return;
    }

    final categories =
        ref.read(incomeCategoriesControllerProvider).value ??
        const <IncomeCategory>[];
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
          title: Text(trText('Edit income category')),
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
          .read(incomesRepositoryProvider)
          .updateCategory(id: categoryId, name: name, description: description);
      ref.invalidate(incomeCategoriesControllerProvider);
      if (!mounted) return;
      setState(() => _categoryDisplayLabel = name);
      ToastHelper.showSuccess(context, 'Income category updated.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not update the income category.'),
      );
    }
  }

  Future<void> _deleteIncomeCategory() async {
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
        content: Text(trText('Delete this income category?')),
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
      await ref.read(incomesRepositoryProvider).deleteCategory(categoryId);
      ref.invalidate(incomeCategoriesControllerProvider);
      if (!mounted) return;
      setState(() {
        _categoryValue = '';
        _categoryDisplayLabel = '';
      });
      ToastHelper.showSuccess(context, 'Income category deleted.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not delete the income category.'),
      );
    }
  }

  void _goToCreateEstimate() {
    Navigator.of(context).pop();
    context.go('${RoutePaths.estimates}?create=1');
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

class _LookupOption {
  _LookupOption({required this.value, required this.label});

  final String value;
  final String label;
}

class _LookupSelectField extends StatelessWidget {
  _LookupSelectField({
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
  final List<_LookupOption> options;
  final String emptyLabel;
  final String hintText;
  final String emptyStateMessage;
  final String buttonLabel;
  final VoidCallback onAddPressed;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) {
      return _LookupEmptyState(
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

class _LookupEmptyState extends StatelessWidget {
  _LookupEmptyState({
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

class _RangeChip extends StatelessWidget {
  _RangeChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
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

const incomeProjectionOptions = <_ProjectionOption>[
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

class _RankingIncomeTable extends StatelessWidget {
  _RankingIncomeTable({
    required this.title,
    required this.valueLabel,
    required this.rows,
    this.countLabel = 'Moves',
  });

  final String title;
  final String valueLabel;
  final List<_RankingItem> rows;
  final String countLabel;

  @override
  Widget build(BuildContext context) {
    return AppDataTable(
      title: title,
      columns: [
        DataColumn(label: Text(trText('Name'))),
        DataColumn(label: Text(trText(countLabel))),
        DataColumn(label: Text(trText(valueLabel))),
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

class _RankingItem {
  _RankingItem({required this.name, required this.amount, required this.count});

  final String name;
  final double amount;
  final int count;
}

LineChartData _incomeChartData({
  required List<String> labels,
  required List<double> values,
  required Color color,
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
        color: color,
        barWidth: 2,
        dotData: FlDotData(
          show: singleValue,
          getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
            radius: 4.5,
            color: color,
            strokeWidth: 2,
            strokeColor: AppColors.white,
          ),
        ),
        belowBarData: BarAreaData(
          show: !singleValue,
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
                formatMoney(spot.y),
                TextStyle(color: AppColors.white, fontWeight: FontWeight.w700),
              ),
            )
            .toList(),
      ),
    ),
  );
}

(List<double>, List<String>) _buildIncomeSeriesForRange(
  List<Income> incomes,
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
        incomes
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
        incomes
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
      incomes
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

_ProjectedChartData _buildProjectedIncomeSeries(
  List<Income> incomes,
  _ProjectionOption option,
) {
  return option.isWeekly
      ? _buildProjectedIncomeWeeks(incomes, option.periodCount)
      : _buildProjectedIncomeMonths(incomes, option.periodCount);
}

_ProjectedChartData _buildProjectedIncomeWeeks(
  List<Income> incomes,
  int horizon,
) {
  final current = _buildHistoricalIncomeWeeks(incomes, weeks: 8);
  final source = [...current.values];
  final trend = _growthTrend(source);
  final labels = <String>[];
  final values = <double>[];
  var currentWeek = _startOfWeek(DateTime.now());

  for (var index = 0; index < horizon; index++) {
    currentWeek = currentWeek.add(Duration(days: 7));
    final projected = math
        .max(0, _weightedAverage(source) * (1 + (trend * 0.18)))
        .toDouble();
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

_ProjectedChartData _buildProjectedIncomeMonths(
  List<Income> incomes,
  int horizon,
) {
  final current = _buildHistoricalIncomeMonths(incomes, months: 6);
  final source = [...current.values];
  final trend = _growthTrend(source);
  final labels = <String>[];
  final values = <double>[];
  var currentMonth = DateTime(DateTime.now().year, DateTime.now().month);

  for (var index = 0; index < horizon; index++) {
    currentMonth = DateTime(currentMonth.year, currentMonth.month + 1);
    final projected = math
        .max(0, _weightedAverage(source) * (1 + (trend * 0.35)))
        .toDouble();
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

_ProjectedChartData _buildHistoricalIncomeWeeks(
  List<Income> incomes, {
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
      incomes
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

_ProjectedChartData _buildHistoricalIncomeMonths(
  List<Income> incomes, {
  required int months,
}) {
  if (incomes.isEmpty) {
    final currentMonth = DateTime(DateTime.now().year, DateTime.now().month);
    return _ProjectedChartData(
      labels: [DateFormat('MMM yy', currentIntlLocale()).format(currentMonth)],
      values: const [0],
      total: 0,
    );
  }

  final monthTotals = <DateTime, double>{};
  for (final item in incomes) {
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

List<Income> _filterIncomesByRange(List<Income> incomes, DateTimeRange? range) {
  if (range == null) return incomes;
  final start = DateUtils.dateOnly(range.start);
  final end = DateUtils.dateOnly(
    range.end,
  ).add(Duration(hours: 23, minutes: 59, seconds: 59));
  return incomes
      .where((item) => !item.date.isBefore(start) && !item.date.isAfter(end))
      .toList();
}

String _formatDateRange(DateTimeRange range) {
  final formatter = DateFormat('MMM d, yyyy', currentIntlLocale());
  return '${formatter.format(range.start)} - ${formatter.format(range.end)}';
}

List<_RankingItem> _incomeByClient(
  List<Income> incomes,
  Map<String, Customer> customers,
) {
  final map = <String, _MutableRanking>{};
  for (final item in incomes) {
    final ranking = map.putIfAbsent(
      item.customerId,
      () => _MutableRanking(
        name: customers[item.customerId]?.name ?? item.customerId,
      ),
    );
    ranking.amount += item.amount;
    ranking.count += 1;
  }
  return map.values
      .map(
        (item) => _RankingItem(
          name: item.name,
          amount: item.amount,
          count: item.count,
        ),
      )
      .toList()
    ..sort((a, b) => b.amount.compareTo(a.amount));
}

List<_RankingItem> _incomeByProduct(
  List<DocumentLine> details,
  Map<String, SalesDocument> estimates,
  Map<String, Product> products,
) {
  final map = <String, _MutableRanking>{};
  for (final item in details) {
    final estimate = estimates[item.estimateId];
    if (estimate == null) continue;
    final key = item.productId;
    final ranking = map.putIfAbsent(
      key,
      () => _MutableRanking(name: products[key]?.name ?? item.concept),
    );
    ranking.amount += item.amount;
    ranking.count += 1;
  }
  return map.values
      .map(
        (item) => _RankingItem(
          name: item.name,
          amount: item.amount,
          count: item.count,
        ),
      )
      .toList()
    ..sort((a, b) => b.amount.compareTo(a.amount));
}

String _paymentMethodLabel(PaymentMethod method) {
  return method.label;
}

String _expenseSourceLabel(Expense? expense) {
  if (expense == null) return '';
  final title = expense.title.trim();
  final desc = expense.description.trim();
  final provider = expense.vendor.trim();
  final focus = title.isNotEmpty
      ? title
      : (desc.isNotEmpty
            ? desc
            : (provider.isNotEmpty ? provider : trText('Expense')));
  final date = DateFormat(
    'MM/dd/yyyy',
    currentIntlLocale(),
  ).format(expense.date);
  return '$focus · $date · ${formatMoney(expense.amount)}';
}

bool _looksLikeUuid(String value) {
  return RegExp(
    r'^[0-9a-fA-F]{8}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{4}\-[0-9a-fA-F]{12}$',
  ).hasMatch(value.trim());
}

String _expenseLinkLabel(
  Expense? expense, {
  required Map<String, ExpenseCategory> categoriesById,
}) {
  if (expense == null) return '';
  final title = expense.title.trim();
  final desc = expense.description.trim();
  final provider = expense.vendor.trim();
  final focus = title.isNotEmpty
      ? title
      : (desc.isNotEmpty
            ? desc
            : (provider.isNotEmpty ? provider : trText('Expense')));
  final rawCategory = expense.expenseCategoryId.trim();
  final resolvedCategory =
      categoriesById[rawCategory]?.name ??
      (rawCategory.isNotEmpty && !_looksLikeUuid(rawCategory)
          ? rawCategory
          : '');
  final amount = formatMoney(expense.amount);
  if (resolvedCategory.isEmpty) return '$focus · $amount';
  return '$focus · $amount · $resolvedCategory';
}

class _MutableRanking {
  _MutableRanking({required this.name});

  final String name;
  double amount = 0;
  int count = 0;
}

String _incomeCustomerLabel(Customer customer) {
  final name = customer.name.trim();
  final company = customer.company.trim();
  if (name.isNotEmpty && company.isNotEmpty && name != company) {
    return '$name · $company';
  }
  return name.isNotEmpty ? name : company;
}
