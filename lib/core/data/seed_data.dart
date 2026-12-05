import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/utils/uuid.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/utils/document_totals.dart';

/// Email that logs into a fully populated demo company.
const demoAccountEmail = 'demo@invoicevelo.com';

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

/// Default records every new company starts with.
void seedCompanyDefaults(LocalDatabase db) {
  final now = DateTime.now();
  if (db.rows('expense_categories').isEmpty) {
    for (final c in scheduleCExpenseCategories) {
      db.upsert(
        'expense_categories',
        ExpenseCategory(
          id: generateUuidV4(),
          name: c.name,
          description: 'Schedule C, line ${c.line}',
          scheduleCLine: c.line,
          active: true,
          createdAt: now,
          updatedAt: now,
        ).toJson(),
      );
    }
  }
  if (db.rows('income_categories').isEmpty) {
    for (final name in const [
      'Invoice payments',
      'Product sales',
      'Service revenue',
      'Other income',
    ]) {
      db.upsert(
        'income_categories',
        IncomeCategory(
          id: generateUuidV4(),
          name: name,
          description: '',
          active: true,
          createdAt: now,
          updatedAt: now,
        ).toJson(),
      );
    }
  }
}

Map<String, dynamic> buildCompanyJson({
  required String tradeName,
  String logoUrl = '',
  String state = '',
  String email = '',
}) {
  final now = DateTime.now();
  return CompanyProfile(
    id: generateUuidV4(),
    logoUrl: logoUrl,
    legalName: tradeName,
    tradeName: tradeName,
    taxId: '',
    address: '',
    stateProvince: state,
    phone: '',
    email: email,
    website: '',
    primaryColor: '#3370FF',
    secondaryColor: '#111832',
    backgroundColor: '#F7F9FC',
    neutralColor: '#1F2937',
    selectedTheme: 'corporate',
    notesDefault: 'Thank you for your business!',
    privateNotesDefault: '',
    termsDefault:
        'Payment is due by the due date shown above. Please include the '
        'invoice number with your payment.',
    footerDefault: '',
    paymentInstructions: '',
    localization: LocalizationSettings.us,
    taxes: TaxSettings(
      rates: const [],
      defaultRate: '',
      nexusStates: state.isEmpty ? const [] : [state],
    ),
    createdAt: now,
    updatedAt: now,
  ).toJson();
}

/// Populates a realistic US small business so every screen has data.
void seedDemoCompany(LocalDatabase db, {required String userEmail}) {
  final now = DateTime.now();
  final austin = CompanyTaxRate(
    id: generateUuidV4(),
    name: 'Austin, TX',
    percent: 8.25,
    state: 'TX',
    components: [
      TaxComponent(name: 'Texas state', percent: 6.25),
      TaxComponent(name: 'City of Austin', percent: 1),
      TaxComponent(name: 'Capital Metro transit', percent: 1),
    ],
  );
  final roundRock = CompanyTaxRate(
    id: generateUuidV4(),
    name: 'Round Rock, TX',
    percent: 8.25,
    state: 'TX',
    components: [
      TaxComponent(name: 'Texas state', percent: 6.25),
      TaxComponent(name: 'City of Round Rock', percent: 1.5),
      TaxComponent(name: 'Williamson County special', percent: 0.5),
    ],
  );
  final company =
      CompanyProfile.fromJson(
        buildCompanyJson(tradeName: 'Velo Home Services', email: userEmail),
      ).copyWith(
        legalName: 'Velo Home Services LLC',
        taxId: '12-3456789',
        street: '500 Congress Ave',
        apartmentSuite: 'Suite 210',
        city: 'Austin',
        stateProvince: 'TX',
        postalCode: '78701',
        country: 'United States',
        phone: '(512) 555-0142',
        website: 'www.velohomeservices.com',
        salesTaxPermit: '3-12345-6789-0',
        paymentInstructions:
            'ACH: First Example Bank · Routing 000000000 · Account ****4821\n'
            'Checks payable to Velo Home Services LLC\n'
            'Zelle: billing@velohomeservices.com',
        taxes: TaxSettings(
          rates: [austin, roundRock],
          defaultRate: austin.id,
          shippingTaxable: true,
          nexusStates: const ['TX'],
        ),
      );
  db.company = company.toJson();
  seedCompanyDefaults(db);

  // Customers --------------------------------------------------------------
  Customer customer(
    String name,
    String company,
    String email,
    String phone,
    String street,
    String city,
    String zip, {
    bool exempt = false,
    PaymentTerms terms = PaymentTerms.net30,
  }) {
    final n = db.nextSequence('customer');
    return Customer(
      id: generateUuidV4(),
      number: 'C-${n.toString().padLeft(4, '0')}',
      name: name,
      company: company,
      contact: name,
      phone: phone,
      email: email,
      street: street,
      city: city,
      stateProvince: 'TX',
      postalCode: zip,
      taxExempt: exempt,
      exemptionReason: exempt
          ? TaxExemptionReason.resale
          : TaxExemptionReason.none,
      exemptionCertificate: exempt ? 'TX-01-339-2024' : '',
      exemptionExpiresOn: exempt ? _day(365) : null,
      paymentTerms: terms,
      notes: '',
      active: true,
      createdAt: now,
      updatedAt: now,
    );
  }

  final customers = [
    customer(
      'Sarah Johnson',
      'Johnson Family',
      'sarah.johnson@example.com',
      '(512) 555-0110',
      '1204 Barton Springs Rd',
      'Austin',
      '78704',
      terms: PaymentTerms.dueOnReceipt,
    ),
    customer(
      'Michael Chen',
      'Lone Star Property Management',
      'ap@lonestarpm.example.com',
      '(512) 555-0188',
      '9800 N Lamar Blvd',
      'Austin',
      '78753',
    ),
    customer(
      'Emily Davis',
      'Davis Dental Group',
      'office@davisdental.example.com',
      '(512) 555-0134',
      '2200 S IH 35',
      'Round Rock',
      '78681',
      terms: PaymentTerms.net15,
    ),
    customer(
      'Robert Martinez',
      'Hill Country Supply Co.',
      'purchasing@hcsupply.example.com',
      '(512) 555-0199',
      '45 Commerce Dr',
      'Cedar Park',
      '78613',
      exempt: true,
    ),
    customer(
      'Jessica Brown',
      'Brown & Partners CPA',
      'jbrown@bpcpa.example.com',
      '(512) 555-0156',
      '301 W 6th St',
      'Austin',
      '78701',
      terms: PaymentTerms.net45,
    ),
  ];
  for (final c in customers) {
    db.upsert('customers', c.toJson());
  }

  // Vendors ------------------------------------------------------------------
  Vendor vendor(
    String name,
    String company,
    VendorEntityType type,
    bool is1099,
    String tin,
  ) {
    final n = db.nextSequence('vendor');
    return Vendor(
      id: generateUuidV4(),
      number: 'V-${n.toString().padLeft(4, '0')}',
      name: name,
      company: company,
      taxId: maskTin(tin),
      contact: name,
      phone: '(512) 555-01${(20 + n).toString()}',
      email: '${name.split(' ').first.toLowerCase()}@example.com',
      mailingAddress: const PostalAddress(
        street: '100 Example St',
        city: 'Austin',
        state: 'TX',
        postalCode: '78702',
      ),
      entityType: type,
      is1099Eligible: is1099,
      w9OnFile: is1099,
      notes: '',
      active: true,
      createdAt: now,
      updatedAt: now,
    );
  }

  final vendors = [
    vendor(
      'Carlos Ramirez',
      'Ramirez Electric',
      VendorEntityType.soleProprietor,
      true,
      '123-45-6789',
    ),
    vendor(
      'Dana Lee',
      'Lee Plumbing LLC',
      VendorEntityType.singleMemberLlc,
      true,
      '98-7654321',
    ),
    vendor(
      'Home Depot Pro',
      'The Home Depot',
      VendorEntityType.cCorporation,
      false,
      '95-3261426',
    ),
    vendor('Austin Energy', 'Austin Energy', VendorEntityType.other, false, ''),
  ];
  for (final v in vendors) {
    db.upsert('vendors', v.toJson());
  }

  // Products & services --------------------------------------------------------
  Product product(
    String name,
    String description,
    double price,
    double cost,
    String unit,
    ProductType type, {
    bool taxable = true,
    String sku = '',
  }) {
    return Product(
      id: generateUuidV4(),
      type: type,
      name: name,
      description: description,
      basePrice: price,
      cost: cost,
      categoryId: '',
      categoryName: type == ProductType.service ? 'Services' : 'Materials',
      unit: unit,
      sku: sku,
      imageUrl: '',
      taxable: taxable,
      active: true,
      createdAt: now,
      updatedAt: now,
    );
  }

  final products = [
    product(
      'Labor — General handyman',
      'Hourly labor, 1 hour minimum',
      85,
      40,
      'hr',
      ProductType.service,
      taxable: false,
    ),
    product(
      'Labor — Licensed electrician',
      'Hourly labor',
      125,
      70,
      'hr',
      ProductType.service,
      taxable: false,
    ),
    product(
      'Interior painting',
      'Walls, two coats, per square foot',
      2.75,
      1.1,
      'sq ft',
      ProductType.service,
      taxable: false,
    ),
    product(
      'LED recessed light 6"',
      'Dimmable, 3000K, IC rated',
      34.99,
      18.5,
      'ea',
      ProductType.product,
      sku: 'LED-6-3K',
    ),
    product(
      'GFCI outlet 20A',
      'Tamper resistant, white',
      24.5,
      12.25,
      'ea',
      ProductType.product,
      sku: 'GFCI-20W',
    ),
    product(
      'Interior paint — premium',
      'Eggshell finish',
      58,
      31,
      'gal',
      ProductType.product,
      sku: 'PNT-EGG-1G',
    ),
    product(
      'Drywall sheet 4x8',
      '1/2" standard',
      16.75,
      9.4,
      'ea',
      ProductType.product,
      sku: 'DW-48-12',
    ),
    product(
      'Trip / service call',
      'Flat fee within Austin city limits',
      65,
      0,
      'ea',
      ProductType.service,
      taxable: false,
    ),
  ];
  for (final p in products) {
    db.upsert('products', p.toJson());
  }

  // Documents ----------------------------------------------------------------
  final incomeCategoryId = db
      .rows('income_categories')
      .firstWhere((r) => r['name'] == 'Invoice payments')['id']
      .toString();

  SalesDocument document({
    required DocumentKind kind,
    required Customer customer,
    required int issueOffset,
    required List<(Product, double)> items,
    DocumentStatus status = DocumentStatus.sent,
    PaymentTerms terms = PaymentTerms.net30,
    String po = '',
    double shipping = 0,
  }) {
    final seq = db.nextSequence(kind.key);
    final prefix = kind == DocumentKind.estimate
        ? company.estimatePrefix
        : company.invoicePrefix;
    final id = generateUuidV4();
    final issue = _day(issueOffset);
    final due = kind == DocumentKind.estimate
        ? DateTime(issue.year, issue.month, issue.day + 30)
        : terms.dueDateFrom(issue);
    final lines = <DocumentLine>[];
    for (var i = 0; i < items.length; i++) {
      final (p, qty) = items[i];
      lines.add(
        DocumentLine(
          id: generateUuidV4(),
          documentId: id,
          productId: p.id,
          concept: p.name,
          description: p.description,
          unitPrice: p.basePrice,
          unit: p.unit,
          quantity: qty,
          taxable: p.taxable,
          amount: roundCents(p.basePrice * qty),
          order: i,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    final exempt = customer.isExemptOn(issue);
    final totals = DocumentTotals.compute(
      lines: lines
          .map(
            (l) => TotalsLine(
              quantity: l.quantity,
              unitPrice: l.unitPrice,
              taxable: l.taxable,
            ),
          )
          .toList(),
      taxPercent: austin.effectivePercent,
      shipping: shipping,
      shippingTaxable: true,
      taxExempt: exempt,
    );
    return SalesDocument(
      id: id,
      kind: kind,
      number: '$prefix${seq.toString().padLeft(4, '0')}',
      customerId: customer.id,
      issueDate: issue,
      dueDate: due,
      paymentTerms: terms,
      poNumber: po,
      taxRateId: austin.id,
      taxRateName: austin.name,
      taxPercent: austin.effectivePercent,
      shippingAmount: shipping,
      shippingTaxable: true,
      taxExempt: exempt,
      subtotal: totals.subtotal,
      discountTotal: totals.discount,
      taxableSubtotal: totals.taxableSubtotal,
      taxTotal: totals.tax,
      total: totals.total,
      notes: '',
      privateNotes: '',
      terms: '',
      footer: '',
      status: status,
      userId: '',
      companyId: company.id,
      sentAt: status == DocumentStatus.draft ? null : issue,
      lines: lines,
      createdAt: issue,
      updatedAt: issue,
    );
  }

  void pay(
    SalesDocument doc,
    double amount,
    int dayOffset,
    PaymentMethod method,
    String reference,
  ) {
    db.upsert(
      'incomes',
      Income(
        id: generateUuidV4(),
        title: 'Payment for ${doc.number}',
        incomeCategoryId: incomeCategoryId,
        customerId: doc.customerId,
        documentId: doc.id,
        amount: amount,
        paymentMethod: method,
        date: _day(dayOffset),
        reference: reference,
        notes: '',
        recurring: false,
        recurrence: RecurrenceFrequency.none,
        daysWeek: const [],
        recurrenceStartDate: null,
        iconKey: '',
        createdAt: now,
        updatedAt: now,
      ).toJson(),
    );
  }

  final p = products;
  final c = customers;

  final est1 = document(
    kind: DocumentKind.estimate,
    customer: c[1],
    issueOffset: -6,
    items: [(p[1], 6), (p[3], 12), (p[4], 4)],
  );
  final est2 = document(
    kind: DocumentKind.estimate,
    customer: c[0],
    issueOffset: -2,
    items: [(p[2], 850), (p[5], 6), (p[7], 1)],
    status: DocumentStatus.draft,
  );
  final est3 = document(
    kind: DocumentKind.estimate,
    customer: c[4],
    issueOffset: -20,
    items: [(p[0], 10), (p[6], 14)],
    status: DocumentStatus.accepted,
  );
  final est4 = document(
    kind: DocumentKind.estimate,
    customer: c[2],
    issueOffset: -40,
    items: [(p[1], 3)],
    status: DocumentStatus.declined,
  );

  final inv1 = document(
    kind: DocumentKind.invoice,
    customer: c[1],
    issueOffset: -75,
    items: [(p[1], 8), (p[3], 20)],
    po: 'PO-55821',
    status: DocumentStatus.paid,
  );
  final inv2 = document(
    kind: DocumentKind.invoice,
    customer: c[0],
    issueOffset: -48,
    items: [(p[2], 600), (p[5], 5)],
    terms: PaymentTerms.dueOnReceipt,
    status: DocumentStatus.sent,
  );
  final inv3 = document(
    kind: DocumentKind.invoice,
    customer: c[2],
    issueOffset: -25,
    items: [(p[0], 12), (p[4], 6), (p[7], 1)],
    terms: PaymentTerms.net15,
    status: DocumentStatus.partiallyPaid,
  );
  final inv4 = document(
    kind: DocumentKind.invoice,
    customer: c[3],
    issueOffset: -12,
    items: [(p[3], 48), (p[4], 30)],
    po: 'HC-2291',
    shipping: 45,
    status: DocumentStatus.sent,
  );
  final inv5 = document(
    kind: DocumentKind.invoice,
    customer: c[4],
    issueOffset: -3,
    items: [(p[0], 6), (p[6], 10)],
    terms: PaymentTerms.net45,
    status: DocumentStatus.viewed,
  );
  final inv6 = document(
    kind: DocumentKind.invoice,
    customer: c[1],
    issueOffset: 0,
    items: [(p[1], 4), (p[3], 6)],
    status: DocumentStatus.draft,
  );
  final inv7 = document(
    kind: DocumentKind.invoice,
    customer: c[2],
    issueOffset: -110,
    items: [(p[0], 4)],
    terms: PaymentTerms.net15,
    status: DocumentStatus.sent,
  );

  final docs = [
    est1,
    est2,
    est3,
    est4,
    inv1,
    inv2,
    inv3,
    inv4,
    inv5,
    inv6,
    inv7,
  ];
  for (final d in docs) {
    db.upsert('documents', d.toJson());
  }

  pay(inv1, inv1.total, -50, PaymentMethod.check, '10442');
  pay(inv3, roundCents(inv3.total / 2), -8, PaymentMethod.ach, 'ACH-88213');

  // Expenses -----------------------------------------------------------------
  String categoryId(String name) => db
      .rows('expense_categories')
      .firstWhere((r) => (r['name'] as String).startsWith(name))['id']
      .toString();

  void expense(
    String title,
    String category,
    double amount,
    int offset,
    Vendor? v,
    PaymentMethod method,
  ) {
    db.upsert(
      'expenses',
      Expense(
        id: generateUuidV4(),
        title: title,
        expenseCategoryId: categoryId(category),
        amount: amount,
        date: _day(offset),
        recurrenceStartDate: null,
        description: '',
        vendorId: v?.id ?? '',
        vendor: v?.displayName ?? '',
        reference: '',
        notes: '',
        recurring: false,
        recurrence: RecurrenceFrequency.none,
        daysWeek: const [],
        iconKey: '',
        paymentMethod: method,
        createdAt: now,
        updatedAt: now,
      ).toJson(),
    );
  }

  expense(
    'Subcontracted electrical work',
    'Contract labor',
    1850,
    -60,
    vendors[0],
    PaymentMethod.check,
  );
  expense(
    'Subcontracted plumbing repair',
    'Contract labor',
    920,
    -32,
    vendors[1],
    PaymentMethod.ach,
  );
  expense(
    'Materials restock',
    'Supplies',
    1264.38,
    -28,
    vendors[2],
    PaymentMethod.card,
  );
  expense(
    'Office electricity',
    'Utilities',
    182.4,
    -15,
    vendors[3],
    PaymentMethod.ach,
  );
  expense('Truck fuel', 'Car & truck', 246.1, -10, null, PaymentMethod.card);
  expense(
    'General liability insurance',
    'Insurance',
    310,
    -40,
    null,
    PaymentMethod.ach,
  );
  expense('Google Ads', 'Advertising', 150, -5, null, PaymentMethod.card);
  expense('Client lunch', 'Meals', 64.2, -4, null, PaymentMethod.card);
}
