import 'package:invoicevelo/shared/enums/app_enums.dart';

// -----------------------------------------------------------------------------
// JSON helpers. Every model serializes to English snake_case keys: this is the
// contract the local store uses today and the future backend will use.
// -----------------------------------------------------------------------------

String _s(Object? v) => v == null ? '' : v.toString();
double _d(Object? v) => v is num ? v.toDouble() : double.tryParse(_s(v)) ?? 0;
double? _dn(Object? v) =>
    v == null ? null : (v is num ? v.toDouble() : double.tryParse(_s(v)));
int _i(Object? v, [int fallback = 0]) =>
    v is num ? v.toInt() : int.tryParse(_s(v)) ?? fallback;
bool _b(Object? v, [bool fallback = false]) =>
    v is bool ? v : (v == null ? fallback : _s(v) == 'true');
DateTime _dt(Object? v) => DateTime.tryParse(_s(v)) ?? DateTime.now();
DateTime? _dtn(Object? v) => v == null ? null : DateTime.tryParse(_s(v));
String? _iso(DateTime? v) => v?.toIso8601String();
List<Map<String, dynamic>> _maps(Object? v) => (v as List? ?? const [])
    .whereType<Map>()
    .map((e) => e.cast<String, dynamic>())
    .toList();
List<int> _ints(Object? v) =>
    (v as List? ?? const []).map((e) => _i(e)).toList();
List<String> _strings(Object? v) =>
    (v as List? ?? const []).map((e) => _s(e)).toList();

/// Postal address in US format.
class PostalAddress {
  const PostalAddress({
    this.street = '',
    this.apartmentSuite = '',
    this.city = '',
    this.state = '',
    this.postalCode = '',
    this.country = 'United States',
  });

  final String street;
  final String apartmentSuite;
  final String city;

  /// Two-letter USPS code for US addresses.
  final String state;

  /// ZIP or ZIP+4 for US addresses.
  final String postalCode;
  final String country;

  bool get isEmpty =>
      street.trim().isEmpty &&
      city.trim().isEmpty &&
      state.trim().isEmpty &&
      postalCode.trim().isEmpty;

  /// Multi-line US format:
  /// 123 Main St, Suite 4
  /// Austin, TX 78701
  List<String> get lines {
    final first = [
      street,
      apartmentSuite,
    ].where((p) => p.trim().isNotEmpty).join(', ');
    final cityState = [
      city,
      state,
    ].where((p) => p.trim().isNotEmpty).join(', ');
    final second = [
      cityState,
      postalCode,
    ].where((p) => p.trim().isNotEmpty).join(' ');
    final isUs =
        country.trim().isEmpty ||
        country.trim().toLowerCase() == 'united states' ||
        country.trim().toUpperCase() == 'US' ||
        country.trim().toUpperCase() == 'USA';
    return [
      first,
      second,
      if (!isUs) country,
    ].where((p) => p.trim().isNotEmpty).toList();
  }

  String get singleLine => lines.join(', ');

  PostalAddress copyWith({
    String? street,
    String? apartmentSuite,
    String? city,
    String? state,
    String? postalCode,
    String? country,
  }) {
    return PostalAddress(
      street: street ?? this.street,
      apartmentSuite: apartmentSuite ?? this.apartmentSuite,
      city: city ?? this.city,
      state: state ?? this.state,
      postalCode: postalCode ?? this.postalCode,
      country: country ?? this.country,
    );
  }

  Map<String, dynamic> toJson() => {
    'street': street,
    'apartment_suite': apartmentSuite,
    'city': city,
    'state': state,
    'postal_code': postalCode,
    'country': country,
  };

  factory PostalAddress.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const PostalAddress();
    return PostalAddress(
      street: _s(j['street']),
      apartmentSuite: _s(j['apartment_suite']),
      city: _s(j['city']),
      state: _s(j['state']),
      postalCode: _s(j['postal_code']),
      country: _s(j['country']).isEmpty ? 'United States' : _s(j['country']),
    );
  }
}

class Customer {
  Customer({
    required this.id,
    required this.number,
    this.idNumber = '',
    required this.name,
    required this.company,
    this.taxId = '',
    required this.contact,
    required this.phone,
    required this.email,
    this.address = '',
    this.street = '',
    this.apartmentSuite = '',
    this.city = '',
    this.stateProvince = '',
    this.postalCode = '',
    this.country = 'United States',
    this.shippingAddress = const PostalAddress(),
    this.shippingSameAsBilling = true,
    this.taxExempt = false,
    this.exemptionReason = TaxExemptionReason.none,
    this.exemptionCertificate = '',
    this.exemptionExpiresOn,
    this.paymentTerms = PaymentTerms.net30,
    required this.notes,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String number;
  final String idNumber;
  final String name;
  final String company;

  /// Optional EIN / tax ID of the customer (B2B).
  final String taxId;
  final String contact;
  final String phone;
  final String email;

  /// Free-form legacy address. Prefer [billingAddress].
  final String address;
  final String street;
  final String apartmentSuite;
  final String city;
  final String stateProvince;
  final String postalCode;
  final String country;
  final PostalAddress shippingAddress;
  final bool shippingSameAsBilling;

  /// Sales-tax exemption. A certificate must be kept on file for every
  /// exempt sale.
  final bool taxExempt;
  final TaxExemptionReason exemptionReason;
  final String exemptionCertificate;
  final DateTime? exemptionExpiresOn;

  final PaymentTerms paymentTerms;
  final String notes;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  PostalAddress get billingAddress => PostalAddress(
    street: street,
    apartmentSuite: apartmentSuite,
    city: city,
    state: stateProvince,
    postalCode: postalCode,
    country: country,
  );

  PostalAddress get effectiveShippingAddress =>
      shippingSameAsBilling || shippingAddress.isEmpty
      ? billingAddress
      : shippingAddress;

  String get displayName {
    final c = company.trim();
    final n = name.trim();
    if (c.isNotEmpty && n.isNotEmpty && c != n) return '$c ($n)';
    return c.isNotEmpty ? c : n;
  }

  /// Exempt only while the certificate is valid.
  bool isExemptOn(DateTime date) {
    if (!taxExempt) return false;
    final expires = exemptionExpiresOn;
    return expires == null || !date.isAfter(expires);
  }

  Customer copyWith({
    String? number,
    String? idNumber,
    String? name,
    bool? active,
    DateTime? updatedAt,
  }) {
    return Customer.fromJson({
      ...toJson(),
      'number': number ?? this.number,
      'id_number': idNumber ?? this.idNumber,
      'name': name ?? this.name,
      'active': active ?? this.active,
      'updated_at': (updatedAt ?? this.updatedAt).toIso8601String(),
    });
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'number': number,
    'id_number': idNumber,
    'name': name,
    'company': company,
    'tax_id': taxId,
    'contact': contact,
    'phone': phone,
    'email': email,
    'address': address,
    'billing_address': billingAddress.toJson(),
    'shipping_address': shippingAddress.toJson(),
    'shipping_same_as_billing': shippingSameAsBilling,
    'tax_exempt': taxExempt,
    'exemption_reason': exemptionReason.key,
    'exemption_certificate': exemptionCertificate,
    'exemption_expires_on': _iso(exemptionExpiresOn),
    'payment_terms': paymentTerms.key,
    'notes': notes,
    'active': active,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Customer.fromJson(Map<String, dynamic> j) {
    final billing = PostalAddress.fromJson(
      (j['billing_address'] as Map?)?.cast<String, dynamic>(),
    );
    return Customer(
      id: _s(j['id']),
      number: _s(j['number']),
      idNumber: _s(j['id_number']),
      name: _s(j['name']),
      company: _s(j['company']),
      taxId: _s(j['tax_id']),
      contact: _s(j['contact']),
      phone: _s(j['phone']),
      email: _s(j['email']),
      address: _s(j['address']),
      street: billing.street,
      apartmentSuite: billing.apartmentSuite,
      city: billing.city,
      stateProvince: billing.state,
      postalCode: billing.postalCode,
      country: billing.country,
      shippingAddress: PostalAddress.fromJson(
        (j['shipping_address'] as Map?)?.cast<String, dynamic>(),
      ),
      shippingSameAsBilling: _b(j['shipping_same_as_billing'], true),
      taxExempt: _b(j['tax_exempt']),
      exemptionReason: enumFromKey(
        TaxExemptionReason.values,
        j['exemption_reason'],
        TaxExemptionReason.none,
      ),
      exemptionCertificate: _s(j['exemption_certificate']),
      exemptionExpiresOn: _dtn(j['exemption_expires_on']),
      paymentTerms: enumFromKey(
        PaymentTerms.values,
        j['payment_terms'],
        PaymentTerms.net30,
      ),
      notes: _s(j['notes']),
      active: _b(j['active'], true),
      createdAt: _dt(j['created_at']),
      updatedAt: _dt(j['updated_at']),
    );
  }
}

class Vendor {
  Vendor({
    required this.id,
    required this.number,
    this.idNumber = '',
    required this.name,
    required this.company,
    this.taxId = '',
    required this.contact,
    required this.phone,
    required this.email,
    this.address = '',
    this.mailingAddress = const PostalAddress(),
    this.entityType = VendorEntityType.soleProprietor,
    this.is1099Eligible = false,
    this.w9OnFile = false,
    required this.notes,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String number;
  final String idNumber;
  final String name;
  final String company;

  /// Masked TIN (EIN or SSN). Only the last 4 digits are ever stored.
  final String taxId;
  final String contact;
  final String phone;
  final String email;
  final String address;
  final PostalAddress mailingAddress;

  /// Federal tax classification from Form W-9.
  final VendorEntityType entityType;

  /// Track payments to this vendor for Form 1099-NEC.
  final bool is1099Eligible;
  final bool w9OnFile;
  final String notes;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get displayName {
    final c = company.trim();
    return c.isNotEmpty ? c : name.trim();
  }

  Vendor copyWith({
    String? number,
    String? idNumber,
    String? name,
    bool? active,
    DateTime? updatedAt,
  }) {
    return Vendor.fromJson({
      ...toJson(),
      'number': number ?? this.number,
      'id_number': idNumber ?? this.idNumber,
      'name': name ?? this.name,
      'active': active ?? this.active,
      'updated_at': (updatedAt ?? this.updatedAt).toIso8601String(),
    });
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'number': number,
    'id_number': idNumber,
    'name': name,
    'company': company,
    'tin_last4': taxId,
    'contact': contact,
    'phone': phone,
    'email': email,
    'address': address,
    'mailing_address': mailingAddress.toJson(),
    'entity_type': entityType.key,
    'is_1099_eligible': is1099Eligible,
    'w9_on_file': w9OnFile,
    'notes': notes,
    'active': active,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Vendor.fromJson(Map<String, dynamic> j) => Vendor(
    id: _s(j['id']),
    number: _s(j['number']),
    idNumber: _s(j['id_number']),
    name: _s(j['name']),
    company: _s(j['company']),
    taxId: maskTin(_s(j['tin_last4'])),
    contact: _s(j['contact']),
    phone: _s(j['phone']),
    email: _s(j['email']),
    address: _s(j['address']),
    mailingAddress: PostalAddress.fromJson(
      (j['mailing_address'] as Map?)?.cast<String, dynamic>(),
    ),
    entityType: enumFromKey(
      VendorEntityType.values,
      j['entity_type'],
      VendorEntityType.soleProprietor,
    ),
    is1099Eligible: _b(j['is_1099_eligible']),
    w9OnFile: _b(j['w9_on_file']),
    notes: _s(j['notes']),
    active: _b(j['active'], true),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

/// Keeps only the last 4 digits of a TIN. Full SSNs/EINs are never stored.
String maskTin(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';
  final last4 = digits.length <= 4
      ? digits
      : digits.substring(digits.length - 4);
  return last4;
}

class CategoryProduct {
  CategoryProduct({
    required this.id,
    required this.name,
    required this.description,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class MaterialItem {
  MaterialItem({
    required this.id,
    required this.name,
    required this.description,
    required this.type,
    required this.unit,
    required this.unitCost,
    required this.availableStock,
    this.vendorId,
    required this.vendor,
    required this.sku,
    required this.productIds,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final String type;
  final String unit;
  final double unitCost;
  final double availableStock;
  final String? vendorId;
  final String vendor;
  final String sku;
  final List<String> productIds;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  MaterialItem copyWith({
    String? name,
    String? description,
    String? type,
    String? unit,
    double? unitCost,
    double? availableStock,
    String? vendorId,
    String? vendor,
    String? sku,
    List<String>? productIds,
    bool? active,
    DateTime? updatedAt,
  }) {
    return MaterialItem(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      type: type ?? this.type,
      unit: unit ?? this.unit,
      unitCost: unitCost ?? this.unitCost,
      availableStock: availableStock ?? this.availableStock,
      vendorId: vendorId ?? this.vendorId,
      vendor: vendor ?? this.vendor,
      sku: sku ?? this.sku,
      productIds: productIds ?? this.productIds,
      active: active ?? this.active,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'type': type,
    'unit': unit,
    'unit_cost': unitCost,
    'available_stock': availableStock,
    'vendor_id': vendorId,
    'vendor': vendor,
    'sku': sku,
    'product_ids': productIds,
    'active': active,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory MaterialItem.fromJson(Map<String, dynamic> j) => MaterialItem(
    id: _s(j['id']),
    name: _s(j['name']),
    description: _s(j['description']),
    type: _s(j['type']),
    unit: _s(j['unit']),
    unitCost: _d(j['unit_cost']),
    availableStock: _d(j['available_stock']),
    vendorId: j['vendor_id'] == null ? null : _s(j['vendor_id']),
    vendor: _s(j['vendor']),
    sku: _s(j['sku']),
    productIds: _strings(j['product_ids']),
    active: _b(j['active'], true),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

/// Material or free-form component used to build a product's cost.
class ProductComponentInput {
  ProductComponentInput({
    required this.type,
    required this.materialId,
    required this.customName,
    required this.quantity,
    required this.consumptionUnit,
    required this.unitCost,
    required this.order,
  });

  final String type;
  final String? materialId;
  final String? customName;
  final double quantity;
  final String consumptionUnit;
  final double unitCost;
  final int order;

  Map<String, dynamic> toJson() => {
    'type': type,
    'material_id': materialId,
    'custom_name': customName,
    'quantity': quantity,
    'consumption_unit': consumptionUnit,
    'unit_cost': unitCost,
    'order': order,
  };

  factory ProductComponentInput.fromJson(Map<String, dynamic> j) =>
      ProductComponentInput(
        type: _s(j['type']),
        materialId: j['material_id'] == null ? null : _s(j['material_id']),
        customName: j['custom_name'] == null ? null : _s(j['custom_name']),
        quantity: _d(j['quantity']),
        consumptionUnit: _s(j['consumption_unit']),
        unitCost: _d(j['unit_cost']),
        order: _i(j['order']),
      );
}

/// Volume pricing tier.
class ProductPriceRangeInput {
  ProductPriceRangeInput({
    required this.quantityFrom,
    required this.quantityTo,
    required this.price,
  });

  final double quantityFrom;
  final double quantityTo;
  final double price;

  Map<String, dynamic> toJson() => {
    'quantity_from': quantityFrom,
    'quantity_to': quantityTo,
    'price': price,
  };

  factory ProductPriceRangeInput.fromJson(Map<String, dynamic> j) =>
      ProductPriceRangeInput(
        quantityFrom: _d(j['quantity_from']),
        quantityTo: _d(j['quantity_to']),
        price: _d(j['price']),
      );
}

class Product {
  Product({
    required this.id,
    required this.type,
    required this.name,
    required this.description,
    required this.basePrice,
    required this.cost,
    required this.categoryId,
    this.categoryName = '',
    required this.unit,
    required this.sku,
    required this.imageUrl,
    this.imageBucket = '',
    this.imagePath = '',
    this.taxable = true,
    this.pricingMode = 'fixed',
    this.autoCalculateBaseCost = false,
    this.defaultQuantity,
    this.maxQuantity,
    this.components = const [],
    this.rangePrices = const [],
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final ProductType type;
  final String name;
  final String description;
  final double basePrice;
  final double cost;
  final String categoryId;
  final String categoryName;
  final String unit;
  final String sku;
  final String imageUrl;
  final String imageBucket;
  final String imagePath;

  /// Whether sales tax applies to this item. Physical goods are usually
  /// taxable; most services are not (varies by state).
  final bool taxable;
  final String pricingMode;
  final bool autoCalculateBaseCost;
  final double? defaultQuantity;
  final double? maxQuantity;
  final List<ProductComponentInput> components;
  final List<ProductPriceRangeInput> rangePrices;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  Product copyWith({String? imageUrl, DateTime? updatedAt}) {
    return Product.fromJson({
      ...toJson(),
      'image_url': imageUrl ?? this.imageUrl,
      'updated_at': (updatedAt ?? this.updatedAt).toIso8601String(),
    });
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.key,
    'name': name,
    'description': description,
    'base_price': basePrice,
    'cost': cost,
    'category_id': categoryId,
    'category_name': categoryName,
    'unit': unit,
    'sku': sku,
    'image_url': imageUrl,
    'taxable': taxable,
    'pricing_mode': pricingMode,
    'auto_calculate_base_cost': autoCalculateBaseCost,
    'default_quantity': defaultQuantity,
    'max_quantity': maxQuantity,
    'components': components.map((c) => c.toJson()).toList(),
    'range_prices': rangePrices.map((r) => r.toJson()).toList(),
    'active': active,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id: _s(j['id']),
    type: enumFromKey(ProductType.values, j['type'], ProductType.product),
    name: _s(j['name']),
    description: _s(j['description']),
    basePrice: _d(j['base_price']),
    cost: _d(j['cost']),
    categoryId: _s(j['category_id']),
    categoryName: _s(j['category_name']),
    unit: _s(j['unit']),
    sku: _s(j['sku']),
    imageUrl: _s(j['image_url']),
    taxable: _b(j['taxable'], true),
    pricingMode: _s(j['pricing_mode']).isEmpty
        ? 'fixed'
        : _s(j['pricing_mode']),
    autoCalculateBaseCost: _b(j['auto_calculate_base_cost']),
    defaultQuantity: _dn(j['default_quantity']),
    maxQuantity: _dn(j['max_quantity']),
    components: _maps(
      j['components'],
    ).map(ProductComponentInput.fromJson).toList(),
    rangePrices: _maps(
      j['range_prices'],
    ).map(ProductPriceRangeInput.fromJson).toList(),
    active: _b(j['active'], true),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

/// Estimate or invoice. Totals are computed with [DocumentTotals] so the
/// editor, the list, the PDF and the reports always agree.
class SalesDocument {
  SalesDocument({
    required this.id,
    this.kind = DocumentKind.estimate,
    required this.number,
    required this.customerId,
    required this.issueDate,
    required this.dueDate,
    this.paymentTerms = PaymentTerms.net30,
    this.poNumber = '',
    this.discountType = 'amount',
    this.discountValue = 0,
    this.partialDeposit = 0,
    this.taxRateId = '',
    this.taxRateName = '',
    required this.taxPercent,
    this.shippingAmount = 0,
    this.shippingTaxable = false,
    this.taxExempt = false,
    required this.subtotal,
    required this.discountTotal,
    this.taxableSubtotal = 0,
    required this.taxTotal,
    required this.total,
    required this.notes,
    required this.privateNotes,
    required this.terms,
    required this.footer,
    required this.status,
    required this.userId,
    required this.companyId,
    this.sourceDocumentId = '',
    this.convertedDocumentId = '',
    this.sentAt,
    this.voidedAt,
    this.voidReason = '',
    this.lines = const [],
    required this.createdAt,
    required this.updatedAt,
    this.paidTotal = 0,
    this.balanceTotal = 0,
  });

  final String id;
  final DocumentKind kind;

  /// Sequential document number (e.g. INV-0001). Immutable once sent.
  final String number;
  final String customerId;
  final DateTime issueDate;

  /// Due date (invoices) or "valid until" (estimates).
  final DateTime dueDate;
  final PaymentTerms paymentTerms;
  final String poNumber;

  /// 'amount' or 'percent'.
  final String discountType;
  final double discountValue;
  final double partialDeposit;

  /// Sales tax rate applied to the taxable subtotal.
  final String taxRateId;
  final String taxRateName;
  final double taxPercent;
  final double shippingAmount;
  final bool shippingTaxable;

  /// Customer was exempt (certificate on file) when the document was issued.
  final bool taxExempt;
  final double subtotal;
  final double discountTotal;
  final double taxableSubtotal;
  final double taxTotal;
  final double total;
  final String notes;
  final String privateNotes;
  final String terms;
  final String footer;
  final DocumentStatus status;
  final String userId;
  final String companyId;

  /// Estimate this invoice was created from.
  final String sourceDocumentId;

  /// Invoice created from this estimate.
  final String convertedDocumentId;
  final DateTime? sentAt;
  final DateTime? voidedAt;
  final String voidReason;
  final List<DocumentLine> lines;
  final DateTime createdAt;
  final DateTime updatedAt;
  final double paidTotal;
  final double balanceTotal;

  /// Kept for older call sites.
  String get folio => number;

  bool get isInvoice => kind == DocumentKind.invoice;
  bool get isEstimate => kind == DocumentKind.estimate;
  bool get isVoid => status == DocumentStatus.voided;

  bool get isPaid {
    if (total <= 0) return false;
    return paidTotal >= total - 0.005;
  }

  /// An issued invoice cannot be edited or deleted: it can only be voided.
  bool get isLocked => isInvoice && status != DocumentStatus.draft;

  bool isOverdueOn(DateTime today) {
    if (!isInvoice || isVoid || status == DocumentStatus.draft) return false;
    if (balanceTotal <= 0.005) return false;
    final due = DateTime(dueDate.year, dueDate.month, dueDate.day);
    final day = DateTime(today.year, today.month, today.day);
    return day.isAfter(due);
  }

  bool get isOverdue => isOverdueOn(DateTime.now());

  int daysOverdueOn(DateTime today) {
    if (!isOverdueOn(today)) return 0;
    final due = DateTime(dueDate.year, dueDate.month, dueDate.day);
    final day = DateTime(today.year, today.month, today.day);
    return day.difference(due).inDays;
  }

  SalesDocument copyWith({
    DocumentStatus? status,
    double? paidTotal,
    double? balanceTotal,
    String? convertedDocumentId,
    DateTime? sentAt,
    DateTime? voidedAt,
    String? voidReason,
    List<DocumentLine>? lines,
  }) {
    return SalesDocument.fromJson({
      ...toJson(),
      'status': (status ?? this.status).key,
      'converted_document_id': convertedDocumentId ?? this.convertedDocumentId,
      'sent_at': _iso(sentAt ?? this.sentAt),
      'voided_at': _iso(voidedAt ?? this.voidedAt),
      'void_reason': voidReason ?? this.voidReason,
      if (lines != null) 'lines': lines.map((l) => l.toJson()).toList(),
      'updated_at': DateTime.now().toIso8601String(),
    }).withPayments(
      paidTotal: paidTotal ?? this.paidTotal,
      balanceTotal: balanceTotal ?? this.balanceTotal,
    );
  }

  SalesDocument withPayments({
    required double paidTotal,
    required double balanceTotal,
  }) {
    return SalesDocument(
      id: id,
      kind: kind,
      number: number,
      customerId: customerId,
      issueDate: issueDate,
      dueDate: dueDate,
      paymentTerms: paymentTerms,
      poNumber: poNumber,
      discountType: discountType,
      discountValue: discountValue,
      partialDeposit: partialDeposit,
      taxRateId: taxRateId,
      taxRateName: taxRateName,
      taxPercent: taxPercent,
      shippingAmount: shippingAmount,
      shippingTaxable: shippingTaxable,
      taxExempt: taxExempt,
      subtotal: subtotal,
      discountTotal: discountTotal,
      taxableSubtotal: taxableSubtotal,
      taxTotal: taxTotal,
      total: total,
      notes: notes,
      privateNotes: privateNotes,
      terms: terms,
      footer: footer,
      status: status,
      userId: userId,
      companyId: companyId,
      sourceDocumentId: sourceDocumentId,
      convertedDocumentId: convertedDocumentId,
      sentAt: sentAt,
      voidedAt: voidedAt,
      voidReason: voidReason,
      lines: lines,
      createdAt: createdAt,
      updatedAt: updatedAt,
      paidTotal: paidTotal,
      balanceTotal: balanceTotal,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.key,
    'number': number,
    'customer_id': customerId,
    'issue_date': issueDate.toIso8601String(),
    'due_date': dueDate.toIso8601String(),
    'payment_terms': paymentTerms.key,
    'po_number': poNumber,
    'discount_type': discountType,
    'discount_value': discountValue,
    'partial_deposit': partialDeposit,
    'tax_rate_id': taxRateId,
    'tax_rate_name': taxRateName,
    'tax_percent': taxPercent,
    'shipping_amount': shippingAmount,
    'shipping_taxable': shippingTaxable,
    'tax_exempt': taxExempt,
    'subtotal': subtotal,
    'discount_total': discountTotal,
    'taxable_subtotal': taxableSubtotal,
    'tax_total': taxTotal,
    'total': total,
    'notes': notes,
    'private_notes': privateNotes,
    'terms': terms,
    'footer': footer,
    'status': status.key,
    'user_id': userId,
    'company_id': companyId,
    'source_document_id': sourceDocumentId,
    'converted_document_id': convertedDocumentId,
    'sent_at': _iso(sentAt),
    'voided_at': _iso(voidedAt),
    'void_reason': voidReason,
    'lines': lines.map((l) => l.toJson()).toList(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory SalesDocument.fromJson(Map<String, dynamic> j) => SalesDocument(
    id: _s(j['id']),
    kind: enumFromKey(DocumentKind.values, j['kind'], DocumentKind.estimate),
    number: _s(j['number']),
    customerId: _s(j['customer_id']),
    issueDate: _dt(j['issue_date']),
    dueDate: _dt(j['due_date']),
    paymentTerms: enumFromKey(
      PaymentTerms.values,
      j['payment_terms'],
      PaymentTerms.net30,
    ),
    poNumber: _s(j['po_number']),
    discountType: _s(j['discount_type']) == 'percent' ? 'percent' : 'amount',
    discountValue: _d(j['discount_value']),
    partialDeposit: _d(j['partial_deposit']),
    taxRateId: _s(j['tax_rate_id']),
    taxRateName: _s(j['tax_rate_name']),
    taxPercent: _d(j['tax_percent']),
    shippingAmount: _d(j['shipping_amount']),
    shippingTaxable: _b(j['shipping_taxable']),
    taxExempt: _b(j['tax_exempt']),
    subtotal: _d(j['subtotal']),
    discountTotal: _d(j['discount_total']),
    taxableSubtotal: _d(j['taxable_subtotal']),
    taxTotal: _d(j['tax_total']),
    total: _d(j['total']),
    notes: _s(j['notes']),
    privateNotes: _s(j['private_notes']),
    terms: _s(j['terms']),
    footer: _s(j['footer']),
    status: enumFromKey(
      DocumentStatus.values,
      j['status'],
      DocumentStatus.draft,
    ),
    userId: _s(j['user_id']),
    companyId: _s(j['company_id']),
    sourceDocumentId: _s(j['source_document_id']),
    convertedDocumentId: _s(j['converted_document_id']),
    sentAt: _dtn(j['sent_at']),
    voidedAt: _dtn(j['voided_at']),
    voidReason: _s(j['void_reason']),
    lines: _maps(j['lines']).map(DocumentLine.fromJson).toList(),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

class DocumentLine {
  DocumentLine({
    required this.id,
    required this.documentId,
    required this.productId,
    required this.concept,
    required this.description,
    required this.unitPrice,
    required this.unit,
    this.discount = 0,
    required this.quantity,
    this.taxable = true,
    required this.amount,
    required this.order,
    this.productImageUrl = '',
    this.productImageBucket = '',
    this.productImagePath = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String documentId;
  final String productId;

  /// Item name.
  final String concept;
  final String description;
  final double unitPrice;
  final String unit;
  final double discount;
  final double quantity;

  /// Sales tax applies to this line.
  final bool taxable;

  /// quantity × unit price (before document discount and tax).
  final double amount;
  final int order;
  final String productImageUrl;
  final String productImageBucket;
  final String productImagePath;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Kept for older call sites.
  String get estimateId => documentId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'document_id': documentId,
    'product_id': productId,
    'concept': concept,
    'description': description,
    'unit_price': unitPrice,
    'unit': unit,
    'discount': discount,
    'quantity': quantity,
    'taxable': taxable,
    'amount': amount,
    'order': order,
    'product_image_url': productImageUrl,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory DocumentLine.fromJson(Map<String, dynamic> j) => DocumentLine(
    id: _s(j['id']),
    documentId: _s(j['document_id']),
    productId: _s(j['product_id']),
    concept: _s(j['concept']),
    description: _s(j['description']),
    unitPrice: _d(j['unit_price']),
    unit: _s(j['unit']),
    discount: _d(j['discount']),
    quantity: _d(j['quantity']),
    taxable: _b(j['taxable'], true),
    amount: _d(j['amount']),
    order: _i(j['order']),
    productImageUrl: _s(j['product_image_url']),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

/// Money received. When [documentId] points to an invoice this is a payment
/// against that invoice (partial payments are several incomes).
class Income {
  Income({
    required this.id,
    required this.title,
    required this.incomeCategoryId,
    required this.customerId,
    required this.documentId,
    required this.amount,
    required this.paymentMethod,
    required this.date,
    required this.reference,
    required this.notes,
    required this.recurring,
    required this.recurrence,
    required this.daysWeek,
    required this.recurrenceStartDate,
    required this.iconKey,
    this.sourceExpenseId = '',
    this.sourceExpenseName = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String incomeCategoryId;
  final String customerId;
  final String documentId;
  final double amount;
  final PaymentMethod paymentMethod;
  final DateTime date;

  /// Check number, transaction ID, etc.
  final String reference;
  final String notes;
  final bool recurring;
  final RecurrenceFrequency recurrence;
  final List<int> daysWeek;
  final DateTime? recurrenceStartDate;
  final String iconKey;
  final String sourceExpenseId;
  final String sourceExpenseName;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Kept for older call sites.
  String get estimateId => documentId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'income_category_id': incomeCategoryId,
    'customer_id': customerId,
    'document_id': documentId,
    'amount': amount,
    'payment_method': paymentMethod.key,
    'date': date.toIso8601String(),
    'reference': reference,
    'notes': notes,
    'recurring': recurring,
    'recurrence': recurrence.key,
    'days_week': daysWeek,
    'recurrence_start_date': _iso(recurrenceStartDate),
    'icon_key': iconKey,
    'source_expense_id': sourceExpenseId,
    'source_expense_name': sourceExpenseName,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Income.fromJson(Map<String, dynamic> j) => Income(
    id: _s(j['id']),
    title: _s(j['title']),
    incomeCategoryId: _s(j['income_category_id']),
    customerId: _s(j['customer_id']),
    documentId: _s(j['document_id']),
    amount: _d(j['amount']),
    paymentMethod: enumFromKey(
      PaymentMethod.values,
      j['payment_method'],
      PaymentMethod.ach,
    ),
    date: _dt(j['date']),
    reference: _s(j['reference']),
    notes: _s(j['notes']),
    recurring: _b(j['recurring']),
    recurrence: enumFromKey(
      RecurrenceFrequency.values,
      j['recurrence'],
      RecurrenceFrequency.none,
    ),
    daysWeek: _ints(j['days_week']),
    recurrenceStartDate: _dtn(j['recurrence_start_date']),
    iconKey: _s(j['icon_key']),
    sourceExpenseId: _s(j['source_expense_id']),
    sourceExpenseName: _s(j['source_expense_name']),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

class IncomeCategory {
  IncomeCategory({
    required this.id,
    required this.name,
    required this.description,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'active': active,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory IncomeCategory.fromJson(Map<String, dynamic> j) => IncomeCategory(
    id: _s(j['id']),
    name: _s(j['name']),
    description: _s(j['description']),
    active: _b(j['active'], true),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

class ExpenseCategory {
  ExpenseCategory({
    required this.id,
    required this.name,
    required this.description,
    this.scheduleCLine = '',
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;

  /// IRS Schedule C line this category rolls up to (e.g. "18").
  final String scheduleCLine;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'schedule_c_line': scheduleCLine,
    'active': active,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory ExpenseCategory.fromJson(Map<String, dynamic> j) => ExpenseCategory(
    id: _s(j['id']),
    name: _s(j['name']),
    description: _s(j['description']),
    scheduleCLine: _s(j['schedule_c_line']),
    active: _b(j['active'], true),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

class Expense {
  Expense({
    required this.id,
    required this.title,
    required this.expenseCategoryId,
    required this.amount,
    required this.date,
    required this.recurrenceStartDate,
    required this.description,
    required this.vendorId,
    required this.vendor,
    required this.reference,
    required this.notes,
    required this.recurring,
    required this.recurrence,
    required this.daysWeek,
    required this.iconKey,
    this.paymentMethod = PaymentMethod.ach,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String expenseCategoryId;
  final double amount;
  final DateTime date;
  final DateTime? recurrenceStartDate;
  final String description;
  final String vendorId;
  final String vendor;
  final String reference;
  final String notes;
  final bool recurring;
  final RecurrenceFrequency recurrence;
  final List<int> daysWeek;
  final String iconKey;

  /// How the vendor was paid. Card/PayPal payments are reported by the
  /// processor on 1099-K, so they are excluded from 1099-NEC totals.
  final PaymentMethod paymentMethod;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'expense_category_id': expenseCategoryId,
    'amount': amount,
    'date': date.toIso8601String(),
    'recurrence_start_date': _iso(recurrenceStartDate),
    'description': description,
    'vendor_id': vendorId,
    'vendor': vendor,
    'reference': reference,
    'notes': notes,
    'recurring': recurring,
    'recurrence': recurrence.key,
    'days_week': daysWeek,
    'icon_key': iconKey,
    'payment_method': paymentMethod.key,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
    id: _s(j['id']),
    title: _s(j['title']),
    expenseCategoryId: _s(j['expense_category_id']),
    amount: _d(j['amount']),
    date: _dt(j['date']),
    recurrenceStartDate: _dtn(j['recurrence_start_date']),
    description: _s(j['description']),
    vendorId: _s(j['vendor_id']),
    vendor: _s(j['vendor']),
    reference: _s(j['reference']),
    notes: _s(j['notes']),
    recurring: _b(j['recurring']),
    recurrence: enumFromKey(
      RecurrenceFrequency.values,
      j['recurrence'],
      RecurrenceFrequency.none,
    ),
    daysWeek: _ints(j['days_week']),
    iconKey: _s(j['icon_key']),
    paymentMethod: enumFromKey(
      PaymentMethod.values,
      j['payment_method'],
      PaymentMethod.ach,
    ),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

class RecurringExpense {
  RecurringExpense({
    required this.id,
    required this.expenseCategoryId,
    required this.name,
    required this.amount,
    required this.frequency,
    required this.daysWeek,
    required this.startDate,
    required this.endDate,
    required this.nextDate,
    required this.active,
    required this.notes,
    required this.iconKey,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String expenseCategoryId;
  final String name;
  final double amount;
  final RecurrenceFrequency frequency;
  final List<int> daysWeek;
  final DateTime startDate;
  final DateTime? endDate;
  final DateTime nextDate;
  final bool active;
  final String notes;
  final String iconKey;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class Reminder {
  Reminder({
    required this.id,
    required this.name,
    required this.description,
    required this.date,
    required this.recurrenceStartDate,
    required this.endDate,
    required this.active,
    required this.recurring,
    required this.recurrence,
    required this.daysWeek,
    required this.iconKey,
    required this.customerId,
    required this.customerName,
    required this.documentId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final DateTime date;
  final DateTime? recurrenceStartDate;
  final DateTime? endDate;
  final bool active;
  final bool recurring;
  final RecurrenceFrequency recurrence;
  final List<int> daysWeek;
  final String iconKey;
  final String customerId;
  final String customerName;
  final String documentId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Kept for older call sites.
  String get estimateId => documentId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'date': date.toIso8601String(),
    'recurrence_start_date': _iso(recurrenceStartDate),
    'end_date': _iso(endDate),
    'active': active,
    'recurring': recurring,
    'recurrence': recurrence.key,
    'days_week': daysWeek,
    'icon_key': iconKey,
    'customer_id': customerId,
    'customer_name': customerName,
    'document_id': documentId,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
    id: _s(j['id']),
    name: _s(j['name']),
    description: _s(j['description']),
    date: _dt(j['date']),
    recurrenceStartDate: _dtn(j['recurrence_start_date']),
    endDate: _dtn(j['end_date']),
    active: _b(j['active'], true),
    recurring: _b(j['recurring']),
    recurrence: enumFromKey(
      RecurrenceFrequency.values,
      j['recurrence'],
      RecurrenceFrequency.none,
    ),
    daysWeek: _ints(j['days_week']),
    iconKey: _s(j['icon_key']),
    customerId: _s(j['customer_id']),
    customerName: _s(j['customer_name']),
    documentId: _s(j['document_id']),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

class CompanyProfile {
  CompanyProfile({
    required this.id,
    required this.logoUrl,
    required this.legalName,
    required this.tradeName,
    required this.taxId,
    required this.address,
    this.street = '',
    this.apartmentSuite = '',
    this.city = '',
    this.stateProvince = '',
    this.postalCode = '',
    this.country = 'United States',
    required this.phone,
    required this.email,
    required this.website,
    this.salesTaxPermit = '',
    this.fiscalYearStartMonth = 1,
    this.accountingBasis = AccountingBasis.cash,
    this.defaultPaymentTerms = PaymentTerms.net30,
    this.paymentInstructions = '',
    this.estimatePrefix = 'EST-',
    this.invoicePrefix = 'INV-',
    this.lateFeePercent = 0,
    this.estimateValidDays = 30,
    required this.primaryColor,
    required this.secondaryColor,
    required this.backgroundColor,
    required this.neutralColor,
    required this.selectedTheme,
    required this.notesDefault,
    required this.privateNotesDefault,
    required this.termsDefault,
    required this.footerDefault,
    required this.localization,
    required this.taxes,
    required this.createdAt,
    required this.updatedAt,
    this.documentPageOrientation = 'portrait',
    this.documentPageSize = 'Letter',
    this.documentFontSize = 18,
    this.documentLogoSizeMode = 'percent',
    this.documentLogoSizeValue = 24,
    this.documentPrimaryFont = 'Arimo',
    this.documentSecondaryFont = 'Arimo',
    this.documentEmptyColumnsMode = 'show',
    this.documentShowPaidStamp = true,
    this.documentShowShippingAddress = false,
    this.documentEmbedAttachments = false,
    this.documentShowPageNumber = false,
  });

  final String id;
  final String logoUrl;
  final String legalName;
  final String tradeName;

  /// Federal EIN (XX-XXXXXXX). Optional for sole proprietors.
  final String taxId;
  final String address;
  final String street;
  final String apartmentSuite;
  final String city;
  final String stateProvince;
  final String postalCode;
  final String country;
  final String phone;
  final String email;
  final String website;

  /// State sales tax permit / seller's permit number.
  final String salesTaxPermit;

  /// 1 = January.
  final int fiscalYearStartMonth;
  final AccountingBasis accountingBasis;
  final PaymentTerms defaultPaymentTerms;

  /// Printed on invoices: ACH details, "Make checks payable to", Zelle, etc.
  final String paymentInstructions;
  final String estimatePrefix;
  final String invoicePrefix;

  /// Monthly late fee (%), only if agreed in the terms and within state
  /// usury limits. 0 disables it.
  final double lateFeePercent;
  final int estimateValidDays;
  final String primaryColor;
  final String secondaryColor;
  final String backgroundColor;
  final String neutralColor;
  final String selectedTheme;
  final String notesDefault;
  final String privateNotesDefault;
  final String termsDefault;
  final String footerDefault;
  final LocalizationSettings localization;
  final TaxSettings taxes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String documentPageOrientation;
  final String documentPageSize;
  final int documentFontSize;
  final String documentLogoSizeMode;
  final double documentLogoSizeValue;
  final String documentPrimaryFont;
  final String documentSecondaryFont;
  final String documentEmptyColumnsMode;
  final bool documentShowPaidStamp;
  final bool documentShowShippingAddress;
  final bool documentEmbedAttachments;
  final bool documentShowPageNumber;

  PostalAddress get postalAddress => PostalAddress(
    street: street,
    apartmentSuite: apartmentSuite,
    city: city,
    state: stateProvince,
    postalCode: postalCode,
    country: country,
  );

  String get addressComplete {
    final full = postalAddress;
    return full.isEmpty ? address.trim() : full.singleLine;
  }

  String get displayName =>
      tradeName.trim().isNotEmpty ? tradeName.trim() : legalName.trim();

  CompanyProfile copyWith({
    String? logoUrl,
    String? legalName,
    String? tradeName,
    String? taxId,
    String? address,
    String? street,
    String? apartmentSuite,
    String? city,
    String? stateProvince,
    String? postalCode,
    String? country,
    String? phone,
    String? email,
    String? website,
    String? salesTaxPermit,
    int? fiscalYearStartMonth,
    AccountingBasis? accountingBasis,
    PaymentTerms? defaultPaymentTerms,
    String? paymentInstructions,
    String? estimatePrefix,
    String? invoicePrefix,
    double? lateFeePercent,
    int? estimateValidDays,
    String? primaryColor,
    String? secondaryColor,
    String? backgroundColor,
    String? neutralColor,
    String? selectedTheme,
    String? notesDefault,
    String? privateNotesDefault,
    String? termsDefault,
    String? footerDefault,
    LocalizationSettings? localization,
    TaxSettings? taxes,
    DateTime? updatedAt,
    String? documentPageOrientation,
    String? documentPageSize,
    int? documentFontSize,
    String? documentLogoSizeMode,
    double? documentLogoSizeValue,
    String? documentPrimaryFont,
    String? documentSecondaryFont,
    String? documentEmptyColumnsMode,
    bool? documentShowPaidStamp,
    bool? documentShowShippingAddress,
    bool? documentEmbedAttachments,
    bool? documentShowPageNumber,
  }) {
    return CompanyProfile(
      id: id,
      logoUrl: logoUrl ?? this.logoUrl,
      legalName: legalName ?? this.legalName,
      tradeName: tradeName ?? this.tradeName,
      taxId: taxId ?? this.taxId,
      address: address ?? this.address,
      street: street ?? this.street,
      apartmentSuite: apartmentSuite ?? this.apartmentSuite,
      city: city ?? this.city,
      stateProvince: stateProvince ?? this.stateProvince,
      postalCode: postalCode ?? this.postalCode,
      country: country ?? this.country,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      website: website ?? this.website,
      salesTaxPermit: salesTaxPermit ?? this.salesTaxPermit,
      fiscalYearStartMonth: fiscalYearStartMonth ?? this.fiscalYearStartMonth,
      accountingBasis: accountingBasis ?? this.accountingBasis,
      defaultPaymentTerms: defaultPaymentTerms ?? this.defaultPaymentTerms,
      paymentInstructions: paymentInstructions ?? this.paymentInstructions,
      estimatePrefix: estimatePrefix ?? this.estimatePrefix,
      invoicePrefix: invoicePrefix ?? this.invoicePrefix,
      lateFeePercent: lateFeePercent ?? this.lateFeePercent,
      estimateValidDays: estimateValidDays ?? this.estimateValidDays,
      primaryColor: primaryColor ?? this.primaryColor,
      secondaryColor: secondaryColor ?? this.secondaryColor,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      neutralColor: neutralColor ?? this.neutralColor,
      selectedTheme: selectedTheme ?? this.selectedTheme,
      notesDefault: notesDefault ?? this.notesDefault,
      privateNotesDefault: privateNotesDefault ?? this.privateNotesDefault,
      termsDefault: termsDefault ?? this.termsDefault,
      footerDefault: footerDefault ?? this.footerDefault,
      localization: localization ?? this.localization,
      taxes: taxes ?? this.taxes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      documentPageOrientation:
          documentPageOrientation ?? this.documentPageOrientation,
      documentPageSize: documentPageSize ?? this.documentPageSize,
      documentFontSize: documentFontSize ?? this.documentFontSize,
      documentLogoSizeMode: documentLogoSizeMode ?? this.documentLogoSizeMode,
      documentLogoSizeValue:
          documentLogoSizeValue ?? this.documentLogoSizeValue,
      documentPrimaryFont: documentPrimaryFont ?? this.documentPrimaryFont,
      documentSecondaryFont:
          documentSecondaryFont ?? this.documentSecondaryFont,
      documentEmptyColumnsMode:
          documentEmptyColumnsMode ?? this.documentEmptyColumnsMode,
      documentShowPaidStamp:
          documentShowPaidStamp ?? this.documentShowPaidStamp,
      documentShowShippingAddress:
          documentShowShippingAddress ?? this.documentShowShippingAddress,
      documentEmbedAttachments:
          documentEmbedAttachments ?? this.documentEmbedAttachments,
      documentShowPageNumber:
          documentShowPageNumber ?? this.documentShowPageNumber,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'logo_url': logoUrl,
    'legal_name': legalName,
    'trade_name': tradeName,
    'ein': taxId,
    'address': address,
    'postal_address': postalAddress.toJson(),
    'phone': phone,
    'email': email,
    'website': website,
    'sales_tax_permit': salesTaxPermit,
    'fiscal_year_start_month': fiscalYearStartMonth,
    'accounting_basis': accountingBasis.key,
    'default_payment_terms': defaultPaymentTerms.key,
    'payment_instructions': paymentInstructions,
    'estimate_prefix': estimatePrefix,
    'invoice_prefix': invoicePrefix,
    'late_fee_percent': lateFeePercent,
    'estimate_valid_days': estimateValidDays,
    'primary_color': primaryColor,
    'secondary_color': secondaryColor,
    'background_color': backgroundColor,
    'neutral_color': neutralColor,
    'selected_theme': selectedTheme,
    'notes_default': notesDefault,
    'private_notes_default': privateNotesDefault,
    'terms_default': termsDefault,
    'footer_default': footerDefault,
    'localization': localization.toJson(),
    'taxes': taxes.toJson(),
    'document_design': {
      'page_orientation': documentPageOrientation,
      'page_size': documentPageSize,
      'font_size': documentFontSize,
      'logo_size_mode': documentLogoSizeMode,
      'logo_size_value': documentLogoSizeValue,
      'primary_font': documentPrimaryFont,
      'secondary_font': documentSecondaryFont,
      'empty_columns_mode': documentEmptyColumnsMode,
      'show_paid_stamp': documentShowPaidStamp,
      'show_shipping_address': documentShowShippingAddress,
      'embed_attachments': documentEmbedAttachments,
      'show_page_number': documentShowPageNumber,
    },
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory CompanyProfile.fromJson(Map<String, dynamic> j) {
    final addr = PostalAddress.fromJson(
      (j['postal_address'] as Map?)?.cast<String, dynamic>(),
    );
    final design =
        (j['document_design'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    return CompanyProfile(
      id: _s(j['id']),
      logoUrl: _s(j['logo_url']),
      legalName: _s(j['legal_name']),
      tradeName: _s(j['trade_name']),
      taxId: _s(j['ein']),
      address: _s(j['address']),
      street: addr.street,
      apartmentSuite: addr.apartmentSuite,
      city: addr.city,
      stateProvince: addr.state,
      postalCode: addr.postalCode,
      country: addr.country,
      phone: _s(j['phone']),
      email: _s(j['email']),
      website: _s(j['website']),
      salesTaxPermit: _s(j['sales_tax_permit']),
      fiscalYearStartMonth: _i(j['fiscal_year_start_month'], 1).clamp(1, 12),
      accountingBasis: enumFromKey(
        AccountingBasis.values,
        j['accounting_basis'],
        AccountingBasis.cash,
      ),
      defaultPaymentTerms: enumFromKey(
        PaymentTerms.values,
        j['default_payment_terms'],
        PaymentTerms.net30,
      ),
      paymentInstructions: _s(j['payment_instructions']),
      estimatePrefix: j['estimate_prefix'] == null
          ? 'EST-'
          : _s(j['estimate_prefix']),
      invoicePrefix: j['invoice_prefix'] == null
          ? 'INV-'
          : _s(j['invoice_prefix']),
      lateFeePercent: _d(j['late_fee_percent']),
      estimateValidDays: _i(j['estimate_valid_days'], 30),
      primaryColor: _s(j['primary_color']).isEmpty
          ? '#3370FF'
          : _s(j['primary_color']),
      secondaryColor: _s(j['secondary_color']).isEmpty
          ? '#111832'
          : _s(j['secondary_color']),
      backgroundColor: _s(j['background_color']).isEmpty
          ? '#F7F9FC'
          : _s(j['background_color']),
      neutralColor: _s(j['neutral_color']).isEmpty
          ? '#1F2937'
          : _s(j['neutral_color']),
      selectedTheme: _s(j['selected_theme']).isEmpty
          ? 'corporate'
          : _s(j['selected_theme']),
      notesDefault: _s(j['notes_default']),
      privateNotesDefault: _s(j['private_notes_default']),
      termsDefault: _s(j['terms_default']),
      footerDefault: _s(j['footer_default']),
      localization: LocalizationSettings.fromJson(
        (j['localization'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      taxes: TaxSettings.fromJson(
        (j['taxes'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      createdAt: _dt(j['created_at']),
      updatedAt: _dt(j['updated_at']),
      documentPageOrientation: _s(design['page_orientation']).isEmpty
          ? 'portrait'
          : _s(design['page_orientation']),
      documentPageSize: _s(design['page_size']).isEmpty
          ? 'Letter'
          : _s(design['page_size']),
      documentFontSize: _i(design['font_size'], 18),
      documentLogoSizeMode: _s(design['logo_size_mode']).isEmpty
          ? 'percent'
          : _s(design['logo_size_mode']),
      documentLogoSizeValue: design['logo_size_value'] == null
          ? 24
          : _d(design['logo_size_value']),
      documentPrimaryFont: _s(design['primary_font']).isEmpty
          ? 'Arimo'
          : _s(design['primary_font']),
      documentSecondaryFont: _s(design['secondary_font']).isEmpty
          ? 'Arimo'
          : _s(design['secondary_font']),
      documentEmptyColumnsMode: _s(design['empty_columns_mode']).isEmpty
          ? 'show'
          : _s(design['empty_columns_mode']),
      documentShowPaidStamp: _b(design['show_paid_stamp'], true),
      documentShowShippingAddress: _b(design['show_shipping_address']),
      documentEmbedAttachments: _b(design['embed_attachments']),
      documentShowPageNumber: _b(design['show_page_number']),
    );
  }
}

class CurrentUser {
  CurrentUser({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.role,
    required this.active,
    required this.darkMode,
    required this.lastAccessAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final UserRole role;
  final bool active;
  final bool darkMode;
  final DateTime lastAccessAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  CurrentUser copyWith({
    String? name,
    String? phone,
    String? email,
    UserRole? role,
    bool? active,
    bool? darkMode,
    DateTime? lastAccessAt,
    DateTime? updatedAt,
  }) {
    return CurrentUser(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      role: role ?? this.role,
      active: active ?? this.active,
      darkMode: darkMode ?? this.darkMode,
      lastAccessAt: lastAccessAt ?? this.lastAccessAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'email': email,
    'role': role.key,
    'active': active,
    'dark_mode': darkMode,
    'last_access_at': lastAccessAt.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory CurrentUser.fromJson(Map<String, dynamic> j) => CurrentUser(
    id: _s(j['id']),
    name: _s(j['name']),
    phone: _s(j['phone']),
    email: _s(j['email']),
    role: enumFromKey(UserRole.values, j['role'], UserRole.admin),
    active: _b(j['active'], true),
    darkMode: _b(j['dark_mode']),
    lastAccessAt: _dt(j['last_access_at']),
    createdAt: _dt(j['created_at']),
    updatedAt: _dt(j['updated_at']),
  );
}

class LocalizationSettings {
  LocalizationSettings({
    required this.currency,
    required this.language,
    required this.timeZone,
    required this.dateFormat,
    required this.currencyFormat,
  });

  final String currency;
  final String language;
  final String timeZone;
  final String dateFormat;
  final String currencyFormat;

  static LocalizationSettings get us => LocalizationSettings(
    currency: 'USD',
    language: 'en-US',
    timeZone: 'America/New_York',
    dateFormat: 'MM/dd/yyyy',
    currencyFormat: 'symbol_before',
  );

  LocalizationSettings copyWith({
    String? currency,
    String? language,
    String? timeZone,
    String? dateFormat,
    String? currencyFormat,
  }) {
    return LocalizationSettings(
      currency: currency ?? this.currency,
      language: language ?? this.language,
      timeZone: timeZone ?? this.timeZone,
      dateFormat: dateFormat ?? this.dateFormat,
      currencyFormat: currencyFormat ?? this.currencyFormat,
    );
  }

  Map<String, dynamic> toJson() => {
    'currency': currency,
    'language': language,
    'time_zone': timeZone,
    'date_format': dateFormat,
    'currency_format': currencyFormat,
  };

  factory LocalizationSettings.fromJson(Map<String, dynamic> j) {
    final d = LocalizationSettings.us;
    String pick(String key, String fallback) =>
        _s(j[key]).isEmpty ? fallback : _s(j[key]);
    return LocalizationSettings(
      currency: pick('currency', d.currency),
      language: pick('language', d.language),
      timeZone: pick('time_zone', d.timeZone),
      dateFormat: pick('date_format', d.dateFormat),
      currencyFormat: pick('currency_format', d.currencyFormat),
    );
  }
}

/// One jurisdiction inside a combined sales tax rate
/// (e.g. Texas state 6.25% + City of Austin 1% + Transit 1%).
class TaxComponent {
  TaxComponent({required this.name, required this.percent});

  final String name;
  final double percent;

  Map<String, dynamic> toJson() => {'name': name, 'percent': percent};

  factory TaxComponent.fromJson(Map<String, dynamic> j) =>
      TaxComponent(name: _s(j['name']), percent: _d(j['percent']));
}

/// Combined sales tax rate for a location, e.g. "Austin, TX — 8.25%".
class CompanyTaxRate {
  CompanyTaxRate({
    required this.id,
    required this.name,
    required this.percent,
    this.state = '',
    this.components = const [],
  });

  final String id;
  final String name;

  /// Combined rate. When [components] is not empty it equals their sum.
  final double percent;

  /// USPS state code of the jurisdiction.
  final String state;
  final List<TaxComponent> components;

  double get effectivePercent => components.isEmpty
      ? percent
      : components.fold<double>(0, (sum, c) => sum + c.percent);

  String get displayLabel {
    final p = effectivePercent;
    final normalized = p
        .toStringAsFixed(p == p.roundToDouble() ? 0 : 3)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
    return '$name ($normalized%)';
  }

  CompanyTaxRate copyWith({
    String? id,
    String? name,
    double? percent,
    String? state,
    List<TaxComponent>? components,
  }) {
    return CompanyTaxRate(
      id: id ?? this.id,
      name: name ?? this.name,
      percent: percent ?? this.percent,
      state: state ?? this.state,
      components: components ?? this.components,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'percent': effectivePercent,
    'state': state,
    'components': components.map((c) => c.toJson()).toList(),
  };

  factory CompanyTaxRate.fromJson(Map<String, dynamic> j) => CompanyTaxRate(
    id: _s(j['id']),
    name: _s(j['name']),
    percent: _d(j['percent']),
    state: _s(j['state']),
    components: _maps(j['components']).map(TaxComponent.fromJson).toList(),
  );
}

class TaxSettings {
  TaxSettings({
    required this.rates,
    required this.defaultRate,
    this.shippingTaxable = false,
    this.nexusStates = const [],
  });

  final List<CompanyTaxRate> rates;

  /// Id of the default rate for new documents.
  final String defaultRate;

  /// Whether shipping/delivery charges are taxable by default.
  final bool shippingTaxable;

  /// States where the business has sales tax nexus (physical or economic).
  final List<String> nexusStates;

  TaxSettings copyWith({
    List<CompanyTaxRate>? rates,
    String? defaultRate,
    bool? shippingTaxable,
    List<String>? nexusStates,
  }) {
    return TaxSettings(
      rates: rates ?? this.rates,
      defaultRate: defaultRate ?? this.defaultRate,
      shippingTaxable: shippingTaxable ?? this.shippingTaxable,
      nexusStates: nexusStates ?? this.nexusStates,
    );
  }

  Map<String, dynamic> toJson() => {
    'rates': rates.map((r) => r.toJson()).toList(),
    'default_rate': defaultRate,
    'shipping_taxable': shippingTaxable,
    'nexus_states': nexusStates,
  };

  factory TaxSettings.fromJson(Map<String, dynamic> j) => TaxSettings(
    rates: _maps(j['rates']).map(CompanyTaxRate.fromJson).toList(),
    defaultRate: _s(j['default_rate']),
    shippingTaxable: _b(j['shipping_taxable']),
    nexusStates: _strings(j['nexus_states']),
  );
}

class WorkspaceStatus {
  WorkspaceStatus({required this.hasCompany, this.companyId});

  final bool hasCompany;
  final String? companyId;
}

class CompanyCatalogItem {
  CompanyCatalogItem({required this.id, required this.tradeName});

  final String id;
  final String tradeName;
}

class CompanyInvitationCode {
  CompanyInvitationCode({required this.companyId, required this.code});

  final String companyId;
  final String code;
}

class InviteUserCandidate {
  InviteUserCandidate({
    required this.id,
    required this.name,
    required this.email,
  });

  final String id;
  final String name;
  final String email;
}

class TeamMemberInvite {
  TeamMemberInvite({
    required this.id,
    required this.companyId,
    required this.companyName,
    required this.invitedById,
    required this.invitedByName,
    required this.invitedEmail,
    required this.createdAt,
  });

  final String id;
  final String companyId;
  final String companyName;
  final String invitedById;
  final String invitedByName;
  final String invitedEmail;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'company_name': companyName,
    'invited_by_id': invitedById,
    'invited_by_name': invitedByName,
    'invited_email': invitedEmail,
    'created_at': createdAt.toIso8601String(),
  };

  factory TeamMemberInvite.fromJson(Map<String, dynamic> j) => TeamMemberInvite(
    id: _s(j['id']),
    companyId: _s(j['company_id']),
    companyName: _s(j['company_name']),
    invitedById: _s(j['invited_by_id']),
    invitedByName: _s(j['invited_by_name']),
    invitedEmail: _s(j['invited_email']),
    createdAt: _dt(j['created_at']),
  );
}

class CompanyMember {
  CompanyMember({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.isPrimary,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String email;
  final UserRole role;
  final bool isPrimary;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'role': role.key,
    'is_primary': isPrimary,
    'created_at': createdAt.toIso8601String(),
  };

  factory CompanyMember.fromJson(Map<String, dynamic> j) => CompanyMember(
    id: _s(j['id']),
    name: _s(j['name']),
    email: _s(j['email']),
    role: enumFromKey(UserRole.values, j['role'], UserRole.user),
    isPrimary: _b(j['is_primary']),
    createdAt: _dt(j['created_at']),
  );
}

class User {
  User({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.role,
    required this.active,
    required this.lastAccessAt,
    required this.companyIds,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final UserRole role;
  final bool active;
  final DateTime lastAccessAt;
  final List<String> companyIds;
  final DateTime createdAt;
  final DateTime updatedAt;
}
