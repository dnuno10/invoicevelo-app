import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/platform/file_download.dart';
import 'package:invoicevelo/features/customers/application/customers_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/expenses/application/expenses_controller.dart';
import 'package:invoicevelo/features/incomes/application/incomes_controller.dart';
import 'package:invoicevelo/features/reports/application/report_builders.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/features/vendors/application/vendors_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// Unfiltered customer list (the customers page provider follows its search).
final _reportCustomersProvider = FutureProvider.autoDispose<List<Customer>>(
  (ref) => ref.watch(customersRepositoryProvider).getAll(),
);

final _reportInputsProvider = FutureProvider.autoDispose<ReportInputs>((
  ref,
) async {
  final results = await Future.wait<Object>([
    ref.watch(companyProfileControllerProvider.future),
    ref.watch(documentsControllerProvider.future),
    ref.watch(incomesControllerProvider.future),
    ref.watch(incomeCategoriesControllerProvider.future),
    ref.watch(expensesControllerProvider.future),
    ref.watch(expenseCategoriesControllerProvider.future),
    ref.watch(vendorsCatalogControllerProvider.future),
    ref.watch(_reportCustomersProvider.future),
  ]);
  return ReportInputs(
    company: results[0] as CompanyProfile,
    documents: results[1] as List<SalesDocument>,
    incomes: results[2] as List<Income>,
    incomeCategories: results[3] as List<IncomeCategory>,
    expenses: results[4] as List<Expense>,
    expenseCategories: results[5] as List<ExpenseCategory>,
    vendors: results[6] as List<Vendor>,
    customers: results[7] as List<Customer>,
  );
});

enum _ReportKind { aging, salesTax, profitLoss, form1099, statement }

extension on _ReportKind {
  String get title {
    switch (this) {
      case _ReportKind.aging:
        return 'A/R Aging';
      case _ReportKind.salesTax:
        return 'Sales Tax Liability';
      case _ReportKind.profitLoss:
        return 'Profit & Loss';
      case _ReportKind.form1099:
        return '1099-NEC Vendors';
      case _ReportKind.statement:
        return 'Customer Statement';
    }
  }

  String get description {
    switch (this) {
      case _ReportKind.aging:
        return 'Who owes you, and how late.';
      case _ReportKind.salesTax:
        return 'What to file with each state.';
      case _ReportKind.profitLoss:
        return 'Income and expenses by Schedule C line.';
      case _ReportKind.form1099:
        return 'Contractors you must report.';
      case _ReportKind.statement:
        return 'Running balance to send a customer.';
    }
  }

  IconData get icon {
    switch (this) {
      case _ReportKind.aging:
        return Icons.hourglass_bottom_rounded;
      case _ReportKind.salesTax:
        return Icons.account_balance_rounded;
      case _ReportKind.profitLoss:
        return Icons.stacked_line_chart_rounded;
      case _ReportKind.form1099:
        return Icons.badge_outlined;
      case _ReportKind.statement:
        return Icons.request_page_outlined;
    }
  }

  bool get usesPeriod =>
      this == _ReportKind.salesTax ||
      this == _ReportKind.profitLoss ||
      this == _ReportKind.statement;

  bool get usesBasis =>
      this == _ReportKind.salesTax || this == _ReportKind.profitLoss;
}

class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  _ReportKind _kind = _ReportKind.aging;
  PeriodPreset _preset = PeriodPreset.fiscalYtd;
  DateTimeRange? _customRange;
  AccountingBasis? _basis;
  DateTime _asOf = DateTime.now();
  late int _taxYear;
  String? _customerId;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    // 1099s are filed in January for the year that just ended.
    _taxYear = now.month <= 3 ? now.year - 1 : now.year;
  }

  ReportData _build(ReportInputs inputs) {
    final company = inputs.company;
    final basis = _basis ?? company.accountingBasis;
    final period = resolvePeriod(
      _preset,
      today: DateTime.now(),
      fiscalStartMonth: company.fiscalYearStartMonth,
      customStart: _customRange?.start,
      customEnd: _customRange?.end,
    );
    switch (_kind) {
      case _ReportKind.aging:
        return buildArAging(inputs, _asOf);
      case _ReportKind.salesTax:
        return buildSalesTaxLiability(inputs, period, basis);
      case _ReportKind.profitLoss:
        return buildProfitAndLoss(inputs, period, basis);
      case _ReportKind.form1099:
        return buildForm1099Report(inputs, _taxYear);
      case _ReportKind.statement:
        final id = _resolvedCustomerId(inputs);
        if (id == null) {
          return const ReportData(
            title: 'Customer Statement',
            subtitle: 'Pick a customer',
            columns: [],
            rows: [],
            emptyMessage:
                'Add a customer and an invoice to create a statement.',
          );
        }
        return buildCustomerStatement(inputs, id, period);
    }
  }

  String? _resolvedCustomerId(ReportInputs inputs) {
    if (_customerId != null && inputs.customersById.containsKey(_customerId)) {
      return _customerId;
    }
    // Default to the customer with the largest open balance.
    final open = openInvoicesAsOf(inputs, DateTime.now());
    if (open.isNotEmpty) {
      final totals = <String, double>{};
      for (final o in open) {
        totals[o.invoice.customerId] =
            (totals[o.invoice.customerId] ?? 0) + o.balance;
      }
      final best = totals.entries.reduce((a, b) => a.value >= b.value ? a : b);
      if (inputs.customersById.containsKey(best.key)) return best.key;
    }
    return inputs.customers.isEmpty ? null : inputs.customers.first.id;
  }

  String _fileStem(ReportData data) {
    final slug = data.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final d = DateTime.now();
    final stamp =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return '$slug-$stamp';
  }

  Future<void> _exportCsv(ReportData data) async {
    final csv = data.toCsv();
    final saved = await downloadTextFile(
      '${_fileStem(data)}.csv',
      csv,
      mimeType: 'text/csv',
    );
    if (!mounted) return;
    if (saved) {
      ToastHelper.showSuccess(context, 'CSV downloaded.');
    } else {
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      ToastHelper.showSuccess(context, 'CSV copied to the clipboard.');
    }
  }

  Future<void> _exportPdf(ReportData data, CompanyProfile company) async {
    try {
      final bytes = await buildReportPdf(data, company);
      await Printing.sharePdf(bytes: bytes, filename: '${_fileStem(data)}.pdf');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not create the PDF.'),
      );
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange:
          _customRange ??
          DateTimeRange(start: DateTime(now.year, now.month), end: now),
    );
    if (picked == null) return;
    setState(() {
      _customRange = picked;
      _preset = PeriodPreset.custom;
    });
  }

  Future<void> _pickAsOf() async {
    final now = DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _asOf,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null) setState(() => _asOf = picked);
  }

  @override
  Widget build(BuildContext context) {
    final inputsAsync = ref.watch(_reportInputsProvider);
    final inputs = inputsAsync.value;
    final data = inputs == null ? null : _build(inputs);

    return ListView(
      children: [
        PageHeader(
          title: 'Reports',
          subtitle:
              'Receivables, sales tax, profit and 1099 reporting for your business.',
          actions: [
            OutlinedButton.icon(
              onPressed: data == null || data.isEmpty
                  ? null
                  : () => _exportCsv(data),
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('Export CSV'),
            ),
            ElevatedButton.icon(
              onPressed: data == null || data.isEmpty
                  ? null
                  : () => _exportPdf(data, inputs!.company),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Download PDF'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _ReportPicker(
          selected: _kind,
          onSelected: (kind) => setState(() => _kind = kind),
        ),
        const SizedBox(height: 12),
        if (inputs != null) _buildControls(inputs),
        const SizedBox(height: 12),
        inputsAsync.when(
          loading: () => LoadingStateWidget(message: 'Building report...'),
          error: (error, _) => ErrorStateWidget(
            message: buildActionErrorMessage(
              error,
              'Could not load report data.',
            ),
            onRetry: () => ref.invalidate(_reportInputsProvider),
          ),
          data: (_) => _ReportView(data: data!),
        ),
      ],
    );
  }

  Widget _buildControls(ReportInputs inputs) {
    final company = inputs.company;
    final basis = _basis ?? company.accountingBasis;
    final children = <Widget>[];

    if (_kind == _ReportKind.statement) {
      final customers = [...inputs.customers]
        ..sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
      final selected = _resolvedCustomerId(inputs);
      if (selected != null) {
        children.add(
          SizedBox(
            width: 280,
            child: SelectField<String>(
              label: 'Customer',
              value: selected,
              options: customers.map((c) => c.id).toList(),
              labelOf: (id) => inputs.customerName(id),
              onChanged: (id) => setState(() => _customerId = id),
            ),
          ),
        );
      }
    }

    if (_kind.usesPeriod) {
      final period = resolvePeriod(
        _preset,
        today: DateTime.now(),
        fiscalStartMonth: company.fiscalYearStartMonth,
        customStart: _customRange?.start,
        customEnd: _customRange?.end,
      );
      children.add(
        SizedBox(
          width: 220,
          child: SelectField<PeriodPreset>(
            label: 'Period',
            value: _preset,
            options: PeriodPreset.values,
            labelOf: (p) => p.label,
            onChanged: (p) {
              if (p == PeriodPreset.custom) {
                _pickCustomRange();
              } else if (p != null) {
                setState(() => _preset = p);
              }
            },
          ),
        ),
      );
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: TextButton.icon(
            onPressed: _pickCustomRange,
            icon: const Icon(Icons.date_range_rounded, size: 18),
            label: Text(period.rangeLabel),
          ),
        ),
      );
    }

    if (_kind.usesBasis) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: SegmentedButton<AccountingBasis>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: AccountingBasis.cash, label: Text('Cash')),
              ButtonSegment(
                value: AccountingBasis.accrual,
                label: Text('Accrual'),
              ),
            ],
            selected: {basis},
            onSelectionChanged: (v) => setState(() => _basis = v.first),
          ),
        ),
      );
    }

    if (_kind == _ReportKind.aging) {
      children.add(
        SizedBox(
          width: 200,
          child: DatePickerField(
            label: 'As of',
            value: _asOf,
            onTap: _pickAsOf,
          ),
        ),
      );
    }

    if (_kind == _ReportKind.form1099) {
      final now = DateTime.now().year;
      children.add(
        SizedBox(
          width: 180,
          child: SelectField<int>(
            label: 'Tax year',
            value: _taxYear,
            options: [for (var y = now; y >= now - 4; y--) y],
            labelOf: (y) => '$y',
            onChanged: (y) => setState(() => _taxYear = y ?? _taxYear),
          ),
        ),
      );
    }

    return FilterBar(children: children);
  }
}

class _ReportPicker extends StatelessWidget {
  const _ReportPicker({required this.selected, required this.onSelected});

  final _ReportKind selected;
  final ValueChanged<_ReportKind> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final kind in _ReportKind.values)
          _ReportTile(
            kind: kind,
            selected: kind == selected,
            onTap: () => onSelected(kind),
          ),
      ],
    );
  }
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({
    required this.kind,
    required this.selected,
    required this.onTap,
  });

  final _ReportKind kind;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppHoverRise(
      lift: 3,
      child: SizedBox(
        width: 220,
        child: Material(
          color: selected ? AppColors.tileBlue : AppColors.container,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            hoverColor: selected ? Colors.white.withValues(alpha: 0.08) : null,
            splashColor: selected ? Colors.white.withValues(alpha: 0.12) : null,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected ? AppColors.tileBlue : AppColors.border,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    kind.icon,
                    size: 22,
                    color: selected ? Colors.white : AppColors.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kind.title,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: selected
                                ? Colors.white
                                : AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          kind.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: selected
                                ? Colors.white.withValues(alpha: 0.9)
                                : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Color _toneColor(HighlightTone tone) {
  switch (tone) {
    case HighlightTone.neutral:
      return AppColors.textPrimary;
    case HighlightTone.positive:
      return AppColors.success;
    case HighlightTone.warning:
      return AppColors.warning;
    case HighlightTone.negative:
      return AppColors.error;
  }
}

class _ReportView extends StatelessWidget {
  const _ReportView({required this.data});

  final ReportData data;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data.highlights.isNotEmpty)
          LayoutBuilder(
            builder: (context, constraints) {
              final perRow = constraints.maxWidth >= 900
                  ? 4
                  : constraints.maxWidth >= 560
                  ? 2
                  : 1;
              final width = (constraints.maxWidth - (perRow - 1) * 10) / perRow;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final h in data.highlights)
                    SizedBox(
                      width: width,
                      child: SectionCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              h.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textMuted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              h.value,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: _toneColor(h.tone),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        const SizedBox(height: 12),
        SectionCard(
          title: data.title,
          trailing: Text(
            data.subtitle,
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
          child: data.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      data.emptyMessage,
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                )
              : _ReportTable(data: data),
        ),
        if (data.notes.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.muted,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final note in data.notes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 15,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            note,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

String _cellText(Object? value) {
  if (value == null) return '';
  if (value is double) return formatMoney(value);
  return value.toString();
}

class _ReportTable extends StatelessWidget {
  const _ReportTable({required this.data});

  final ReportData data;

  @override
  Widget build(BuildContext context) {
    final minWidth = data.columns.length * 120.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth < minWidth
            ? minWidth
            : constraints.maxWidth;
        final table = SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _line(data.columns.map((c) => c.label).toList(), header: true),
              for (final row in data.rows) _row(row),
            ],
          ),
        );
        if (width == constraints.maxWidth) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: table,
        );
      },
    );
  }

  Widget _row(ReportRow row) {
    return _line(
      row.cells.map(_cellText).toList(),
      kind: row.kind,
      indent: row.indent,
      negatives: row.cells.map((c) => c is double && c < -0.005).toList(),
    );
  }

  Widget _line(
    List<String> cells, {
    bool header = false,
    ReportRowKind kind = ReportRowKind.normal,
    int indent = 0,
    List<bool>? negatives,
  }) {
    final strong = header || kind != ReportRowKind.normal;
    final background = switch (kind) {
      ReportRowKind.total => AppColors.muted,
      ReportRowKind.section => AppColors.muted,
      _ when header => AppColors.muted,
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: header || kind == ReportRowKind.total
            ? BorderRadius.circular(8)
            : null,
        border: header || kind == ReportRowKind.total
            ? null
            : Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < data.columns.length; i++)
            Expanded(
              flex: data.columns[i].flex,
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? indent * 18.0 : 8),
                child: Text(
                  i < cells.length ? cells[i] : '',
                  textAlign: data.columns[i].numeric
                      ? TextAlign.right
                      : TextAlign.left,
                  style: TextStyle(
                    fontSize: header ? 12 : 13,
                    fontWeight: header
                        ? FontWeight.w700
                        : kind == ReportRowKind.total
                        ? FontWeight.w800
                        : strong
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: header
                        ? AppColors.textSecondary
                        : (negatives != null &&
                              i < negatives.length &&
                              negatives[i])
                        ? AppColors.error
                        : indent > 0
                        ? AppColors.textSecondary
                        : AppColors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Letter-size PDF of any report, with the company header.
Future<Uint8List> buildReportPdf(
  ReportData data,
  CompanyProfile company,
) async {
  final doc = pw.Document(title: data.title, author: company.displayName);
  final navy = PdfColor.fromHex('#111832');
  final grey = PdfColor.fromHex('#5B6275');
  final light = PdfColor.fromHex('#F2F4F8');
  final address = company.postalAddress.lines.join(' · ');

  pw.Widget cell(String text, ReportColumn col, {bool bold = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: pw.Text(
          text,
          textAlign: col.numeric ? pw.TextAlign.right : pw.TextAlign.left,
          style: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(36),
      header: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      company.displayName,
                      style: pw.TextStyle(
                        fontSize: 13,
                        fontWeight: pw.FontWeight.bold,
                        color: navy,
                      ),
                    ),
                    if (address.isNotEmpty)
                      pw.Text(
                        address,
                        style: pw.TextStyle(fontSize: 8.5, color: grey),
                      ),
                    if (company.taxId.trim().isNotEmpty)
                      pw.Text(
                        'EIN ${company.taxId.trim()}',
                        style: pw.TextStyle(fontSize: 8.5, color: grey),
                      ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    data.title,
                    style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                      color: navy,
                    ),
                  ),
                  pw.Text(
                    data.subtitle,
                    style: pw.TextStyle(fontSize: 8.5, color: grey),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Divider(color: light, thickness: 1),
          pw.SizedBox(height: 6),
        ],
      ),
      footer: (context) => pw.Row(
        children: [
          pw.Text(
            'Generated ${formatAppDate(DateTime.now())}',
            style: pw.TextStyle(fontSize: 7.5, color: grey),
          ),
          pw.Spacer(),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: pw.TextStyle(fontSize: 7.5, color: grey),
          ),
        ],
      ),
      build: (context) => [
        if (data.highlights.isNotEmpty)
          pw.Row(
            children: [
              for (final h in data.highlights)
                pw.Expanded(
                  child: pw.Container(
                    margin: const pw.EdgeInsets.only(right: 6),
                    padding: const pw.EdgeInsets.all(8),
                    decoration: pw.BoxDecoration(
                      color: light,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          h.label,
                          style: pw.TextStyle(fontSize: 7.5, color: grey),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          h.value,
                          style: pw.TextStyle(
                            fontSize: 12,
                            fontWeight: pw.FontWeight.bold,
                            color: navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        pw.SizedBox(height: 12),
        pw.Table(
          columnWidths: {
            for (var i = 0; i < data.columns.length; i++)
              i: pw.FlexColumnWidth(data.columns[i].flex.toDouble()),
          },
          border: pw.TableBorder(
            horizontalInside: pw.BorderSide(color: light, width: 0.6),
          ),
          children: [
            pw.TableRow(
              decoration: pw.BoxDecoration(color: light),
              repeat: true,
              children: [
                for (final c in data.columns) cell(c.label, c, bold: true),
              ],
            ),
            for (final row in data.rows)
              pw.TableRow(
                decoration: row.kind == ReportRowKind.total
                    ? pw.BoxDecoration(color: light)
                    : null,
                children: [
                  for (var i = 0; i < data.columns.length; i++)
                    cell(
                      '${i == 0 ? '    ' * row.indent : ''}${_cellText(i < row.cells.length ? row.cells[i] : null)}',
                      data.columns[i],
                      bold: row.kind != ReportRowKind.normal,
                    ),
                ],
              ),
          ],
        ),
        if (data.notes.isNotEmpty) ...[
          pw.SizedBox(height: 14),
          for (final note in data.notes)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text(
                '• $note',
                style: pw.TextStyle(fontSize: 8, color: grey),
              ),
            ),
        ],
      ],
    ),
  );
  return doc.save();
}
