String enumKey(Object value) => value.toString().split('.').last;

T enumFromKey<T extends Enum>(List<T> values, Object? raw, T fallback) {
  final key = (raw ?? '').toString().trim();
  for (final value in values) {
    if (value.name == key) return value;
  }
  return fallback;
}

enum ProductType { product, service }

extension ProductTypeLabel on ProductType {
  String get label {
    switch (this) {
      case ProductType.product:
        return 'Product';
      case ProductType.service:
        return 'Service';
    }
  }

  String get key => enumKey(this);
}

/// Kind of sales document. Estimates and invoices share the same editor,
/// line items and PDF engine.
enum DocumentKind { estimate, invoice }

extension DocumentKindLabel on DocumentKind {
  String get key => enumKey(this);

  String get label => this == DocumentKind.estimate ? 'Estimate' : 'Invoice';

  String get pluralLabel =>
      this == DocumentKind.estimate ? 'Estimates' : 'Invoices';

  String get numberPrefix => this == DocumentKind.estimate ? 'EST-' : 'INV-';
}

/// Lifecycle of a sales document.
///
/// Estimates: draft → sent → accepted / declined / expired → converted.
/// Invoices: draft → sent → viewed → partiallyPaid → paid, or voided.
/// "Overdue" is not stored: it is derived from the due date and balance.
enum DocumentStatus {
  draft,
  sent,
  viewed,
  accepted,
  declined,
  expired,
  converted,
  partiallyPaid,
  paid,
  voided,
}

extension DocumentStatusValue on DocumentStatus {
  String get key => enumKey(this);

  bool get isClosedWon =>
      this == DocumentStatus.accepted ||
      this == DocumentStatus.converted ||
      this == DocumentStatus.paid;

  String get label {
    switch (this) {
      case DocumentStatus.draft:
        return 'Draft';
      case DocumentStatus.sent:
        return 'Sent';
      case DocumentStatus.viewed:
        return 'Viewed';
      case DocumentStatus.accepted:
        return 'Accepted';
      case DocumentStatus.declined:
        return 'Declined';
      case DocumentStatus.expired:
        return 'Expired';
      case DocumentStatus.converted:
        return 'Converted';
      case DocumentStatus.partiallyPaid:
        return 'Partially paid';
      case DocumentStatus.paid:
        return 'Paid';
      case DocumentStatus.voided:
        return 'Void';
    }
  }
}

const estimateStatuses = <DocumentStatus>[
  DocumentStatus.draft,
  DocumentStatus.sent,
  DocumentStatus.accepted,
  DocumentStatus.declined,
  DocumentStatus.expired,
  DocumentStatus.converted,
];

const invoiceStatuses = <DocumentStatus>[
  DocumentStatus.draft,
  DocumentStatus.sent,
  DocumentStatus.viewed,
  DocumentStatus.partiallyPaid,
  DocumentStatus.paid,
  DocumentStatus.voided,
];

/// Standard US payment terms.
enum PaymentTerms {
  dueOnReceipt,
  net7,
  net10,
  net15,
  net30,
  net45,
  net60,
  net90,
  twoTenNet30,
  custom,
}

extension PaymentTermsValue on PaymentTerms {
  String get key => enumKey(this);

  /// Days until the invoice is due. `null` for [PaymentTerms.custom].
  int? get days {
    switch (this) {
      case PaymentTerms.dueOnReceipt:
        return 0;
      case PaymentTerms.net7:
        return 7;
      case PaymentTerms.net10:
        return 10;
      case PaymentTerms.net15:
        return 15;
      case PaymentTerms.net30:
      case PaymentTerms.twoTenNet30:
        return 30;
      case PaymentTerms.net45:
        return 45;
      case PaymentTerms.net60:
        return 60;
      case PaymentTerms.net90:
        return 90;
      case PaymentTerms.custom:
        return null;
    }
  }

  String get label {
    switch (this) {
      case PaymentTerms.dueOnReceipt:
        return 'Due on receipt';
      case PaymentTerms.net7:
        return 'Net 7';
      case PaymentTerms.net10:
        return 'Net 10';
      case PaymentTerms.net15:
        return 'Net 15';
      case PaymentTerms.net30:
        return 'Net 30';
      case PaymentTerms.net45:
        return 'Net 45';
      case PaymentTerms.net60:
        return 'Net 60';
      case PaymentTerms.net90:
        return 'Net 90';
      case PaymentTerms.twoTenNet30:
        return '2/10 Net 30';
      case PaymentTerms.custom:
        return 'Custom';
    }
  }

  DateTime dueDateFrom(DateTime issueDate) {
    final d = days ?? 30;
    return DateTime(issueDate.year, issueDate.month, issueDate.day + d);
  }
}

/// Payment methods commonly used by US small businesses.
/// Card data is never stored: card payments are recorded after the fact.
enum PaymentMethod { ach, wire, check, card, cash, zelle, venmo, paypal, other }

extension PaymentMethodValue on PaymentMethod {
  String get key => enumKey(this);

  String get label {
    switch (this) {
      case PaymentMethod.ach:
        return 'ACH / Bank transfer';
      case PaymentMethod.wire:
        return 'Wire transfer';
      case PaymentMethod.check:
        return 'Check';
      case PaymentMethod.card:
        return 'Credit / Debit card';
      case PaymentMethod.cash:
        return 'Cash';
      case PaymentMethod.zelle:
        return 'Zelle';
      case PaymentMethod.venmo:
        return 'Venmo';
      case PaymentMethod.paypal:
        return 'PayPal';
      case PaymentMethod.other:
        return 'Other';
    }
  }

  /// Label for the reference field (e.g. check number).
  String get referenceLabel {
    switch (this) {
      case PaymentMethod.check:
        return 'Check #';
      case PaymentMethod.ach:
      case PaymentMethod.wire:
        return 'Transaction ID';
      case PaymentMethod.card:
        return 'Last 4 / Auth code';
      default:
        return 'Reference';
    }
  }
}

/// Federal tax classification from IRS Form W-9.
enum VendorEntityType {
  individual,
  soleProprietor,
  singleMemberLlc,
  llcPartnership,
  llcCCorp,
  llcSCorp,
  cCorporation,
  sCorporation,
  partnership,
  trustEstate,
  other,
}

extension VendorEntityTypeValue on VendorEntityType {
  String get key => enumKey(this);

  String get label {
    switch (this) {
      case VendorEntityType.individual:
        return 'Individual';
      case VendorEntityType.soleProprietor:
        return 'Sole proprietor';
      case VendorEntityType.singleMemberLlc:
        return 'Single-member LLC';
      case VendorEntityType.llcPartnership:
        return 'LLC (partnership)';
      case VendorEntityType.llcCCorp:
        return 'LLC (C corporation)';
      case VendorEntityType.llcSCorp:
        return 'LLC (S corporation)';
      case VendorEntityType.cCorporation:
        return 'C corporation';
      case VendorEntityType.sCorporation:
        return 'S corporation';
      case VendorEntityType.partnership:
        return 'Partnership';
      case VendorEntityType.trustEstate:
        return 'Trust / Estate';
      case VendorEntityType.other:
        return 'Other';
    }
  }

  /// Corporations are generally exempt from 1099-NEC reporting
  /// (attorneys and medical providers are exceptions).
  bool get usually1099 =>
      this != VendorEntityType.cCorporation &&
      this != VendorEntityType.sCorporation &&
      this != VendorEntityType.llcCCorp &&
      this != VendorEntityType.llcSCorp;
}

/// Reasons a customer is exempt from sales tax.
enum TaxExemptionReason {
  none,
  resale,
  nonprofit,
  government,
  manufacturing,
  agriculture,
  other,
}

extension TaxExemptionReasonValue on TaxExemptionReason {
  String get key => enumKey(this);

  String get label {
    switch (this) {
      case TaxExemptionReason.none:
        return 'Not exempt';
      case TaxExemptionReason.resale:
        return 'Resale certificate';
      case TaxExemptionReason.nonprofit:
        return 'Nonprofit (501(c)(3))';
      case TaxExemptionReason.government:
        return 'Government entity';
      case TaxExemptionReason.manufacturing:
        return 'Manufacturing';
      case TaxExemptionReason.agriculture:
        return 'Agriculture';
      case TaxExemptionReason.other:
        return 'Other';
    }
  }
}

enum AccountingBasis { cash, accrual }

extension AccountingBasisValue on AccountingBasis {
  String get key => enumKey(this);
  String get label =>
      this == AccountingBasis.cash ? 'Cash basis' : 'Accrual basis';
}

enum RecurrenceFrequency {
  none,
  everyDay,
  weekdays,
  weekend,
  everyWeek,
  everyTwoWeeks,
  everyFourWeeks,
  everyMonth,
  everyTwoMonths,
  everyThreeMonths,
  everyFourMonths,
  everySixMonths,
  everyYear,
}

enum UserRole { admin, user }

extension RecurrenceFrequencyValue on RecurrenceFrequency {
  String get key => enumKey(this);
}

extension UserRoleValue on UserRole {
  String get key => enumKey(this);
}

extension RecurrenceFrequencyLabel on RecurrenceFrequency {
  String get label {
    switch (this) {
      case RecurrenceFrequency.none:
        return 'None';
      case RecurrenceFrequency.everyDay:
        return 'Every day';
      case RecurrenceFrequency.weekdays:
        return 'Weekdays';
      case RecurrenceFrequency.weekend:
        return 'Weekend';
      case RecurrenceFrequency.everyWeek:
        return 'Every week';
      case RecurrenceFrequency.everyTwoWeeks:
        return 'Every two weeks';
      case RecurrenceFrequency.everyFourWeeks:
        return 'Every 4 weeks';
      case RecurrenceFrequency.everyMonth:
        return 'Every month';
      case RecurrenceFrequency.everyTwoMonths:
        return 'Every 2 months';
      case RecurrenceFrequency.everyThreeMonths:
        return 'Every 3 months';
      case RecurrenceFrequency.everyFourMonths:
        return 'Every 4 months';
      case RecurrenceFrequency.everySixMonths:
        return 'Every 6 months';
      case RecurrenceFrequency.everyYear:
        return 'Every year';
    }
  }

  bool get supportsWeekdaySelection => this == RecurrenceFrequency.weekdays;
}

/// US states, DC and territories (USPS codes).
const usStates = <({String code, String name})>[
  (code: 'AL', name: 'Alabama'),
  (code: 'AK', name: 'Alaska'),
  (code: 'AZ', name: 'Arizona'),
  (code: 'AR', name: 'Arkansas'),
  (code: 'CA', name: 'California'),
  (code: 'CO', name: 'Colorado'),
  (code: 'CT', name: 'Connecticut'),
  (code: 'DE', name: 'Delaware'),
  (code: 'DC', name: 'District of Columbia'),
  (code: 'FL', name: 'Florida'),
  (code: 'GA', name: 'Georgia'),
  (code: 'HI', name: 'Hawaii'),
  (code: 'ID', name: 'Idaho'),
  (code: 'IL', name: 'Illinois'),
  (code: 'IN', name: 'Indiana'),
  (code: 'IA', name: 'Iowa'),
  (code: 'KS', name: 'Kansas'),
  (code: 'KY', name: 'Kentucky'),
  (code: 'LA', name: 'Louisiana'),
  (code: 'ME', name: 'Maine'),
  (code: 'MD', name: 'Maryland'),
  (code: 'MA', name: 'Massachusetts'),
  (code: 'MI', name: 'Michigan'),
  (code: 'MN', name: 'Minnesota'),
  (code: 'MS', name: 'Mississippi'),
  (code: 'MO', name: 'Missouri'),
  (code: 'MT', name: 'Montana'),
  (code: 'NE', name: 'Nebraska'),
  (code: 'NV', name: 'Nevada'),
  (code: 'NH', name: 'New Hampshire'),
  (code: 'NJ', name: 'New Jersey'),
  (code: 'NM', name: 'New Mexico'),
  (code: 'NY', name: 'New York'),
  (code: 'NC', name: 'North Carolina'),
  (code: 'ND', name: 'North Dakota'),
  (code: 'OH', name: 'Ohio'),
  (code: 'OK', name: 'Oklahoma'),
  (code: 'OR', name: 'Oregon'),
  (code: 'PA', name: 'Pennsylvania'),
  (code: 'RI', name: 'Rhode Island'),
  (code: 'SC', name: 'South Carolina'),
  (code: 'SD', name: 'South Dakota'),
  (code: 'TN', name: 'Tennessee'),
  (code: 'TX', name: 'Texas'),
  (code: 'UT', name: 'Utah'),
  (code: 'VT', name: 'Vermont'),
  (code: 'VA', name: 'Virginia'),
  (code: 'WA', name: 'Washington'),
  (code: 'WV', name: 'West Virginia'),
  (code: 'WI', name: 'Wisconsin'),
  (code: 'WY', name: 'Wyoming'),
  (code: 'PR', name: 'Puerto Rico'),
  (code: 'GU', name: 'Guam'),
  (code: 'VI', name: 'U.S. Virgin Islands'),
  (code: 'AS', name: 'American Samoa'),
  (code: 'MP', name: 'Northern Mariana Islands'),
];

/// States without a statewide sales tax (Alaska allows local sales taxes).
const noStatewideSalesTaxStates = {'AK', 'DE', 'MT', 'NH', 'OR'};

/// IRS Schedule C (Form 1040) expense lines, used as default expense
/// categories so totals map straight to the tax return.
const scheduleCExpenseCategories = <({String name, String line})>[
  (name: 'Advertising', line: '8'),
  (name: 'Car & truck expenses', line: '9'),
  (name: 'Commissions & fees', line: '10'),
  (name: 'Contract labor', line: '11'),
  (name: 'Depreciation', line: '13'),
  (name: 'Employee benefit programs', line: '14'),
  (name: 'Insurance (other than health)', line: '15'),
  (name: 'Interest', line: '16'),
  (name: 'Legal & professional services', line: '17'),
  (name: 'Office expense', line: '18'),
  (name: 'Pension & profit-sharing plans', line: '19'),
  (name: 'Rent or lease', line: '20'),
  (name: 'Repairs & maintenance', line: '21'),
  (name: 'Supplies', line: '22'),
  (name: 'Taxes & licenses', line: '23'),
  (name: 'Travel', line: '24a'),
  (name: 'Meals (50% deductible)', line: '24b'),
  (name: 'Utilities', line: '25'),
  (name: 'Wages', line: '26'),
  (name: 'Other expenses', line: '27a'),
];

/// Full name of a US state / territory code ("TX" → "Texas").
String usStateName(String code) {
  for (final s in usStates) {
    if (s.code == code) return s.name;
  }
  return code;
}
