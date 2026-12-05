import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';

/// Pure report builders. Every function here takes plain data and returns a
/// [ReportData] the page renders as a table, a CSV file or a PDF.
///
/// These reports are bookkeeping aids, not tax advice.

enum ReportRowKind { normal, section, subtotal, total }

class ReportColumn {
  const ReportColumn(this.label, {this.numeric = false, this.flex = 2});

  final String label;
  final bool numeric;
  final int flex;
}

/// A cell is a `String`, a `double` (money) or `null` (empty).
class ReportRow {
  const ReportRow(
    this.cells, {
    this.kind = ReportRowKind.normal,
    this.indent = 0,
  });

  final List<Object?> cells;
  final ReportRowKind kind;
  final int indent;
}

enum HighlightTone { neutral, positive, warning, negative }

class ReportHighlight {
  const ReportHighlight(
    this.label,
    this.value, {
    this.tone = HighlightTone.neutral,
  });

  final String label;
  final String value;
  final HighlightTone tone;
}

class ReportData {
  const ReportData({
    required this.title,
    required this.subtitle,
    required this.columns,
    required this.rows,
    this.highlights = const [],
    this.notes = const [],
    this.emptyMessage = 'Nothing to report for this period.',
  });

  final String title;
  final String subtitle;
  final List<ReportColumn> columns;
  final List<ReportRow> rows;
  final List<ReportHighlight> highlights;
  final List<String> notes;
  final String emptyMessage;

  bool get isEmpty => rows.isEmpty;

  String toCsv() {
    String esc(String v) {
      if (v.contains(RegExp(r'[",\n]'))) {
        return '"${v.replaceAll('"', '""')}"';
      }
      return v;
    }

    String cell(Object? v) {
      if (v == null) return '';
      if (v is double) return v.toStringAsFixed(2);
      return v.toString();
    }

    final buffer = StringBuffer()
      ..writeln(esc(title))
      ..writeln(esc(subtitle))
      ..writeln()
      ..writeln(columns.map((c) => esc(c.label)).join(','));
    for (final row in rows) {
      final cells = <String>[];
      for (var i = 0; i < row.cells.length; i++) {
        var text = cell(row.cells[i]);
        if (i == 0 && row.indent > 0) text = '${'  ' * row.indent}$text';
        cells.add(esc(text));
      }
      buffer.writeln(cells.join(','));
    }
    if (notes.isNotEmpty) {
      buffer.writeln();
      for (final note in notes) {
        buffer.writeln(esc(note));
      }
    }
    return buffer.toString();
  }
}

/// Inclusive date range (whole days).
class ReportPeriod {
  ReportPeriod(DateTime start, DateTime end, {required this.label})
    : start = DateTime(start.year, start.month, start.day),
      end = DateTime(end.year, end.month, end.day);

  final DateTime start;
  final DateTime end;
  final String label;

  bool contains(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return !d.isBefore(start) && !d.isAfter(end);
  }

  bool isBeforeStart(DateTime date) =>
      DateTime(date.year, date.month, date.day).isBefore(start);

  String get rangeLabel => '${formatAppDate(start)} – ${formatAppDate(end)}';
}

enum PeriodPreset {
  thisMonth,
  lastMonth,
  thisQuarter,
  lastQuarter,
  fiscalYtd,
  lastFiscalYear,
  custom,
}

extension PeriodPresetLabel on PeriodPreset {
  String get label {
    switch (this) {
      case PeriodPreset.thisMonth:
        return 'This month';
      case PeriodPreset.lastMonth:
        return 'Last month';
      case PeriodPreset.thisQuarter:
        return 'This quarter';
      case PeriodPreset.lastQuarter:
        return 'Last quarter';
      case PeriodPreset.fiscalYtd:
        return 'Fiscal year to date';
      case PeriodPreset.lastFiscalYear:
        return 'Last fiscal year';
      case PeriodPreset.custom:
        return 'Custom range';
    }
  }
}

/// First day of the fiscal year that contains [date].
DateTime fiscalYearStart(DateTime date, int startMonth) {
  final m = startMonth.clamp(1, 12);
  final year = date.month >= m ? date.year : date.year - 1;
  return DateTime(year, m);
}

/// US convention: a fiscal year is named after the calendar year it ends in.
String fiscalYearLabel(DateTime fyStart) {
  if (fyStart.month == 1) return '${fyStart.year}';
  return 'FY${fyStart.year + 1}';
}

ReportPeriod resolvePeriod(
  PeriodPreset preset, {
  required DateTime today,
  required int fiscalStartMonth,
  DateTime? customStart,
  DateTime? customEnd,
}) {
  final fy = fiscalYearStart(today, fiscalStartMonth);
  switch (preset) {
    case PeriodPreset.thisMonth:
      return ReportPeriod(
        DateTime(today.year, today.month),
        DateTime(today.year, today.month + 1, 0),
        label: 'This month',
      );
    case PeriodPreset.lastMonth:
      return ReportPeriod(
        DateTime(today.year, today.month - 1),
        DateTime(today.year, today.month, 0),
        label: 'Last month',
      );
    case PeriodPreset.thisQuarter:
    case PeriodPreset.lastQuarter:
      final offset = (today.year - fy.year) * 12 + today.month - fy.month;
      var quarter = offset ~/ 3;
      if (preset == PeriodPreset.lastQuarter) quarter -= 1;
      final start = DateTime(fy.year, fy.month + quarter * 3);
      final end = DateTime(start.year, start.month + 3, 0);
      final fyOfStart = fiscalYearStart(start, fiscalStartMonth);
      final q =
          ((start.year - fyOfStart.year) * 12 +
                  start.month -
                  fyOfStart.month) ~/
              3 +
          1;
      return ReportPeriod(
        start,
        end,
        label: 'Q$q ${fiscalYearLabel(fyOfStart)}',
      );
    case PeriodPreset.fiscalYtd:
      return ReportPeriod(fy, today, label: '${fiscalYearLabel(fy)} to date');
    case PeriodPreset.lastFiscalYear:
      final start = DateTime(fy.year - 1, fy.month);
      return ReportPeriod(
        start,
        DateTime(fy.year, fy.month, 0),
        label: fiscalYearLabel(start),
      );
    case PeriodPreset.custom:
      final s = customStart ?? DateTime(today.year, today.month);
      final e = customEnd ?? today;
      return ReportPeriod(s, e, label: 'Custom range');
  }
}

/// Everything the reports read, loaded once.
class ReportInputs {
  ReportInputs({
    required this.company,
    required List<SalesDocument> documents,
    required this.incomes,
    required this.incomeCategories,
    required this.expenses,
    required this.expenseCategories,
    required this.vendors,
    required this.customers,
  }) : invoices = documents.where((d) => d.isInvoice).toList();

  final CompanyProfile company;
  final List<SalesDocument> invoices;
  final List<Income> incomes;
  final List<IncomeCategory> incomeCategories;
  final List<Expense> expenses;
  final List<ExpenseCategory> expenseCategories;
  final List<Vendor> vendors;
  final List<Customer> customers;

  late final Map<String, SalesDocument> invoicesById = {
    for (final d in invoices) d.id: d,
  };
  late final Map<String, Customer> customersById = {
    for (final c in customers) c.id: c,
  };

  /// Issued and not void: these count toward receivables and sales.
  static bool isPosted(SalesDocument d) =>
      d.isInvoice && d.status != DocumentStatus.draft && !d.isVoid;

  /// Payments recorded against a posted invoice.
  Iterable<({Income payment, SalesDocument invoice})>
  get invoicePayments sync* {
    for (final income in incomes) {
      if (income.documentId.isEmpty) continue;
      final doc = invoicesById[income.documentId];
      if (doc == null || !isPosted(doc)) continue;
      yield (payment: income, invoice: doc);
    }
  }

  String customerName(String id) =>
      customersById[id]?.displayName ?? 'Unknown customer';
}

double _round(double v) => (v * 100).roundToDouble() / 100;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String _percent(double p) {
  final s = p
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '$s%';
}

// ---------------------------------------------------------------------------
// A/R aging
// ---------------------------------------------------------------------------

const agingBuckets = ['Current', '1–30', '31–60', '61–90', '90+'];

int agingBucketFor(int daysPastDue) {
  if (daysPastDue <= 0) return 0;
  if (daysPastDue <= 30) return 1;
  if (daysPastDue <= 60) return 2;
  if (daysPastDue <= 90) return 3;
  return 4;
}

class OpenInvoice {
  OpenInvoice(this.invoice, this.balance, this.daysPastDue);

  final SalesDocument invoice;
  final double balance;
  final int daysPastDue;

  int get bucket => agingBucketFor(daysPastDue);
}

/// Posted invoices with a balance as of [asOf] (payments after [asOf] are
/// ignored, so past dates show the historical picture).
List<OpenInvoice> openInvoicesAsOf(
  ReportInputs inputs,
  DateTime asOf, {
  String? customerId,
}) {
  final day = _day(asOf);
  final paid = <String, double>{};
  for (final p in inputs.invoicePayments) {
    if (_day(p.payment.date).isAfter(day)) continue;
    paid[p.invoice.id] = (paid[p.invoice.id] ?? 0) + p.payment.amount;
  }
  final result = <OpenInvoice>[];
  for (final doc in inputs.invoices) {
    if (!ReportInputs.isPosted(doc)) continue;
    if (customerId != null && doc.customerId != customerId) continue;
    if (_day(doc.issueDate).isAfter(day)) continue;
    final balance = _round(doc.total - (paid[doc.id] ?? 0));
    if (balance <= 0.005) continue;
    final days = day.difference(_day(doc.dueDate)).inDays;
    result.add(OpenInvoice(doc, balance, days));
  }
  return result;
}

ReportData buildArAging(ReportInputs inputs, DateTime asOf) {
  final open = openInvoicesAsOf(inputs, asOf);
  final byCustomer = <String, List<OpenInvoice>>{};
  for (final o in open) {
    byCustomer.putIfAbsent(o.invoice.customerId, () => []).add(o);
  }
  List<double> sums(Iterable<OpenInvoice> items) {
    final b = List<double>.filled(5, 0);
    for (final o in items) {
      b[o.bucket] += o.balance;
    }
    return b.map(_round).toList();
  }

  final customerIds = byCustomer.keys.toList()
    ..sort((a, b) {
      final ta = byCustomer[a]!.fold<double>(0, (s, o) => s + o.balance);
      final tb = byCustomer[b]!.fold<double>(0, (s, o) => s + o.balance);
      return tb.compareTo(ta);
    });

  final rows = <ReportRow>[];
  for (final id in customerIds) {
    final items = byCustomer[id]!
      ..sort((a, b) => a.invoice.dueDate.compareTo(b.invoice.dueDate));
    final b = sums(items);
    rows.add(
      ReportRow([
        inputs.customerName(id),
        ...b,
        _round(b.fold(0, (s, v) => s + v)),
      ], kind: ReportRowKind.subtotal),
    );
    for (final o in items) {
      final cells = List<Object?>.filled(5, null);
      cells[o.bucket] = o.balance;
      final age = o.daysPastDue > 0
          ? '${o.daysPastDue} days late'
          : 'due ${formatAppDate(o.invoice.dueDate)}';
      rows.add(
        ReportRow([
          '${o.invoice.number} · $age',
          ...cells,
          o.balance,
        ], indent: 1),
      );
    }
  }
  final totals = sums(open);
  final grand = _round(totals.fold(0, (s, v) => s + v));
  if (rows.isNotEmpty) {
    rows.add(ReportRow(['Total', ...totals, grand], kind: ReportRowKind.total));
  }
  final overdue = _round(grand - totals[0]);
  return ReportData(
    title: 'A/R Aging',
    subtitle: 'Open balances as of ${formatAppDate(asOf)}',
    columns: const [
      ReportColumn('Customer / invoice', flex: 4),
      ReportColumn('Current', numeric: true),
      ReportColumn('1–30 days', numeric: true),
      ReportColumn('31–60 days', numeric: true),
      ReportColumn('61–90 days', numeric: true),
      ReportColumn('Over 90', numeric: true),
      ReportColumn('Total', numeric: true),
    ],
    rows: rows,
    highlights: [
      ReportHighlight('Total receivable', formatMoney(grand)),
      ReportHighlight(
        'Current',
        formatMoney(totals[0]),
        tone: HighlightTone.positive,
      ),
      ReportHighlight(
        'Overdue',
        formatMoney(overdue),
        tone: overdue > 0 ? HighlightTone.warning : HighlightTone.neutral,
      ),
      ReportHighlight(
        'Over 90 days',
        formatMoney(totals[4]),
        tone: totals[4] > 0 ? HighlightTone.negative : HighlightTone.neutral,
      ),
    ],
    notes: const [
      'Aging is measured from each invoice\'s due date. Drafts and void invoices are excluded.',
    ],
    emptyMessage: 'No open invoices. Every issued invoice is paid.',
  );
}

// ---------------------------------------------------------------------------
// Sales tax liability
// ---------------------------------------------------------------------------

class _TaxBucket {
  _TaxBucket(this.name, this.percent, this.rate);

  final String name;
  final double percent;
  final CompanyTaxRate? rate;
  double gross = 0;
  double exempt = 0;
  double nonTaxable = 0;
  double taxable = 0;
  double tax = 0;
}

ReportData buildSalesTaxLiability(
  ReportInputs inputs,
  ReportPeriod period,
  AccountingBasis basis,
) {
  final ratesById = {for (final r in inputs.company.taxes.rates) r.id: r};
  final buckets = <String, _TaxBucket>{};

  void add(SalesDocument doc, double factor) {
    final rate = ratesById[doc.taxRateId];
    final name = doc.taxExempt
        ? 'Exempt sales'
        : doc.taxRateName.trim().isNotEmpty
        ? doc.taxRateName.trim()
        : (rate?.name ?? 'No tax rate applied');
    final key = doc.taxExempt ? 'exempt' : '$name|${doc.taxPercent}';
    final b = buckets.putIfAbsent(
      key,
      () => _TaxBucket(name, doc.taxExempt ? 0 : doc.taxPercent, rate),
    );
    final gross = (doc.total - doc.taxTotal) * factor;
    final taxable = doc.taxExempt ? 0.0 : doc.taxableSubtotal * factor;
    b.gross += gross;
    if (doc.taxExempt) {
      b.exempt += gross;
    } else {
      b.taxable += taxable;
      b.nonTaxable += gross - taxable;
    }
    b.tax += doc.taxTotal * factor;
  }

  if (basis == AccountingBasis.accrual) {
    for (final doc in inputs.invoices) {
      if (ReportInputs.isPosted(doc) && period.contains(doc.issueDate)) {
        add(doc, 1);
      }
    }
  } else {
    for (final p in inputs.invoicePayments) {
      if (!period.contains(p.payment.date) || p.invoice.total <= 0) continue;
      add(p.invoice, p.payment.amount / p.invoice.total);
    }
  }

  final ordered = buckets.values.toList()
    ..sort((a, b) {
      if (a.name == 'Exempt sales') return 1;
      if (b.name == 'Exempt sales') return -1;
      return b.tax.compareTo(a.tax);
    });

  final rows = <ReportRow>[];
  double gross = 0, exempt = 0, nonTaxable = 0, taxable = 0, tax = 0;
  final nexus = inputs.company.taxes.nexusStates.map((s) => s.toUpperCase());
  final outsideNexus = <String>{};
  for (final b in ordered) {
    gross += b.gross;
    exempt += b.exempt;
    nonTaxable += b.nonTaxable;
    taxable += b.taxable;
    tax += b.tax;
    rows.add(
      ReportRow([
        b.name,
        b.name == 'Exempt sales' ? '—' : _percent(b.percent),
        _round(b.gross),
        _round(b.exempt),
        _round(b.nonTaxable),
        _round(b.taxable),
        _round(b.tax),
      ]),
    );
    final rate = b.rate;
    if (rate != null && rate.components.length > 1 && b.tax > 0) {
      final eff = rate.effectivePercent;
      for (final c in rate.components) {
        rows.add(
          ReportRow([
            c.name,
            _percent(c.percent),
            null,
            null,
            null,
            null,
            eff > 0 ? _round(b.tax * c.percent / eff) : 0.0,
          ], indent: 1),
        );
      }
    }
    final state = rate?.state.toUpperCase() ?? '';
    if (state.isNotEmpty && b.tax > 0 && !nexus.contains(state)) {
      outsideNexus.add(state);
    }
  }
  if (rows.isNotEmpty) {
    rows.add(
      ReportRow([
        'Total',
        null,
        _round(gross),
        _round(exempt),
        _round(nonTaxable),
        _round(taxable),
        _round(tax),
      ], kind: ReportRowKind.total),
    );
  }

  return ReportData(
    title: 'Sales Tax Liability',
    subtitle:
        '${period.label} · ${period.rangeLabel} · ${basis == AccountingBasis.cash ? 'Cash' : 'Accrual'} basis',
    columns: const [
      ReportColumn('Jurisdiction', flex: 4),
      ReportColumn('Rate', numeric: true),
      ReportColumn('Gross sales', numeric: true),
      ReportColumn('Exempt', numeric: true),
      ReportColumn('Non-taxable', numeric: true),
      ReportColumn('Taxable', numeric: true),
      ReportColumn('Tax due', numeric: true),
    ],
    rows: rows,
    highlights: [
      ReportHighlight('Gross sales', formatMoney(_round(gross))),
      ReportHighlight('Taxable sales', formatMoney(_round(taxable))),
      ReportHighlight('Exempt sales', formatMoney(_round(exempt))),
      ReportHighlight(
        'Sales tax due',
        formatMoney(_round(tax)),
        tone: tax > 0 ? HighlightTone.warning : HighlightTone.neutral,
      ),
    ],
    notes: [
      basis == AccountingBasis.cash
          ? 'Cash basis: tax is reported when the customer pays, in proportion to each payment.'
          : 'Accrual basis: tax is reported in the period the invoice is issued, whether or not it has been paid.',
      'Gross sales exclude the tax itself. Non-taxable covers non-taxable lines and untaxed shipping; exempt covers customers with a valid exemption certificate.',
      if (outsideNexus.isNotEmpty)
        'You charged tax for ${outsideNexus.join(', ')}, which is not in your nexus states. Check your registration in Settings → Taxes.',
      'Confirm rates, filing frequency and due dates with each state\'s department of revenue. This report is not tax advice.',
    ],
    emptyMessage: 'No taxable activity in this period.',
  );
}

// ---------------------------------------------------------------------------
// Profit & loss (Schedule C view)
// ---------------------------------------------------------------------------

int _compareScheduleLines(String a, String b) {
  int num(String v) => int.tryParse(RegExp(r'\d+').stringMatch(v) ?? '') ?? 999;
  final n = num(a).compareTo(num(b));
  return n != 0 ? n : a.compareTo(b);
}

ReportData buildProfitAndLoss(
  ReportInputs inputs,
  ReportPeriod period,
  AccountingBasis basis,
) {
  final incomeCategoryNames = {
    for (final c in inputs.incomeCategories) c.id: c.name,
  };
  final income = <String, double>{};
  final incomeLine = <String, String>{};
  var taxCollected = 0.0;

  void addIncome(String name, double amount, String line) {
    income[name] = (income[name] ?? 0) + amount;
    incomeLine[name] = line;
  }

  String lineForCategory(String name) =>
      name.toLowerCase().contains('other') ? '6' : '1';

  for (final i in inputs.incomes) {
    if (!period.contains(i.date)) continue;
    final doc = i.documentId.isEmpty ? null : inputs.invoicesById[i.documentId];
    if (doc != null) {
      if (basis == AccountingBasis.accrual) continue; // counted on the invoice
      final taxShare = doc.total > 0 ? i.amount * doc.taxTotal / doc.total : 0;
      taxCollected += taxShare;
      final name =
          incomeCategoryNames[i.incomeCategoryId] ?? 'Invoice payments';
      addIncome(name, i.amount - taxShare, '1');
    } else {
      final name =
          incomeCategoryNames[i.incomeCategoryId] ?? 'Uncategorized income';
      addIncome(name, i.amount, lineForCategory(name));
    }
  }
  if (basis == AccountingBasis.accrual) {
    for (final doc in inputs.invoices) {
      if (!ReportInputs.isPosted(doc) || !period.contains(doc.issueDate)) {
        continue;
      }
      taxCollected += doc.taxTotal;
      addIncome('Invoiced sales', doc.total - doc.taxTotal, '1');
    }
  }

  final categories = {for (final c in inputs.expenseCategories) c.id: c};
  final expenses = <String, ({String line, double amount})>{};
  var meals = 0.0;
  for (final e in inputs.expenses) {
    if (!period.contains(e.date)) continue;
    final cat = categories[e.expenseCategoryId];
    final name = cat?.name ?? 'Uncategorized';
    final line = cat?.scheduleCLine ?? '';
    final prev = expenses[name];
    expenses[name] = (line: line, amount: (prev?.amount ?? 0) + e.amount);
    if (line == '24b') meals += e.amount;
  }

  final rows = <ReportRow>[
    const ReportRow(['Income', null, null], kind: ReportRowKind.section),
  ];
  final incomeNames = income.keys.toList()
    ..sort((a, b) => income[b]!.compareTo(income[a]!));
  final totalIncome = income.values.fold<double>(0, (s, v) => s + v);
  for (final name in incomeNames) {
    rows.add(
      ReportRow([name, incomeLine[name], _round(income[name]!)], indent: 1),
    );
  }
  rows.add(
    ReportRow([
      'Total income',
      null,
      _round(totalIncome),
    ], kind: ReportRowKind.subtotal),
  );
  rows.add(
    const ReportRow(['Expenses', null, null], kind: ReportRowKind.section),
  );
  final expenseNames = expenses.keys.toList()
    ..sort(
      (a, b) => _compareScheduleLines(expenses[a]!.line, expenses[b]!.line),
    );
  final totalExpenses = expenses.values.fold<double>(0, (s, v) => s + v.amount);
  for (final name in expenseNames) {
    final e = expenses[name]!;
    rows.add(
      ReportRow([
        name,
        e.line.isEmpty ? '—' : e.line,
        _round(e.amount),
      ], indent: 1),
    );
  }
  rows.add(
    ReportRow([
      'Total expenses',
      null,
      _round(totalExpenses),
    ], kind: ReportRowKind.subtotal),
  );
  final net = _round(totalIncome - totalExpenses);
  rows.add(
    ReportRow([
      net >= 0 ? 'Net profit' : 'Net loss',
      '31',
      net,
    ], kind: ReportRowKind.total),
  );

  final hasActivity = income.isNotEmpty || expenses.isNotEmpty;
  final margin = totalIncome > 0 ? net / totalIncome * 100 : 0.0;
  return ReportData(
    title: 'Profit & Loss',
    subtitle:
        '${period.label} · ${period.rangeLabel} · ${basis == AccountingBasis.cash ? 'Cash' : 'Accrual'} basis',
    columns: const [
      ReportColumn('Account', flex: 5),
      ReportColumn('Schedule C line', flex: 2),
      ReportColumn('Amount', numeric: true, flex: 2),
    ],
    rows: hasActivity ? rows : const [],
    highlights: [
      ReportHighlight('Income', formatMoney(_round(totalIncome))),
      ReportHighlight('Expenses', formatMoney(_round(totalExpenses))),
      ReportHighlight(
        net >= 0 ? 'Net profit' : 'Net loss',
        formatMoney(net),
        tone: net >= 0 ? HighlightTone.positive : HighlightTone.negative,
      ),
      ReportHighlight('Margin', '${margin.toStringAsFixed(1)}%'),
    ],
    notes: [
      'Sales tax (${formatMoney(_round(taxCollected))} in this period) is a liability owed to the state, so it is excluded from income.',
      if (basis == AccountingBasis.accrual)
        'Accrual basis: income is recognized when invoices are issued. Expenses are recorded on the date entered.',
      if (meals > 0)
        'Business meals (line 24b) are generally only 50% deductible: ${formatMoney(_round(meals / 2))} of ${formatMoney(_round(meals))}.',
      'Schedule C line numbers follow the IRS form for sole proprietors and single-member LLCs. Review with your CPA before filing.',
    ],
    emptyMessage: 'No income or expenses recorded in this period.',
  );
}

// ---------------------------------------------------------------------------
// 1099-NEC vendor report
// ---------------------------------------------------------------------------

/// $600 through tax year 2025; $2,000 for payments made from 2026 on.
double form1099ThresholdFor(int year) => year >= 2026 ? 2000 : 600;

ReportData buildForm1099Report(ReportInputs inputs, int year) {
  final threshold = form1099ThresholdFor(year);
  final reportable = <String, double>{};
  final excluded = <String, double>{};
  for (final e in inputs.expenses) {
    if (e.vendorId.isEmpty || e.date.year != year) continue;
    final target =
        e.paymentMethod == PaymentMethod.card ||
            e.paymentMethod == PaymentMethod.paypal
        ? excluded
        : reportable;
    target[e.vendorId] = (target[e.vendorId] ?? 0) + e.amount;
  }

  final entries =
      <({Vendor vendor, double paid, double other, int rank, String status})>[];
  for (final v in inputs.vendors) {
    final paid = _round(reportable[v.id] ?? 0);
    final other = _round(excluded[v.id] ?? 0);
    if (paid <= 0 && other <= 0) continue;
    String status;
    int rank;
    if (!v.is1099Eligible || !v.entityType.usually1099) {
      status = 'Not required (${v.entityType.label})';
      rank = 3;
    } else if (paid >= threshold) {
      status = v.w9OnFile ? 'File 1099-NEC' : 'File 1099-NEC · request W-9';
      rank = v.w9OnFile ? 1 : 0;
    } else {
      status = 'Below threshold';
      rank = 2;
    }
    entries.add((
      vendor: v,
      paid: paid,
      other: other,
      rank: rank,
      status: status,
    ));
  }
  entries.sort((a, b) {
    final r = a.rank.compareTo(b.rank);
    return r != 0 ? r : b.paid.compareTo(a.paid);
  });

  final required = entries.where((e) => e.rank <= 1).toList();
  final missingW9 = entries.where((e) => e.rank == 0).length;
  final totalReportable = required.fold<double>(0, (s, e) => s + e.paid);

  final rows = [
    for (final e in entries)
      ReportRow([
        e.vendor.displayName,
        e.vendor.entityType.label,
        e.vendor.taxId.trim().isEmpty ? 'Missing' : e.vendor.taxId,
        e.vendor.w9OnFile ? 'On file' : 'Missing',
        e.paid,
        e.other,
        e.status,
      ]),
  ];

  return ReportData(
    title: '1099-NEC Vendors',
    subtitle: 'Tax year $year · reporting threshold ${formatMoney(threshold)}',
    columns: const [
      ReportColumn('Vendor', flex: 4),
      ReportColumn('Tax classification', flex: 3),
      ReportColumn('TIN', flex: 2),
      ReportColumn('W-9', flex: 2),
      ReportColumn('Reportable', numeric: true),
      ReportColumn('Card / PayPal', numeric: true),
      ReportColumn('Status', flex: 3),
    ],
    rows: rows,
    highlights: [
      ReportHighlight(
        '1099-NEC forms to file',
        '${required.length}',
        tone: required.isEmpty ? HighlightTone.neutral : HighlightTone.warning,
      ),
      ReportHighlight(
        'Missing W-9',
        '$missingW9',
        tone: missingW9 > 0 ? HighlightTone.negative : HighlightTone.positive,
      ),
      ReportHighlight('Total reportable', formatMoney(_round(totalReportable))),
      ReportHighlight('Filing deadline', '01/31/${year + 1}'),
    ],
    notes: [
      'File Form 1099-NEC with the IRS and send a copy to each vendor by January 31, ${year + 1}.',
      'Payments by credit/debit card or PayPal are reported by the processor on Form 1099-K, so they are not included in the reportable total.',
      'Corporations are generally exempt, except attorneys and medical or health care providers.',
      'Without a valid TIN you may be required to apply 24% backup withholding. Request a W-9 before paying a new vendor.',
      'Thresholds: \$600 through tax year 2025; \$2,000 for payments made from 2026 on. Confirm with a CPA.',
    ],
    emptyMessage: 'No vendor payments recorded in $year.',
  );
}

// ---------------------------------------------------------------------------
// Customer statement
// ---------------------------------------------------------------------------

ReportData buildCustomerStatement(
  ReportInputs inputs,
  String customerId,
  ReportPeriod period,
) {
  final customer = inputs.customersById[customerId];
  final invoices = inputs.invoices
      .where((d) => ReportInputs.isPosted(d) && d.customerId == customerId)
      .toList();
  final payments = inputs.invoicePayments
      .where((p) => p.invoice.customerId == customerId)
      .toList();

  var opening = 0.0;
  for (final d in invoices) {
    if (period.isBeforeStart(d.issueDate)) opening += d.total;
  }
  for (final p in payments) {
    if (period.isBeforeStart(p.payment.date)) opening -= p.payment.amount;
  }
  opening = _round(opening);

  final events =
      <
        ({
          DateTime date,
          int order,
          String text,
          String due,
          double charge,
          double credit,
        })
      >[];
  for (final d in invoices) {
    if (!period.contains(d.issueDate)) continue;
    events.add((
      date: _day(d.issueDate),
      order: 0,
      text:
          'Invoice ${d.number}${d.poNumber.trim().isEmpty ? '' : ' · PO ${d.poNumber.trim()}'}',
      due: formatAppDate(d.dueDate),
      charge: d.total,
      credit: 0,
    ));
  }
  for (final p in payments) {
    if (!period.contains(p.payment.date)) continue;
    final ref = p.payment.reference.trim();
    events.add((
      date: _day(p.payment.date),
      order: 1,
      text:
          'Payment · ${p.payment.paymentMethod.label}${ref.isEmpty ? '' : ' $ref'} · ${p.invoice.number}',
      due: '',
      charge: 0,
      credit: p.payment.amount,
    ));
  }
  events.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.order.compareTo(b.order);
  });

  var balance = opening;
  var charges = 0.0;
  var credits = 0.0;
  final rows = <ReportRow>[
    ReportRow([
      formatAppDate(period.start),
      'Opening balance',
      null,
      null,
      null,
      opening,
    ], kind: ReportRowKind.subtotal),
  ];
  for (final e in events) {
    balance = _round(balance + e.charge - e.credit);
    charges += e.charge;
    credits += e.credit;
    rows.add(
      ReportRow([
        formatAppDate(e.date),
        e.text,
        e.due,
        e.charge > 0 ? _round(e.charge) : null,
        e.credit > 0 ? _round(e.credit) : null,
        balance,
      ]),
    );
  }
  rows.add(
    ReportRow([
      formatAppDate(period.end),
      'Amount due',
      null,
      _round(charges),
      _round(credits),
      balance,
    ], kind: ReportRowKind.total),
  );

  final open = openInvoicesAsOf(inputs, period.end, customerId: customerId);
  final overdue = open
      .where((o) => o.daysPastDue > 0)
      .fold<double>(0, (s, o) => s + o.balance);

  final instructions = inputs.company.paymentInstructions.trim();
  return ReportData(
    title: 'Statement · ${customer?.displayName ?? 'Customer'}',
    subtitle: '${period.label} · ${period.rangeLabel}',
    columns: const [
      ReportColumn('Date', flex: 2),
      ReportColumn('Transaction', flex: 5),
      ReportColumn('Due', flex: 2),
      ReportColumn('Charges', numeric: true),
      ReportColumn('Payments', numeric: true),
      ReportColumn('Balance', numeric: true),
    ],
    rows: (events.isEmpty && opening.abs() < 0.005) ? const [] : rows,
    highlights: [
      ReportHighlight('Opening balance', formatMoney(opening)),
      ReportHighlight('Invoiced', formatMoney(_round(charges))),
      ReportHighlight(
        'Payments received',
        formatMoney(_round(credits)),
        tone: HighlightTone.positive,
      ),
      ReportHighlight(
        'Amount due',
        formatMoney(balance),
        tone: overdue > 0.005 ? HighlightTone.negative : HighlightTone.neutral,
      ),
    ],
    notes: [
      if (overdue > 0.005)
        '${formatMoney(_round(overdue))} of the amount due is past due.',
      if (instructions.isNotEmpty) 'How to pay: $instructions',
    ],
    emptyMessage: 'No invoices or payments for this customer in this period.',
  );
}
