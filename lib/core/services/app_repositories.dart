import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/data/seed_data.dart';
import 'package:invoicevelo/core/plans/plan.dart';
import 'package:invoicevelo/core/utils/uuid.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/models/upsert_payloads.dart';
import 'package:invoicevelo/shared/utils/document_totals.dart';

// =============================================================================
// Repository contracts. The UI only talks to these interfaces. Today they are
// implemented over [LocalDatabase]; the new backend only needs to provide
// API-backed implementations of the same interfaces.
// =============================================================================

abstract class CustomersRepository {
  Future<List<Customer>> getAll({String query = ''});
  Future<void> upsert(Customer customer);
  Future<void> toggle(String id);
  Future<void> delete(String id);
}

abstract class VendorsRepository {
  Future<List<Vendor>> getAll({String query = ''});
  Future<void> upsert(Vendor vendor);
  Future<void> toggle(String id);
  Future<void> delete(String id);
}

abstract class ProductsRepository {
  Future<List<Product>> getAll({String query = ''});
  Future<Product?> getById(String id);

  /// Returns the product id.
  Future<String> upsert(ProductUpsertPayload product);
  Future<void> updateImage(String id, {required String imageUrl});
  Future<void> delete(String id);
}

abstract class MaterialsRepository {
  Future<List<MaterialItem>> getAll({String query = ''});
  Future<void> upsert(MaterialItem material, {bool syncProductIds = false});
  Future<void> delete(String id);
}

/// Estimates and invoices.
abstract class DocumentsRepository {
  Future<List<SalesDocument>> getAll({DocumentKind? kind, String query = ''});
  Future<SalesDocument?> getById(String id);
  Future<List<DocumentLine>> getLines({String? documentId});
  Future<String> nextNumber(DocumentKind kind);
  Future<void> updateStatus(String id, DocumentStatus status);

  /// Records a payment for the remaining balance.
  Future<void> markPaid(String id, {PaymentMethod method, String reference});

  /// Removes every payment recorded against the invoice.
  Future<void> markUnpaid(String id);

  /// Records a (partial) payment against an invoice.
  Future<void> recordPayment({
    required String documentId,
    required double amount,
    required DateTime date,
    required PaymentMethod method,
    String reference,
    String notes,
  });

  /// Returns the document id.
  Future<String> upsert(DocumentUpsertPayload document);

  /// Creates an invoice from an estimate and returns the new invoice id.
  Future<String> convertToInvoice(String estimateId);

  /// Voids an issued invoice. It stays on record (audit trail).
  Future<void> voidDocument(String id, {String reason});
  Future<void> delete(String id);
}

abstract class IncomesRepository {
  Future<List<Income>> getAll();
  Future<List<IncomeCategory>> getCategories();
  Future<String> createCategory({required String name, String description});
  Future<void> updateCategory({
    required String id,
    required String name,
    String description,
  });
  Future<void> deleteCategory(String id);
  Future<void> upsert(Income income);
  Future<void> delete(String id);
}

abstract class ExpensesRepository {
  Future<List<Expense>> getAll();
  Future<List<RecurringExpense>> getRecurringItems();
  Future<int> processRecurringItems({DateTime? until});
  Future<List<ExpenseCategory>> getCategories();
  Future<String> createCategory({required String name, String description});
  Future<void> updateCategory({
    required String id,
    required String name,
    String description,
  });
  Future<void> deleteCategory(String id);
  Future<void> upsert(Expense expense);
  Future<void> delete(String id);
}

abstract class RemindersRepository {
  Future<List<Reminder>> getAll();
  Future<void> upsert(Reminder reminder);
  Future<void> delete(String id);
}

abstract class SettingsRepository {
  Future<CompanyProfile> getCompany();
  Future<void> updateCompany(CompanyProfile company);
  Future<void> updateCompanyData(CompanyProfile company);
  Future<CurrentUser> getCurrentUser();
  Future<void> updateCurrentUserThemeMode(bool darkMode);
  Future<void> updateCurrentUserName(String name);
  Future<List<CompanyCatalogItem>> getCompaniesCatalog();
  Future<void> deleteCompany();
}

abstract class WorkspaceRepository {
  Future<WorkspaceStatus> getStatus();
  Future<void> createInitialCompany({
    required String companyName,
    String logoUrl = '',
    String state = '',
  });
  Future<void> joinByInvitationCode(String code);
  Future<CompanyInvitationCode> getInvitationCode();

  Future<InviteUserCandidate?> findUserCandidateForTeamInvite(String email);
  Future<void> inviteMemberByEmail(String email);
  Future<List<TeamMemberInvite>> listMyPendingTeamInvites();
  Future<void> respondToTeamInvite({
    required String inviteId,
    required bool accept,
  });
}

/// The company's plan. Writes to the plan itself are server-only (Stripe
/// webhook); the client only starts Checkout (or the demo trial).
abstract class SubscriptionRepository {
  Future<Subscription> get();

  /// True when the ${PlanLimits.trialDays}-day trial starts in Stripe
  /// Checkout (card first). False in the local demo, which starts it here.
  bool get trialNeedsCard;

  /// Demo only: starts the one-time ${PlanLimits.trialDays}-day Pro trial.
  Future<Subscription> startTrial();

  /// Debug builds only: switch the plan to test both experiences.
  Future<Subscription> setTierForTesting(PlanTier tier);

  /// Stripe Checkout page for Pro; the browser comes back to [returnUrl].
  /// [withTrial] false skips the free trial and charges today.
  Future<String> checkoutUrl({
    required String returnUrl,
    bool withTrial = true,
  });

  /// Stripe billing portal (card, invoices, cancel). [cancel] opens it on
  /// the cancel-subscription step.
  Future<String> billingPortalUrl({
    required String returnUrl,
    bool cancel = false,
  });
}

abstract class UsersRepository {
  Future<List<CompanyMember>> getMembers();
  Future<void> updateMemberRole({
    required String userId,
    required UserRole role,
  });
}

// =============================================================================
// Local implementations
// =============================================================================

bool _matches(String query, Iterable<String?> fields) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return fields.any((f) => (f ?? '').toLowerCase().contains(q));
}

String _padded(String prefix, int n) =>
    '$prefix${n.toString().padLeft(4, '0')}';

class LocalCustomersRepository implements CustomersRepository {
  LocalCustomersRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<Customer>> getAll({String query = ''}) async {
    return _db
        .rows('customers')
        .map(Customer.fromJson)
        .where(
          (c) => _matches(query, [
            c.name,
            c.company,
            c.email,
            c.phone,
            c.number,
            c.taxId,
          ]),
        )
        .toList()
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
  }

  @override
  Future<void> upsert(Customer customer) async {
    final id = customer.id.trim().isEmpty ? generateUuidV4() : customer.id;
    final existing = _db.find('customers', id);
    final number = customer.number.trim().isNotEmpty
        ? customer.number
        : (existing?['number'] as String?) ??
              _padded('C-', _db.nextSequence('customer'));
    _db.upsert('customers', {
      ...customer.toJson(),
      'id': id,
      'number': number,
      'created_at': existing?['created_at'] ?? DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> toggle(String id) async {
    final row = _db.find('customers', id);
    if (row == null) return;
    _db.upsert('customers', {...row, 'active': !(row['active'] == true)});
  }

  @override
  Future<void> delete(String id) async {
    final hasIssuedInvoices = _db
        .rows('documents')
        .any(
          (d) =>
              d['customer_id'] == id &&
              d['kind'] == DocumentKind.invoice.key &&
              d['status'] != DocumentStatus.draft.key,
        );
    if (hasIssuedInvoices) {
      throw StateError(
        'This customer has issued invoices. Deactivate the customer instead '
        'so invoice records stay intact.',
      );
    }
    _db.delete('customers', id);
  }
}

class LocalVendorsRepository implements VendorsRepository {
  LocalVendorsRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<Vendor>> getAll({String query = ''}) async {
    return _db
        .rows('vendors')
        .map(Vendor.fromJson)
        .where((v) => _matches(query, [v.name, v.company, v.email, v.number]))
        .toList()
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
  }

  @override
  Future<void> upsert(Vendor vendor) async {
    final id = vendor.id.trim().isEmpty ? generateUuidV4() : vendor.id;
    final existing = _db.find('vendors', id);
    final number = vendor.number.trim().isNotEmpty
        ? vendor.number
        : (existing?['number'] as String?) ??
              _padded('V-', _db.nextSequence('vendor'));
    _db.upsert('vendors', {
      ...vendor.toJson(),
      'id': id,
      'number': number,
      'created_at': existing?['created_at'] ?? DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> toggle(String id) async {
    final row = _db.find('vendors', id);
    if (row == null) return;
    _db.upsert('vendors', {...row, 'active': !(row['active'] == true)});
  }

  @override
  Future<void> delete(String id) async {
    for (final row in _db.rows('expenses').where((r) => r['vendor_id'] == id)) {
      _db.upsert('expenses', {...row, 'vendor_id': ''});
    }
    _db.delete('vendors', id);
  }
}

class LocalProductsRepository implements ProductsRepository {
  LocalProductsRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<Product>> getAll({String query = ''}) async {
    return _db
        .rows('products')
        .map(Product.fromJson)
        .where(
          (p) =>
              _matches(query, [p.name, p.description, p.sku, p.categoryName]),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<Product?> getById(String id) async {
    final row = _db.find('products', id);
    return row == null ? null : Product.fromJson(row);
  }

  @override
  Future<String> upsert(ProductUpsertPayload p) async {
    final id = (p.id ?? '').trim().isEmpty ? generateUuidV4() : p.id!;
    final existing = _db.find('products', id);
    final now = DateTime.now();
    final componentsCost = p.components.fold<double>(
      0,
      (sum, c) => sum + c.quantity * c.unitCost,
    );
    final product = Product(
      id: id,
      type: p.type,
      name: p.name,
      description: p.description,
      basePrice: p.basePrice,
      cost: p.autoCalculateBaseCost ? componentsCost : p.baseCost,
      categoryId: '',
      categoryName: p.categoryName,
      unit: p.measureUnit,
      sku: p.sku,
      imageUrl: p.imageUrl.isNotEmpty
          ? p.imageUrl
          : (existing?['image_url'] as String? ?? ''),
      taxable: p.taxable,
      pricingMode: p.pricingMode,
      autoCalculateBaseCost: p.autoCalculateBaseCost,
      defaultQuantity: p.defaultQuantity,
      maxQuantity: p.maxQuantity,
      components: p.components,
      rangePrices: p.rangePrices,
      active: p.active,
      createdAt: existing == null
          ? now
          : DateTime.tryParse(existing['created_at'].toString()) ?? now,
      updatedAt: now,
    );
    _db.upsert('products', product.toJson());
    return id;
  }

  @override
  Future<void> updateImage(String id, {required String imageUrl}) async {
    final row = _db.find('products', id);
    if (row == null) return;
    _db.upsert('products', {
      ...row,
      'image_url': imageUrl,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> delete(String id) async {
    _db.delete('products', id);
  }
}

class LocalMaterialsRepository implements MaterialsRepository {
  LocalMaterialsRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<MaterialItem>> getAll({String query = ''}) async {
    return _db
        .rows('materials')
        .map(MaterialItem.fromJson)
        .where((m) => _matches(query, [m.name, m.description, m.sku, m.vendor]))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<void> upsert(
    MaterialItem material, {
    bool syncProductIds = false,
  }) async {
    final id = material.id.trim().isEmpty ? generateUuidV4() : material.id;
    final existing = _db.find('materials', id);
    final productIds = syncProductIds
        ? material.productIds
        : ((existing?['product_ids'] as List?)?.cast<String>() ??
              material.productIds);
    _db.upsert('materials', {
      ...material.toJson(),
      'id': id,
      'product_ids': productIds,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> delete(String id) async {
    _db.delete('materials', id);
  }
}

class LocalDocumentsRepository implements DocumentsRepository {
  LocalDocumentsRepository(this._db);

  final LocalDatabase _db;

  CompanyProfile? get _company {
    final json = _db.company;
    return json == null ? null : CompanyProfile.fromJson(json);
  }

  Map<String, double> _paidByDocument() {
    final paid = <String, double>{};
    for (final row in _db.rows('incomes')) {
      final id = (row['document_id'] ?? '').toString();
      if (id.isEmpty) continue;
      paid[id] = (paid[id] ?? 0) + ((row['amount'] as num?)?.toDouble() ?? 0);
    }
    return paid;
  }

  SalesDocument _hydrate(Map<String, dynamic> row, Map<String, double> paid) {
    final doc = SalesDocument.fromJson(row);
    if (!doc.isInvoice) {
      return doc.withPayments(paidTotal: 0, balanceTotal: doc.total);
    }
    final paidTotal = roundCents(paid[doc.id] ?? 0);
    final balance = doc.isVoid
        ? 0.0
        : roundCents(
            (doc.total - paidTotal).clamp(0, double.infinity).toDouble(),
          );
    return doc.withPayments(paidTotal: paidTotal, balanceTotal: balance);
  }

  /// Keeps invoice status in sync with payments.
  void syncPaymentStatus(String id) {
    final row = _db.find('documents', id);
    if (row == null) return;
    final doc = _hydrate(row, _paidByDocument());
    if (!doc.isInvoice || doc.isVoid || doc.status == DocumentStatus.draft) {
      return;
    }
    DocumentStatus status;
    if (doc.paidTotal <= 0.005) {
      status = doc.status == DocumentStatus.viewed
          ? DocumentStatus.viewed
          : DocumentStatus.sent;
    } else if (doc.balanceTotal <= 0.005) {
      status = DocumentStatus.paid;
    } else {
      status = DocumentStatus.partiallyPaid;
    }
    if (status != doc.status) {
      _db.upsert('documents', {...row, 'status': status.key});
    }
  }

  @override
  Future<List<SalesDocument>> getAll({
    DocumentKind? kind,
    String query = '',
  }) async {
    final paid = _paidByDocument();
    final customers = {
      for (final c in _db.rows('customers')) c['id']: Customer.fromJson(c),
    };
    return _db
        .rows('documents')
        .where((r) => kind == null || r['kind'] == kind.key)
        .map((r) => _hydrate(r, paid))
        .where(
          (d) => _matches(query, [
            d.number,
            d.poNumber,
            customers[d.customerId]?.displayName,
          ]),
        )
        .toList()
      ..sort((a, b) {
        final byDate = b.issueDate.compareTo(a.issueDate);
        return byDate != 0 ? byDate : b.number.compareTo(a.number);
      });
  }

  @override
  Future<SalesDocument?> getById(String id) async {
    final row = _db.find('documents', id);
    return row == null ? null : _hydrate(row, _paidByDocument());
  }

  @override
  Future<List<DocumentLine>> getLines({String? documentId}) async {
    final Iterable<Map<String, dynamic>> rows;
    if (documentId == null) {
      rows = _db.rows('documents');
    } else {
      final row = _db.find('documents', documentId);
      rows = row == null ? const [] : [row];
    }
    return [for (final row in rows) ...SalesDocument.fromJson(row).lines]
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  String _prefixFor(DocumentKind kind) {
    final company = _company;
    if (company == null) return kind.numberPrefix;
    return kind == DocumentKind.estimate
        ? company.estimatePrefix
        : company.invoicePrefix;
  }

  @override
  Future<String> nextNumber(DocumentKind kind) async {
    final prefix = _prefixFor(kind);
    final used = _db
        .rows('documents')
        .where((r) => r['kind'] == kind.key)
        .map((r) => r['number'].toString())
        .toSet();
    var n = (_db.meta<Map>('counters')?[kind.key] as num?)?.toInt() ?? 0;
    String candidate;
    do {
      n++;
      candidate = _padded(prefix, n);
    } while (used.contains(candidate));
    return candidate;
  }

  int? _sequenceOf(String number, String prefix) {
    if (!number.startsWith(prefix)) return null;
    return int.tryParse(number.substring(prefix.length));
  }

  @override
  Future<void> updateStatus(String id, DocumentStatus status) async {
    final row = _db.find('documents', id);
    if (row == null) return;
    final doc = SalesDocument.fromJson(row);
    if (doc.isVoid) {
      throw StateError('A void invoice cannot change status.');
    }
    if (doc.isInvoice &&
        doc.status != DocumentStatus.draft &&
        status == DocumentStatus.draft) {
      throw StateError('An issued invoice cannot go back to draft.');
    }
    _db.upsert('documents', {
      ...row,
      'status': status.key,
      if (status != DocumentStatus.draft && doc.sentAt == null)
        'sent_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    if (doc.isInvoice && status != DocumentStatus.draft) {
      syncPaymentStatus(id);
    }
  }

  String _invoicePaymentCategoryId() {
    bool isPayments(Map<String, dynamic> r) => r['name'] == 'Invoice payments';
    if (!_db.rows('income_categories').any(isPayments)) {
      final now = DateTime.now();
      _db.upsert(
        'income_categories',
        IncomeCategory(
          id: generateUuidV4(),
          name: 'Invoice payments',
          description: '',
          active: true,
          createdAt: now,
          updatedAt: now,
        ).toJson(),
      );
    }
    return _db
        .rows('income_categories')
        .firstWhere(isPayments)['id']
        .toString();
  }

  @override
  Future<void> recordPayment({
    required String documentId,
    required double amount,
    required DateTime date,
    required PaymentMethod method,
    String reference = '',
    String notes = '',
  }) async {
    final row = _db.find('documents', documentId);
    if (row == null) throw StateError('Invoice not found.');
    final doc = _hydrate(row, _paidByDocument());
    if (!doc.isInvoice) {
      throw StateError('Payments can only be recorded on invoices.');
    }
    if (doc.isVoid) {
      throw StateError('Cannot record a payment on a void invoice.');
    }
    if (amount <= 0) throw StateError('Payment amount must be greater than 0.');
    if (amount > doc.balanceTotal + 0.005) {
      throw StateError('Payment exceeds the balance due.');
    }
    if (doc.status == DocumentStatus.draft) {
      _db.upsert('documents', {
        ...row,
        'status': DocumentStatus.sent.key,
        'sent_at': DateTime.now().toIso8601String(),
      });
    }
    final now = DateTime.now();
    _db.upsert(
      'incomes',
      Income(
        id: generateUuidV4(),
        title: 'Payment for ${doc.number}',
        incomeCategoryId: _invoicePaymentCategoryId(),
        customerId: doc.customerId,
        documentId: doc.id,
        amount: roundCents(amount),
        paymentMethod: method,
        date: date,
        reference: reference,
        notes: notes,
        recurring: false,
        recurrence: RecurrenceFrequency.none,
        daysWeek: const [],
        recurrenceStartDate: null,
        iconKey: '',
        createdAt: now,
        updatedAt: now,
      ).toJson(),
    );
    syncPaymentStatus(documentId);
  }

  @override
  Future<void> markPaid(
    String id, {
    PaymentMethod method = PaymentMethod.ach,
    String reference = '',
  }) async {
    final doc = await getById(id);
    if (doc == null || doc.balanceTotal <= 0.005) return;
    await recordPayment(
      documentId: id,
      amount: doc.balanceTotal,
      date: DateTime.now(),
      method: method,
      reference: reference,
    );
  }

  @override
  Future<void> markUnpaid(String id) async {
    _db.deleteWhere('incomes', (r) => r['document_id'] == id);
    syncPaymentStatus(id);
  }

  @override
  Future<String> upsert(DocumentUpsertPayload p) async {
    final existing = p.id == null ? null : _db.find('documents', p.id!);
    final previous = existing == null ? null : SalesDocument.fromJson(existing);
    // Free plan: 5 documents created per month (editing never counts).
    if (existing == null) PlanGuard.assertCanCreateDocument(_db);
    if (previous != null) {
      if (previous.isVoid) throw StateError('A void invoice cannot be edited.');
      if (previous.isInvoice &&
          previous.status != DocumentStatus.draft &&
          previous.number != p.number.trim()) {
        throw StateError('The number of an issued invoice cannot change.');
      }
    }
    final id = existing == null ? generateUuidV4() : p.id!;
    final number = p.number.trim().isEmpty
        ? await nextNumber(p.kind)
        : p.number.trim();
    final duplicate = _db
        .rows('documents')
        .any(
          (r) =>
              r['id'] != id && r['kind'] == p.kind.key && r['number'] == number,
        );
    if (duplicate) {
      throw StateError('${p.kind.label} number $number is already in use.');
    }
    final seq = _sequenceOf(number, _prefixFor(p.kind));
    if (seq != null) _db.bumpSequence(p.kind.key, seq);

    final customerRow = _db.find('customers', p.customerId);
    final customer = customerRow == null
        ? null
        : Customer.fromJson(customerRow);
    final exempt = customer?.isExemptOn(p.issueDate) ?? false;
    final now = DateTime.now();
    final lines = <DocumentLine>[];
    for (final input in p.lines) {
      final product = input.productId == null
          ? null
          : _db.find('products', input.productId!);
      lines.add(
        DocumentLine(
          id: generateUuidV4(),
          documentId: id,
          productId: input.productId ?? '',
          concept: input.concept,
          description: input.description,
          unitPrice: input.unitPrice,
          unit: input.unit,
          discount: input.discount,
          quantity: input.quantity,
          taxable: input.taxable,
          amount: TotalsLine(
            quantity: input.quantity,
            unitPrice: input.unitPrice,
            discountPercent: input.discount,
          ).netAmount,
          order: input.order,
          productImageUrl: (product?['image_url'] ?? '').toString(),
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    final totals = DocumentTotals.compute(
      lines: lines
          .map(
            (l) => TotalsLine(
              quantity: l.quantity,
              unitPrice: l.unitPrice,
              discountPercent: l.discount,
              taxable: l.taxable,
            ),
          )
          .toList(),
      discountType: p.discountType,
      discountValue: p.discountValue,
      taxPercent: p.taxPercent,
      shipping: p.shippingAmount,
      shippingTaxable: p.shippingTaxable,
      taxExempt: exempt,
    );
    final doc = SalesDocument(
      id: id,
      kind: p.kind,
      number: number,
      customerId: p.customerId,
      issueDate: p.issueDate,
      dueDate: p.dueDate,
      paymentTerms: p.paymentTerms,
      poNumber: p.poNumber,
      discountType: p.discountType,
      discountValue: p.discountValue,
      partialDeposit: p.partialDeposit,
      taxRateId: p.taxRateId,
      taxRateName: p.taxRateName,
      taxPercent: p.taxPercent,
      shippingAmount: p.shippingAmount,
      shippingTaxable: p.shippingTaxable,
      taxExempt: exempt,
      subtotal: totals.subtotal,
      discountTotal: totals.discount,
      taxableSubtotal: totals.taxableSubtotal,
      taxTotal: totals.tax,
      total: totals.total,
      notes: p.notes,
      privateNotes: p.privateNotes,
      terms: p.terms,
      footer: p.footer,
      status: p.status,
      userId: (_db.currentUser?['id'] ?? '').toString(),
      companyId: (_db.company?['id'] ?? '').toString(),
      sourceDocumentId: p.sourceDocumentId.isNotEmpty
          ? p.sourceDocumentId
          : previous?.sourceDocumentId ?? '',
      convertedDocumentId: previous?.convertedDocumentId ?? '',
      sentAt:
          previous?.sentAt ?? (p.status != DocumentStatus.draft ? now : null),
      lines: lines,
      createdAt: previous?.createdAt ?? now,
      updatedAt: now,
    );
    _db.upsert('documents', doc.toJson());
    if (existing == null) PlanGuard.recordDocumentCreated(_db);
    if (doc.isInvoice) syncPaymentStatus(id);
    return id;
  }

  @override
  Future<String> convertToInvoice(String estimateId) async {
    final row = _db.find('documents', estimateId);
    if (row == null) throw StateError('Estimate not found.');
    final estimate = SalesDocument.fromJson(row);
    if (!estimate.isEstimate) {
      throw StateError('Only estimates can be converted.');
    }
    if (estimate.convertedDocumentId.isNotEmpty &&
        _db.find('documents', estimate.convertedDocumentId) != null) {
      return estimate.convertedDocumentId;
    }
    final company = _company;
    final customerRow = _db.find('customers', estimate.customerId);
    final terms = customerRow == null
        ? company?.defaultPaymentTerms ?? PaymentTerms.net30
        : Customer.fromJson(customerRow).paymentTerms;
    final now = DateTime.now();
    final issue = DateTime(now.year, now.month, now.day);
    final invoiceId = await upsert(
      DocumentUpsertPayload(
        kind: DocumentKind.invoice,
        customerId: estimate.customerId,
        issueDate: issue,
        dueDate: terms.dueDateFrom(issue),
        paymentTerms: terms,
        partialDeposit: estimate.partialDeposit,
        number: '',
        poNumber: estimate.poNumber,
        discountType: estimate.discountType,
        discountValue: estimate.discountValue,
        taxRateId: estimate.taxRateId,
        taxRateName: estimate.taxRateName,
        taxPercent: estimate.taxPercent,
        shippingAmount: estimate.shippingAmount,
        shippingTaxable: estimate.shippingTaxable,
        notes: estimate.notes,
        privateNotes: estimate.privateNotes,
        terms: estimate.terms,
        footer: estimate.footer,
        status: DocumentStatus.draft,
        sourceDocumentId: estimate.id,
        lines: estimate.lines
            .map(
              (l) => DocumentLineInput(
                productId: l.productId.isEmpty ? null : l.productId,
                concept: l.concept,
                description: l.description,
                unitPrice: l.unitPrice,
                unit: l.unit,
                discount: l.discount,
                quantity: l.quantity,
                taxable: l.taxable,
                amount: l.amount,
                order: l.order,
              ),
            )
            .toList(),
      ),
    );
    _db.upsert('documents', {
      ...?_db.find('documents', estimateId),
      'status': DocumentStatus.converted.key,
      'converted_document_id': invoiceId,
      'updated_at': DateTime.now().toIso8601String(),
    });
    return invoiceId;
  }

  @override
  Future<void> voidDocument(String id, {String reason = ''}) async {
    final row = _db.find('documents', id);
    if (row == null) return;
    final doc = _hydrate(row, _paidByDocument());
    if (doc.paidTotal > 0.005) {
      throw StateError(
        'This invoice has payments. Remove or refund the payments before '
        'voiding it.',
      );
    }
    _db.upsert('documents', {
      ...row,
      'status': DocumentStatus.voided.key,
      'voided_at': DateTime.now().toIso8601String(),
      'void_reason': reason,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> delete(String id) async {
    final row = _db.find('documents', id);
    if (row == null) return;
    for (final r in _db.rows('documents')) {
      if (r['converted_document_id'] == id) {
        _db.upsert('documents', {
          ...r,
          'converted_document_id': '',
          'status': DocumentStatus.accepted.key,
        });
      }
    }
    _db.deleteWhere('incomes', (r) => r['document_id'] == id);
    _db.delete('documents', id);
  }
}

class LocalIncomesRepository implements IncomesRepository {
  LocalIncomesRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<Income>> getAll() async {
    return _db.rows('incomes').map(Income.fromJson).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  @override
  Future<List<IncomeCategory>> getCategories() async {
    if (_db.rows('income_categories').isEmpty) seedCompanyDefaults(_db);
    return _db.rows('income_categories').map(IncomeCategory.fromJson).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Future<String> createCategory({
    required String name,
    String description = '',
  }) async {
    final now = DateTime.now();
    final id = generateUuidV4();
    _db.upsert(
      'income_categories',
      IncomeCategory(
        id: id,
        name: name,
        description: description,
        active: true,
        createdAt: now,
        updatedAt: now,
      ).toJson(),
    );
    return id;
  }

  @override
  Future<void> updateCategory({
    required String id,
    required String name,
    String description = '',
  }) async {
    final row = _db.find('income_categories', id);
    if (row == null) return;
    _db.upsert('income_categories', {
      ...row,
      'name': name,
      'description': description,
    });
  }

  @override
  Future<void> deleteCategory(String id) async {
    for (final row
        in _db.rows('incomes').where((r) => r['income_category_id'] == id)) {
      _db.upsert('incomes', {...row, 'income_category_id': ''});
    }
    _db.delete('income_categories', id);
  }

  @override
  Future<void> upsert(Income income) async {
    final id = income.id.trim().isEmpty ? generateUuidV4() : income.id;
    _db.upsert('incomes', {
      ...income.toJson(),
      'id': id,
      'updated_at': DateTime.now().toIso8601String(),
    });
    if (income.documentId.isNotEmpty) {
      LocalDocumentsRepository(_db).syncPaymentStatus(income.documentId);
    }
  }

  @override
  Future<void> delete(String id) async {
    final row = _db.find('incomes', id);
    _db.delete('incomes', id);
    final documentId = (row?['document_id'] ?? '').toString();
    if (documentId.isNotEmpty) {
      LocalDocumentsRepository(_db).syncPaymentStatus(documentId);
    }
  }
}

class LocalExpensesRepository implements ExpensesRepository {
  LocalExpensesRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<Expense>> getAll() async {
    return _db.rows('expenses').map(Expense.fromJson).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  @override
  Future<List<RecurringExpense>> getRecurringItems() async {
    return _db
        .rows('expenses')
        .map(Expense.fromJson)
        .where((e) => e.recurring)
        .map(
          (e) => RecurringExpense(
            id: e.id,
            expenseCategoryId: e.expenseCategoryId,
            name: e.title,
            amount: e.amount,
            frequency: e.recurrence,
            daysWeek: e.daysWeek,
            startDate: e.recurrenceStartDate ?? e.date,
            endDate: null,
            nextDate: e.date,
            active: true,
            notes: e.notes,
            iconKey: e.iconKey,
            createdAt: e.createdAt,
            updatedAt: e.updatedAt,
          ),
        )
        .toList();
  }

  @override
  Future<int> processRecurringItems({DateTime? until}) async => 0;

  @override
  Future<List<ExpenseCategory>> getCategories() async {
    if (_db.rows('expense_categories').isEmpty) seedCompanyDefaults(_db);
    return _db.rows('expense_categories').map(ExpenseCategory.fromJson).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Future<String> createCategory({
    required String name,
    String description = '',
  }) async {
    final now = DateTime.now();
    final id = generateUuidV4();
    _db.upsert(
      'expense_categories',
      ExpenseCategory(
        id: id,
        name: name,
        description: description,
        active: true,
        createdAt: now,
        updatedAt: now,
      ).toJson(),
    );
    return id;
  }

  @override
  Future<void> updateCategory({
    required String id,
    required String name,
    String description = '',
  }) async {
    final row = _db.find('expense_categories', id);
    if (row == null) return;
    _db.upsert('expense_categories', {
      ...row,
      'name': name,
      'description': description,
    });
  }

  @override
  Future<void> deleteCategory(String id) async {
    for (final row
        in _db.rows('expenses').where((r) => r['expense_category_id'] == id)) {
      _db.upsert('expenses', {...row, 'expense_category_id': ''});
    }
    _db.delete('expense_categories', id);
  }

  @override
  Future<void> upsert(Expense expense) async {
    if (expense.recurring) {
      final stored = expense.id.trim().isEmpty
          ? null
          : _db.find('expenses', expense.id);
      final wasRecurring = stored?['recurring'] == true;
      // Existing recurring expenses stay editable after a downgrade.
      if (!wasRecurring) PlanGuard.require(_db, ProFeature.recurringExpenses);
    }
    final id = expense.id.trim().isEmpty ? generateUuidV4() : expense.id;
    _db.upsert('expenses', {
      ...expense.toJson(),
      'id': id,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> delete(String id) async {
    _db.deleteWhere('incomes', (r) => r['source_expense_id'] == id);
    _db.delete('expenses', id);
  }
}

class LocalRemindersRepository implements RemindersRepository {
  LocalRemindersRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<Reminder>> getAll() async {
    return _db.rows('reminders').map(Reminder.fromJson).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  @override
  Future<void> upsert(Reminder reminder) async {
    final id = reminder.id.trim().isEmpty ? generateUuidV4() : reminder.id;
    _db.upsert('reminders', {...reminder.toJson(), 'id': id});
  }

  @override
  Future<void> delete(String id) async {
    _db.delete('reminders', id);
  }
}

class LocalSettingsRepository implements SettingsRepository {
  LocalSettingsRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<CompanyProfile> getCompany() async {
    final json = _db.company;
    if (json == null) throw StateError('No company has been set up yet.');
    return CompanyProfile.fromJson(json);
  }

  @override
  Future<void> updateCompany(CompanyProfile company) async {
    final stored = _db.company == null
        ? null
        : CompanyProfile.fromJson(_db.company!);
    if (stored != null)
      PlanGuard.assertCompanyUpdateAllowed(_db, stored, company);
    _db.company = company.copyWith(updatedAt: DateTime.now()).toJson();
  }

  @override
  Future<void> updateCompanyData(CompanyProfile company) =>
      updateCompany(company);

  @override
  Future<CurrentUser> getCurrentUser() async {
    final json = _db.currentUser;
    if (json != null) return CurrentUser.fromJson(json);
    final now = DateTime.now();
    final email = _db.sessionEmail ?? '';
    final user = CurrentUser(
      id: generateUuidV4(),
      name: email.contains('@') ? email.split('@').first : 'Owner',
      phone: '',
      email: email,
      role: UserRole.admin,
      active: true,
      darkMode: false,
      lastAccessAt: now,
      createdAt: now,
      updatedAt: now,
    );
    _db.currentUser = user.toJson();
    return user;
  }

  @override
  Future<void> updateCurrentUserThemeMode(bool darkMode) async {
    final user = await getCurrentUser();
    _db.currentUser = user.copyWith(darkMode: darkMode).toJson();
  }

  @override
  Future<void> updateCurrentUserName(String name) async {
    final user = await getCurrentUser();
    _db.currentUser = user.copyWith(name: name).toJson();
  }

  @override
  Future<List<CompanyCatalogItem>> getCompaniesCatalog() async {
    final json = _db.company;
    if (json == null) return const [];
    final company = CompanyProfile.fromJson(json);
    return [CompanyCatalogItem(id: company.id, tradeName: company.displayName)];
  }

  @override
  Future<void> deleteCompany() async {
    _db.clearAll(keepPlan: true);
  }
}

class LocalWorkspaceRepository implements WorkspaceRepository {
  LocalWorkspaceRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<WorkspaceStatus> getStatus() async {
    final company = _db.company;
    return WorkspaceStatus(
      hasCompany: company != null,
      companyId: company?['id']?.toString(),
    );
  }

  @override
  Future<void> createInitialCompany({
    required String companyName,
    String logoUrl = '',
    String state = '',
  }) async {
    _db.company = buildCompanyJson(
      tradeName: companyName,
      logoUrl: logoUrl,
      state: state,
      email: _db.sessionEmail ?? '',
    );
    seedCompanyDefaults(_db);
    final user = await LocalSettingsRepository(_db).getCurrentUser();
    _db.upsert(
      'members',
      CompanyMember(
        id: user.id,
        name: user.name,
        email: user.email,
        role: UserRole.admin,
        isPrimary: true,
        createdAt: DateTime.now(),
      ).toJson(),
    );
  }

  @override
  Future<void> joinByInvitationCode(String code) async {
    throw StateError(
      'Joining a company with a code will be available when the new '
      'backend is connected.',
    );
  }

  @override
  Future<CompanyInvitationCode> getInvitationCode() async {
    final companyId = (_db.company?['id'] ?? '').toString();
    var code = _db.meta<String>('invitation_code');
    if (code == null) {
      code = generateUuidV4().substring(0, 8).toUpperCase();
      _db.setMeta('invitation_code', code);
    }
    return CompanyInvitationCode(companyId: companyId, code: code);
  }

  @override
  Future<InviteUserCandidate?> findUserCandidateForTeamInvite(
    String email,
  ) async {
    final normalized = email.trim().toLowerCase();
    if (!normalized.contains('@')) return null;
    return InviteUserCandidate(
      id: generateUuidV4(),
      name: normalized.split('@').first,
      email: normalized,
    );
  }

  @override
  Future<void> inviteMemberByEmail(String email) async {
    PlanGuard.assertCanInvite(_db);
    final company = _db.company;
    final user = _db.currentUser;
    _db.upsert(
      'invites',
      TeamMemberInvite(
        id: generateUuidV4(),
        companyId: (company?['id'] ?? '').toString(),
        companyName: (company?['trade_name'] ?? '').toString(),
        invitedById: (user?['id'] ?? '').toString(),
        invitedByName: (user?['name'] ?? '').toString(),
        invitedEmail: email.trim().toLowerCase(),
        createdAt: DateTime.now(),
      ).toJson(),
    );
  }

  @override
  Future<List<TeamMemberInvite>> listMyPendingTeamInvites() async {
    final email = (_db.sessionEmail ?? '').toLowerCase();
    return _db
        .rows('invites')
        .map(TeamMemberInvite.fromJson)
        .where((i) => i.invitedEmail == email)
        .toList();
  }

  @override
  Future<void> respondToTeamInvite({
    required String inviteId,
    required bool accept,
  }) async {
    _db.delete('invites', inviteId);
  }
}

class LocalUsersRepository implements UsersRepository {
  LocalUsersRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<List<CompanyMember>> getMembers() async {
    if (_db.rows('members').isEmpty && _db.company != null) {
      final user = await LocalSettingsRepository(_db).getCurrentUser();
      _db.upsert(
        'members',
        CompanyMember(
          id: user.id,
          name: user.name,
          email: user.email,
          role: UserRole.admin,
          isPrimary: true,
          createdAt: DateTime.now(),
        ).toJson(),
      );
    }
    return _db.rows('members').map(CompanyMember.fromJson).toList();
  }

  @override
  Future<void> updateMemberRole({
    required String userId,
    required UserRole role,
  }) async {
    final row = _db.find('members', userId);
    if (row == null) return;
    _db.upsert('members', {...row, 'role': role.key});
  }
}

// =============================================================================
// Plans: enforcement shared by every local repository. Mirrors the checks in
// supabase/schema.sql (`PLAN_LIMIT:<feature>` errors).
// =============================================================================

abstract final class PlanGuard {
  static const _key = 'subscription';

  static Subscription read(LocalDatabase db) =>
      Subscription.fromJson((db.meta<Map>(_key))?.cast<String, dynamic>());

  static void write(LocalDatabase db, Subscription subscription) =>
      db.setMeta(_key, subscription.toJson());

  static bool isPro(LocalDatabase db) => read(db).isPro;

  static void require(LocalDatabase db, ProFeature feature) {
    if (!isPro(db)) throw PlanLimitException(feature);
  }

  static void assertCanCreateDocument(LocalDatabase db) {
    if (!read(db).canCreateDocument) {
      throw PlanLimitException(ProFeature.unlimitedDocuments);
    }
  }

  static void recordDocumentCreated(LocalDatabase db) {
    final sub = read(db);
    final key = usagePeriodKey(DateTime.now());
    final usage = {...sub.documentsCreated};
    usage[key] = (usage[key] ?? 0) + 1;
    write(db, sub.copyWith(documentsCreated: usage));
  }

  /// Members besides the owner plus pending invitations.
  static int teamSeatsUsed(LocalDatabase db) {
    final extraMembers = db
        .rows('members')
        .where((m) => m['is_primary'] != true)
        .length;
    return extraMembers + db.rows('invites').length;
  }

  static void assertCanInvite(LocalDatabase db) {
    require(db, ProFeature.team);
    if (teamSeatsUsed(db) >= PlanLimits.proTeamInvites) {
      throw PlanLimitException(
        ProFeature.team,
        'Pro includes ${PlanLimits.proTeamInvites} teammate. Remove the '
        'current teammate or invitation to invite someone else.',
      );
    }
  }

  /// Free companies keep the default template, colors and fonts, and one
  /// sales tax rate. Values that were already stored stay valid (downgrade).
  static void assertCompanyUpdateAllowed(
    LocalDatabase db,
    CompanyProfile before,
    CompanyProfile after,
  ) {
    if (isPro(db)) return;
    final designChanged =
        before.selectedTheme != after.selectedTheme ||
        before.primaryColor != after.primaryColor ||
        before.secondaryColor != after.secondaryColor ||
        before.backgroundColor != after.backgroundColor ||
        before.neutralColor != after.neutralColor ||
        before.documentPrimaryFont != after.documentPrimaryFont ||
        before.documentSecondaryFont != after.documentSecondaryFont;
    if (designChanged) throw PlanLimitException(ProFeature.documentDesign);
    final maxRates = before.taxes.rates.length > PlanLimits.freeTaxRates
        ? before.taxes.rates.length
        : PlanLimits.freeTaxRates;
    if (after.taxes.rates.length > maxRates) {
      throw PlanLimitException(ProFeature.multipleTaxRates);
    }
  }
}

class LocalSubscriptionRepository implements SubscriptionRepository {
  LocalSubscriptionRepository(this._db);

  final LocalDatabase _db;

  @override
  Future<Subscription> get() async => PlanGuard.read(_db);

  @override
  bool get trialNeedsCard => false;

  @override
  Future<Subscription> startTrial() async {
    final sub = PlanGuard.read(_db);
    if (sub.isPro) return sub;
    if (sub.trialUsed) {
      throw StateError('Your free trial has already been used.');
    }
    final next = sub.copyWith(
      trialUsed: true,
      trialEndsAt: DateTime.now().add(
        const Duration(days: PlanLimits.trialDays),
      ),
    );
    PlanGuard.write(_db, next);
    await _db.saveNow();
    return next;
  }

  @override
  Future<Subscription> setTierForTesting(PlanTier tier) async {
    final sub = PlanGuard.read(_db);
    final next = tier == PlanTier.pro
        ? sub.copyWith(tier: PlanTier.pro, proSince: DateTime.now())
        : sub.copyWith(
            tier: PlanTier.free,
            clearProSince: true,
            clearTrialEndsAt: true,
          );
    PlanGuard.write(_db, next);
    await _db.saveNow();
    return next;
  }

  static const _demoBilling =
      'Billing is not available in the demo. Sign in with your own email to '
      'subscribe.';

  @override
  Future<String> checkoutUrl({
    required String returnUrl,
    bool withTrial = true,
  }) async => throw StateError(_demoBilling);

  @override
  Future<String> billingPortalUrl({
    required String returnUrl,
    bool cancel = false,
  }) async => throw StateError(_demoBilling);
}
