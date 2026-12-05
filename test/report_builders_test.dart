import 'package:flutter_test/flutter_test.dart';
import 'package:invoicevelo/features/reports/application/report_builders.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';

SalesDocument invoice(
  String id, {
  required String customer,
  required DateTime issued,
  required DateTime due,
  required double subtotal,
  double taxable = -1,
  double taxPercent = 8.25,
  bool exempt = false,
  String status = 'sent',
  String rateId = 'austin',
}) {
  final taxableBase = exempt ? 0.0 : (taxable < 0 ? subtotal : taxable);
  final tax = (taxableBase * taxPercent / 100 * 100).roundToDouble() / 100;
  return SalesDocument.fromJson({
    'id': id,
    'kind': 'invoice',
    'number': 'INV-$id',
    'customer_id': customer,
    'issue_date': issued.toIso8601String(),
    'due_date': due.toIso8601String(),
    'tax_rate_id': exempt ? '' : rateId,
    'tax_rate_name': exempt ? '' : 'Austin, TX',
    'tax_percent': exempt ? 0 : taxPercent,
    'tax_exempt': exempt,
    'subtotal': subtotal,
    'discount_total': 0,
    'taxable_subtotal': taxableBase,
    'tax_total': tax,
    'total': subtotal + tax,
    'status': status,
  });
}

Income payment(String invoiceId, double amount, DateTime date) =>
    Income.fromJson({
      'id': 'pay-$invoiceId-${date.millisecondsSinceEpoch}',
      'document_id': invoiceId,
      'customer_id': 'c1',
      'amount': amount,
      'payment_method': 'check',
      'date': date.toIso8601String(),
    });

Expense expense(
  String vendorId,
  double amount,
  DateTime date, {
  String method = 'ach',
  String category = 'cat-office',
}) => Expense.fromJson({
  'id': 'e-$vendorId-$amount-${date.millisecondsSinceEpoch}',
  'vendor_id': vendorId,
  'amount': amount,
  'date': date.toIso8601String(),
  'payment_method': method,
  'expense_category_id': category,
});

ReportInputs inputs({
  List<SalesDocument> documents = const [],
  List<Income> incomes = const [],
  List<Expense> expenses = const [],
  List<Vendor> vendors = const [],
}) {
  return ReportInputs(
    company: CompanyProfile.fromJson({
      'trade_name': 'Acme Plumbing',
      'fiscal_year_start_month': 1,
      'taxes': {
        'rates': [
          {
            'id': 'austin',
            'name': 'Austin, TX',
            'state': 'TX',
            'components': [
              {'name': 'Texas', 'percent': 6.25},
              {'name': 'City of Austin', 'percent': 1},
              {'name': 'Capital Metro', 'percent': 1},
            ],
          },
        ],
        'nexus_states': ['TX'],
      },
    }),
    documents: documents,
    incomes: incomes,
    incomeCategories: const [],
    expenses: expenses,
    expenseCategories: [
      ExpenseCategory.fromJson({
        'id': 'cat-office',
        'name': 'Office expense',
        'schedule_c_line': '18',
      }),
      ExpenseCategory.fromJson({
        'id': 'cat-meals',
        'name': 'Meals',
        'schedule_c_line': '24b',
      }),
    ],
    vendors: vendors,
    customers: [
      Customer.fromJson({'id': 'c1', 'name': 'Lone Star Property'}),
      Customer.fromJson({'id': 'c2', 'name': 'Hill Country Dental'}),
    ],
  );
}

void main() {
  group('A/R aging', () {
    test('buckets open balances by days past due', () {
      final asOf = DateTime(2026, 6, 30);
      final data = inputs(
        documents: [
          invoice(
            '1',
            customer: 'c1',
            issued: DateTime(2026, 6, 1),
            due: DateTime(2026, 7, 1),
            subtotal: 100,
          ),
          invoice(
            '2',
            customer: 'c1',
            issued: DateTime(2026, 4, 1),
            due: DateTime(2026, 5, 15),
            subtotal: 200,
          ),
          invoice(
            '3',
            customer: 'c2',
            issued: DateTime(2026, 1, 1),
            due: DateTime(2026, 2, 1),
            subtotal: 50,
            exempt: true,
          ),
          invoice(
            '4',
            customer: 'c2',
            issued: DateTime(2026, 1, 1),
            due: DateTime(2026, 2, 1),
            subtotal: 999,
            status: 'draft',
          ),
        ],
        incomes: [payment('2', 100, DateTime(2026, 6, 10))],
      );

      final open = openInvoicesAsOf(data, asOf);
      expect(open.map((o) => o.invoice.id), unorderedEquals(['1', '2', '3']));
      final byId = {for (final o in open) o.invoice.id: o};
      expect(byId['1']!.bucket, 0);
      expect(byId['2']!.bucket, 2); // 46 days late
      expect(byId['2']!.balance, closeTo(116.5, 0.001)); // 216.50 - 100
      expect(byId['3']!.bucket, 4); // 149 days late

      final report = buildArAging(data, asOf);
      final total = report.rows.last;
      expect(total.kind, ReportRowKind.total);
      expect(total.cells.last as double, closeTo(108.25 + 116.5 + 50, 0.001));
    });

    test('payments after the as-of date are ignored', () {
      final data = inputs(
        documents: [
          invoice(
            '1',
            customer: 'c1',
            issued: DateTime(2026, 1, 1),
            due: DateTime(2026, 1, 31),
            subtotal: 100,
          ),
        ],
        incomes: [payment('1', 108.25, DateTime(2026, 3, 1))],
      );
      expect(openInvoicesAsOf(data, DateTime(2026, 2, 15)), hasLength(1));
      expect(openInvoicesAsOf(data, DateTime(2026, 3, 1)), isEmpty);
    });
  });

  group('Sales tax liability', () {
    final docs = [
      invoice(
        '1',
        customer: 'c1',
        issued: DateTime(2026, 5, 3),
        due: DateTime(2026, 6, 3),
        subtotal: 1000,
        taxable: 800,
      ),
      invoice(
        '2',
        customer: 'c2',
        issued: DateTime(2026, 5, 10),
        due: DateTime(2026, 6, 10),
        subtotal: 500,
        exempt: true,
      ),
      invoice(
        '3',
        customer: 'c1',
        issued: DateTime(2026, 5, 20),
        due: DateTime(2026, 6, 20),
        subtotal: 300,
        status: 'voided',
      ),
    ];
    final period = ReportPeriod(
      DateTime(2026, 5, 1),
      DateTime(2026, 5, 31),
      label: 'May',
    );

    test('accrual reports tax on issued invoices', () {
      final report = buildSalesTaxLiability(
        inputs(documents: docs),
        period,
        AccountingBasis.accrual,
      );
      final total = report.rows.last.cells;
      expect(total[2], closeTo(1500, 0.001)); // gross
      expect(total[3], closeTo(500, 0.001)); // exempt
      expect(total[4], closeTo(200, 0.001)); // non-taxable
      expect(total[5], closeTo(800, 0.001)); // taxable
      expect(total[6], closeTo(66, 0.001)); // 800 * 8.25%
      // Component split under the Austin row.
      final components = report.rows.where((r) => r.indent == 1).toList();
      expect(components, hasLength(3));
      expect(components.first.cells.last, closeTo(50, 0.001)); // 6.25 / 8.25
    });

    test('cash reports tax in proportion to payments', () {
      final report = buildSalesTaxLiability(
        inputs(
          documents: docs,
          incomes: [payment('1', 533, DateTime(2026, 5, 25))], // half of 1066
        ),
        period,
        AccountingBasis.cash,
      );
      expect(report.rows.last.cells[6], closeTo(33, 0.001));
    });
  });

  group('Profit & loss', () {
    test('excludes sales tax from income and orders Schedule C lines', () {
      final period = ReportPeriod(
        DateTime(2026, 1, 1),
        DateTime(2026, 12, 31),
        label: '2026',
      );
      final data = inputs(
        documents: [
          invoice(
            '1',
            customer: 'c1',
            issued: DateTime(2026, 3, 1),
            due: DateTime(2026, 3, 31),
            subtotal: 1000,
          ),
        ],
        incomes: [payment('1', 1082.5, DateTime(2026, 3, 15))],
        expenses: [
          expense('v1', 100, DateTime(2026, 4, 1), category: 'cat-meals'),
          expense('v1', 250, DateTime(2026, 4, 2)),
        ],
      );
      for (final basis in AccountingBasis.values) {
        final report = buildProfitAndLoss(data, period, basis);
        final net = report.rows.last;
        expect(net.cells.last, closeTo(1000 - 350, 0.001), reason: '$basis');
      }
      final cash = buildProfitAndLoss(data, period, AccountingBasis.cash);
      final lines = cash.rows
          .where((r) => r.indent == 1 && r.cells[1] != '1')
          .map((r) => r.cells[1])
          .toList();
      expect(lines, ['18', '24b']);
    });
  });

  group('1099-NEC', () {
    Vendor vendor(String id, {String type = 'soleProprietor', bool w9 = true}) =>
        Vendor.fromJson({
          'id': id,
          'name': 'Vendor $id',
          'entity_type': type,
          'is_1099_eligible': true,
          'w9_on_file': w9,
        });

    test('applies the threshold for the tax year and skips card payments', () {
      final data = inputs(
        vendors: [
          vendor('a', w9: false),
          vendor('b'),
          vendor('c', type: 'sCorporation'),
        ],
        expenses: [
          expense('a', 2500, DateTime(2026, 2, 1)),
          expense('b', 1500, DateTime(2026, 2, 1)),
          expense('b', 5000, DateTime(2026, 2, 2), method: 'card'),
          expense('c', 9000, DateTime(2026, 2, 1)),
          expense('b', 700, DateTime(2025, 6, 1)),
        ],
      );
      final report = buildForm1099Report(data, 2026);
      final status = {
        for (final r in report.rows) r.cells.first as String: r.cells.last,
      };
      expect(status['Vendor a'], 'File 1099-NEC · request W-9');
      expect(status['Vendor b'], 'Below threshold');
      expect(status['Vendor c'], startsWith('Not required'));

      final prior = buildForm1099Report(data, 2025);
      expect(prior.rows.single.cells.last, 'File 1099-NEC'); // $700 >= $600
    });
  });

  group('Customer statement', () {
    test('carries an opening balance and a running balance', () {
      final data = inputs(
        documents: [
          invoice(
            '1',
            customer: 'c1',
            issued: DateTime(2026, 1, 10),
            due: DateTime(2026, 2, 9),
            subtotal: 100,
            exempt: true,
          ),
          invoice(
            '2',
            customer: 'c1',
            issued: DateTime(2026, 2, 5),
            due: DateTime(2026, 3, 7),
            subtotal: 300,
            exempt: true,
          ),
        ],
        incomes: [
          payment('1', 40, DateTime(2026, 1, 20)),
          payment('1', 60, DateTime(2026, 2, 10)),
        ],
      );
      final report = buildCustomerStatement(
        data,
        'c1',
        ReportPeriod(DateTime(2026, 2, 1), DateTime(2026, 2, 28), label: 'Feb'),
      );
      expect(report.rows.first.cells.last, closeTo(60, 0.001)); // opening
      expect(report.rows.last.cells.last, closeTo(300, 0.001)); // closing
      expect(report.rows, hasLength(4));
    });
  });

  test('fiscal periods follow the fiscal year start month', () {
    final today = DateTime(2026, 8, 15);
    final ytd = resolvePeriod(
      PeriodPreset.fiscalYtd,
      today: today,
      fiscalStartMonth: 7,
    );
    expect(ytd.start, DateTime(2026, 7, 1));
    expect(ytd.label, 'FY2027 to date');
    final lastQ = resolvePeriod(
      PeriodPreset.lastQuarter,
      today: today,
      fiscalStartMonth: 7,
    );
    expect(lastQ.start, DateTime(2026, 4, 1));
    expect(lastQ.end, DateTime(2026, 6, 30));
    expect(lastQ.label, 'Q4 FY2026');
  });

  test('CSV escapes commas and quotes', () {
    const data = ReportData(
      title: 'T',
      subtitle: 'S',
      columns: [ReportColumn('Name'), ReportColumn('Amount', numeric: true)],
      rows: [
        ReportRow(['Smith, "Bob"', 12.5]),
      ],
    );
    expect(data.toCsv(), contains('"Smith, ""Bob""",12.50'));
  });
}
