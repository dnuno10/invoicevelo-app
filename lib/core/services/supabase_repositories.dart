import 'dart:convert';
import 'dart:typed_data';

import 'package:invoicevelo/core/plans/plan.dart';
import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/utils/uuid.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/models/upsert_payloads.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// =============================================================================
// Supabase implementations of the repository contracts (supabase/schema.sql).
//
// * Every query is scoped to the active company (RLS also isolates tenants;
//   the explicit filter keeps users with several companies on the right one).
// * Business rules live in the database (numbering, totals, sales tax,
//   payments, locking, plan limits); these classes map models ⇄ rows.
// * `date` columns are sent as YYYY-MM-DD; `timestamptz` columns in UTC and
//   read back in local time.
// =============================================================================

/// Active company of the signed-in user, cached until the session changes.
abstract final class SupabaseSession {
  static String? _userId;
  static String? _companyId;

  static void reset() {
    _userId = null;
    _companyId = null;
  }

  static String userId(SupabaseClient c) {
    final id = c.auth.currentUser?.id;
    if (id == null) throw StateError('Your session expired. Sign in again.');
    return id;
  }

  /// Null when the user has no company yet.
  static Future<String?> tryCompanyId(SupabaseClient c) async {
    final uid = userId(c);
    if (_userId == uid && _companyId != null) return _companyId;
    final rows = await c.rpc('get_workspace_status') as List;
    final row = rows.isEmpty ? null : rows.first as Map;
    final id = row?['company_id']?.toString();
    if (id == null || id.isEmpty) return null;
    _userId = uid;
    _companyId = id;
    return id;
  }

  static Future<String> companyId(SupabaseClient c) async {
    final id = await tryCompanyId(c);
    if (id == null) throw StateError('No company has been set up yet.');
    return id;
  }
}

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

String _two(int n) => n.toString().padLeft(2, '0');

/// `date` column value.
String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

String? _dayOrNull(DateTime? d) => d == null ? null : _day(d);

/// `timestamptz` column value.
String _ts(DateTime d) => d.toUtc().toIso8601String();

String? _tsOrNull(DateTime? d) => d == null ? null : _ts(d);

double _num(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

const _timestampKeys = {
  'created_at',
  'updated_at',
  'sent_at',
  'voided_at',
  'last_access_at',
  'responded_at',
};

/// Row → model JSON: timestamps in local time.
Map<String, dynamic> _row(Map row, [Set<String> extraTimestamps = const {}]) {
  final out = Map<String, dynamic>.from(row);
  for (final key in {..._timestampKeys, ...extraTimestamps}) {
    final value = out[key];
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) out[key] = parsed.toLocal().toIso8601String();
    }
  }
  return out;
}

/// Model JSON → row: drops server-managed keys and turns empty ids into null.
Map<String, dynamic> _payload(
  Map<String, dynamic> json, {
  Iterable<String> drop = const [],
  Iterable<String> nullIfEmpty = const [],
}) {
  final out = Map<String, dynamic>.from(json)
    ..remove('created_at')
    ..remove('updated_at');
  for (final key in drop) {
    out.remove(key);
  }
  // Optional references: empty or local-only ids (not UUIDs) become null.
  for (final key in nullIfEmpty) {
    final value = out[key];
    if (value == null || !_isUuid(value.toString())) out[key] = null;
  }
  // Forms create records with local ids such as `ing-…` or `gas-…`. Postgres
  // ids are UUIDs, so anything else is a new row: let the database assign it.
  final id = out['id'];
  if (id == null || !_isUuid(id.toString())) out.remove('id');
  return out;
}

final _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

bool _isUuid(String value) => _uuidPattern.hasMatch(value.trim());

bool _matches(String query, Iterable<String?> fields) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return fields.any((f) => (f ?? '').toLowerCase().contains(q));
}

/// Runs a database call and turns Postgres errors into messages for people.
/// Plan limits become [PlanLimitException] so the upgrade prompt opens.
Future<T> _run<T>(
  Future<T> Function() body, {
  String? foreignKeyMessage,
}) async {
  try {
    return await body();
  } on PostgrestException catch (e) {
    throw _friendlyError(e, foreignKeyMessage: foreignKeyMessage);
  } on StorageException catch (e) {
    throw StateError('The image could not be uploaded: ${e.message}');
  }
}

Object _friendlyError(PostgrestException e, {String? foreignKeyMessage}) {
  final message = e.message;
  final plan = PlanLimitException.tryParse(message);
  if (plan != null) {
    final clean = PlanLimitException.cleanMessage(message);
    return PlanLimitException(plan.feature, clean.isEmpty ? null : clean);
  }
  switch (e.code) {
    case '23505':
      if (message.contains('documents_number_idx')) {
        return StateError('That number is already in use. Choose another one.');
      }
      if (message.contains('products_sku_idx')) {
        return StateError('Another product already uses that SKU.');
      }
      if (message.contains('categories_name_idx')) {
        return StateError('A category with that name already exists.');
      }
      return StateError('A record with those values already exists.');
    case '23503':
      return StateError(
        foreignKeyMessage ??
            'Other records still use this one, so it cannot be removed.',
      );
    case '23514':
      return StateError(_checkMessage(message));
    case '42501':
      return StateError(
        message.contains('row-level security')
            ? 'You do not have permission to do this.'
            : message,
      );
    case 'PGRST301':
    case 'PGRST303':
      return StateError('Your session expired. Sign in again.');
  }
  return StateError(message);
}

String _checkMessage(String message) {
  if (message.contains('ein')) {
    return 'Enter the EIN as 12-3456789.';
  }
  if (message.contains('tax_id')) {
    return 'Enter the customer EIN as 12-3456789.';
  }
  if (message.contains('email')) return 'Enter a valid email address.';
  if (message.contains('documents_dates_chk')) {
    return 'The due date cannot be before the issue date.';
  }
  if (message.contains('amount')) return 'The amount must be greater than 0.';
  if (message.contains('quantity_to')) {
    return 'Each price tier must end after it starts.';
  }
  return 'Some values are not valid. Review the form and try again.';
}

/// Next `PREFIX-0001` style code for customers/vendors.
Future<String> _nextCode(
  SupabaseClient c,
  String table,
  String companyId,
  String prefix,
) async {
  final rows = await c
      .from(table)
      .select('number')
      .eq('company_id', companyId)
      .like('number', '$prefix%');
  var max = 0;
  for (final r in rows) {
    final n = int.tryParse('${r['number']}'.substring(prefix.length));
    if (n != null && n > max) max = n;
  }
  return '$prefix${(max + 1).toString().padLeft(4, '0')}';
}

/// Uploads a `data:` URL picked in the browser to Storage and returns its
/// public URL. Other values (already a URL, or empty) are returned as is.
Future<String> _storeImage(
  SupabaseClient c, {
  required String bucket,
  required String companyId,
  required String name,
  required String url,
}) async {
  if (!url.startsWith('data:')) return url;
  final comma = url.indexOf(',');
  if (comma < 0) return '';
  final header = url.substring(5, comma); // image/png;base64
  final mime = header.split(';').first;
  final Uint8List bytes = header.contains('base64')
      ? base64Decode(url.substring(comma + 1))
      : Uint8List.fromList(
          utf8.encode(Uri.decodeComponent(url.substring(comma + 1))),
        );
  final ext = switch (mime) {
    'image/jpeg' => 'jpg',
    'image/webp' => 'webp',
    'image/svg+xml' => 'svg',
    _ => 'png',
  };
  final path = '$companyId/$name.$ext';
  await c.storage
      .from(bucket)
      .uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: mime, upsert: true),
      );
  final public = c.storage.from(bucket).getPublicUrl(path);
  return '$public?v=${DateTime.now().millisecondsSinceEpoch}';
}

// -----------------------------------------------------------------------------
// Customers & vendors
// -----------------------------------------------------------------------------

class SupabaseCustomersRepository implements CustomersRepository {
  SupabaseCustomersRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<List<Customer>> getAll({String query = ''}) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c.from('customers').select().eq('company_id', cid);
    return rows
        .map((r) => Customer.fromJson(_row(r)))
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
  });

  @override
  Future<void> upsert(Customer customer) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final payload = _payload(customer.toJson())
      ..['company_id'] = cid
      ..['exemption_expires_on'] = _dayOrNull(customer.exemptionExpiresOn);
    final id = customer.id.trim();
    final existing = id.isEmpty
        ? null
        : await _c
              .from('customers')
              .select('number')
              .eq('id', id)
              .maybeSingle();
    if (customer.number.trim().isEmpty) {
      final stored = '${existing?['number'] ?? ''}';
      payload['number'] = stored.isNotEmpty
          ? stored
          : await _nextCode(_c, 'customers', cid, 'C-');
    }
    if (existing == null) {
      await _c.from('customers').insert(payload);
    } else {
      await _c.from('customers').update(payload).eq('id', id);
    }
  });

  @override
  Future<void> toggle(String id) => _run(() async {
    final row = await _c
        .from('customers')
        .select('active')
        .eq('id', id)
        .maybeSingle();
    if (row == null) return;
    await _c
        .from('customers')
        .update({'active': row['active'] != true})
        .eq('id', id);
  });

  @override
  Future<void> delete(String id) => _run(
    () async {
      final issued = await _c
          .from('documents')
          .select('id')
          .eq('customer_id', id)
          .eq('kind', DocumentKind.invoice.key)
          .neq('status', DocumentStatus.draft.key)
          .limit(1);
      if (issued.isNotEmpty) {
        throw StateError(
          'This customer has issued invoices. Deactivate the customer instead '
          'so invoice records stay intact.',
        );
      }
      await _c.from('customers').delete().eq('id', id);
    },
    foreignKeyMessage:
        'This customer has estimates or draft invoices. Delete those first, '
        'or deactivate the customer instead.',
  );
}

class SupabaseVendorsRepository implements VendorsRepository {
  SupabaseVendorsRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<List<Vendor>> getAll({String query = ''}) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c.from('vendors').select().eq('company_id', cid);
    return rows
        .map((r) => Vendor.fromJson(_row(r)))
        .where((v) => _matches(query, [v.name, v.company, v.email, v.number]))
        .toList()
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
  });

  @override
  Future<void> upsert(Vendor vendor) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final payload = _payload(vendor.toJson())
      ..['company_id'] = cid
      ..['tin_last4'] = maskTin(vendor.taxId);
    final id = vendor.id.trim();
    final existing = id.isEmpty
        ? null
        : await _c.from('vendors').select('number').eq('id', id).maybeSingle();
    if (vendor.number.trim().isEmpty) {
      final stored = '${existing?['number'] ?? ''}';
      payload['number'] = stored.isNotEmpty
          ? stored
          : await _nextCode(_c, 'vendors', cid, 'V-');
    }
    if (existing == null) {
      await _c.from('vendors').insert(payload);
    } else {
      await _c.from('vendors').update(payload).eq('id', id);
    }
  });

  @override
  Future<void> toggle(String id) => _run(() async {
    final row = await _c
        .from('vendors')
        .select('active')
        .eq('id', id)
        .maybeSingle();
    if (row == null) return;
    await _c
        .from('vendors')
        .update({'active': row['active'] != true})
        .eq('id', id);
  });

  @override
  Future<void> delete(String id) => _run(() async {
    // Expenses and materials keep their rows (vendor_id → null).
    await _c.from('vendors').delete().eq('id', id);
  });
}

// -----------------------------------------------------------------------------
// Products & materials
// -----------------------------------------------------------------------------

class SupabaseProductsRepository implements ProductsRepository {
  SupabaseProductsRepository(this._c);

  final SupabaseClient _c;

  static const _select = '*, product_components(*), product_price_ranges(*)';

  /// The app calls tiered pricing 'dynamic'; the database 'tiered'.
  static String _toDbMode(String mode) =>
      mode == 'dynamic' || mode == 'tiered' ? 'tiered' : 'fixed';

  static Product _product(Map r) {
    final components =
        ((r['product_components'] as List?) ?? const []).cast<Map>().toList()
          ..sort(
            (a, b) => _num(a['sort_order']).compareTo(_num(b['sort_order'])),
          );
    final ranges =
        ((r['product_price_ranges'] as List?) ?? const []).cast<Map>().toList()
          ..sort(
            (a, b) =>
                _num(a['quantity_from']).compareTo(_num(b['quantity_from'])),
          );
    return Product.fromJson({
      ..._row(r),
      'pricing_mode': r['pricing_mode'] == 'tiered' ? 'dynamic' : 'fixed',
      'components': [
        for (final c in components) {...c, 'order': c['sort_order']},
      ],
      'range_prices': [
        for (final p in ranges) {...p, 'quantity_to': p['quantity_to'] ?? 0},
      ],
    });
  }

  @override
  Future<List<Product>> getAll({String query = ''}) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c
        .from('products')
        .select(_select)
        .eq('company_id', cid);
    return rows
        .map(_product)
        .where(
          (p) =>
              _matches(query, [p.name, p.description, p.sku, p.categoryName]),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  });

  @override
  Future<Product?> getById(String id) => _run(() async {
    final row = await _c
        .from('products')
        .select(_select)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : _product(row);
  });

  @override
  Future<String> upsert(ProductUpsertPayload p) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final givenId = (p.id ?? '').trim();
    final existing = givenId.isEmpty
        ? null
        : await _c
              .from('products')
              .select('id')
              .eq('id', givenId)
              .maybeSingle();
    final id = givenId.isEmpty ? generateUuidV4() : givenId;
    final componentsCost = p.components.fold<double>(
      0,
      (sum, c) => sum + c.quantity * c.unitCost,
    );
    final payload = <String, dynamic>{
      'id': id,
      'company_id': cid,
      'type': p.type.key,
      'name': p.name.trim(),
      'description': p.description,
      'base_price': p.basePrice,
      'cost': p.autoCalculateBaseCost ? componentsCost : p.baseCost,
      'category_name': p.categoryName,
      'unit': p.measureUnit,
      'sku': p.sku.trim(),
      'taxable': p.taxable,
      'pricing_mode': _toDbMode(p.pricingMode),
      'auto_calculate_base_cost': p.autoCalculateBaseCost,
      'default_quantity': p.defaultQuantity ?? 1,
      'max_quantity': p.maxQuantity ?? 0,
      'active': p.active,
    };
    if (p.imageUrl.isNotEmpty) {
      payload['image_url'] = await _storeImage(
        _c,
        bucket: 'product-images',
        companyId: cid,
        name: 'product-$id',
        url: p.imageUrl,
      );
    }
    if (existing == null) {
      await _c.from('products').insert(payload);
    } else {
      await _c.from('products').update(payload).eq('id', id);
    }

    await _c.from('product_components').delete().eq('product_id', id);
    if (p.components.isNotEmpty) {
      await _c.from('product_components').insert([
        for (final c in p.components)
          {
            'product_id': id,
            'type': c.type.isEmpty ? 'material' : c.type,
            'material_id': (c.materialId ?? '').isEmpty ? null : c.materialId,
            'custom_name': c.customName,
            'quantity': c.quantity,
            'consumption_unit': c.consumptionUnit,
            'unit_cost': c.unitCost,
            'sort_order': c.order,
          },
      ]);
    }
    await _c.from('product_price_ranges').delete().eq('product_id', id);
    if (_toDbMode(p.pricingMode) == 'tiered' && p.rangePrices.isNotEmpty) {
      await _c.from('product_price_ranges').insert([
        for (final r in p.rangePrices)
          {
            'product_id': id,
            'quantity_from': r.quantityFrom,
            'quantity_to': r.quantityTo <= 0 || r.quantityTo < r.quantityFrom
                ? null
                : r.quantityTo,
            'price': r.price,
          },
      ]);
    }
    return id;
  });

  @override
  Future<void> updateImage(String id, {required String imageUrl}) =>
      _run(() async {
        final cid = await SupabaseSession.companyId(_c);
        final url = await _storeImage(
          _c,
          bucket: 'product-images',
          companyId: cid,
          name: 'product-$id',
          url: imageUrl,
        );
        await _c.from('products').update({'image_url': url}).eq('id', id);
      });

  @override
  Future<void> delete(String id) => _run(() async {
    // Lines of existing documents keep their text (product_id → null).
    await _c.from('products').delete().eq('id', id);
  });
}

class SupabaseMaterialsRepository implements MaterialsRepository {
  SupabaseMaterialsRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<List<MaterialItem>> getAll({String query = ''}) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    // v_materials adds product_ids (products whose bill of materials uses it).
    final rows = await _c.from('v_materials').select().eq('company_id', cid);
    return rows
        .map((r) => MaterialItem.fromJson(_row(r)))
        .where((m) => _matches(query, [m.name, m.description, m.sku, m.vendor]))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  });

  /// [syncProductIds] is not needed here: the products that use a material
  /// come from the products' bills of materials.
  @override
  Future<void> upsert(MaterialItem material, {bool syncProductIds = false}) =>
      _run(() async {
        final cid = await SupabaseSession.companyId(_c);
        final payload = _payload(
          material.toJson(),
          drop: const ['product_ids'],
          nullIfEmpty: const ['vendor_id'],
        )..['company_id'] = cid;
        if (payload.containsKey('id')) {
          await _c.from('materials').upsert(payload);
        } else {
          await _c.from('materials').insert(payload);
        }
      });

  @override
  Future<void> delete(String id) => _run(() async {
    await _c.from('materials').delete().eq('id', id);
  });
}

// -----------------------------------------------------------------------------
// Estimates & invoices
// -----------------------------------------------------------------------------

class SupabaseDocumentsRepository implements DocumentsRepository {
  SupabaseDocumentsRepository(this._c);

  final SupabaseClient _c;

  static const _select =
      '*, document_lines(*), customer:customers(name, company)';

  static List<Map<String, dynamic>> _lines(Object? raw) {
    final lines = ((raw as List?) ?? const []).cast<Map>().toList()
      ..sort((a, b) => _num(a['sort_order']).compareTo(_num(b['sort_order'])));
    return [
      for (final l in lines) {..._row(l), 'order': l['sort_order']},
    ];
  }

  static SalesDocument _document(Map r) {
    final json = _row(r)
      ..remove('customer')
      ..['lines'] = _lines(r['document_lines']);
    final doc = SalesDocument.fromJson(json);
    if (!doc.isInvoice) {
      return doc.withPayments(paidTotal: 0, balanceTotal: doc.total);
    }
    return doc.withPayments(
      paidTotal: _num(r['paid_total']),
      balanceTotal: doc.isVoid ? 0 : _num(r['balance_due']),
    );
  }

  @override
  Future<List<SalesDocument>> getAll({DocumentKind? kind, String query = ''}) =>
      _run(() async {
        final cid = await SupabaseSession.companyId(_c);
        var request = _c
            .from('documents')
            .select(_select)
            .eq('company_id', cid);
        if (kind != null) request = request.eq('kind', kind.key);
        final rows = await request
            .order('issue_date', ascending: false)
            .order('number', ascending: false);
        final out = <SalesDocument>[];
        for (final r in rows) {
          final customer = (r['customer'] as Map?) ?? const {};
          if (!_matches(query, [
            '${r['number'] ?? ''}',
            '${r['po_number'] ?? ''}',
            '${customer['name'] ?? ''}',
            '${customer['company'] ?? ''}',
          ])) {
            continue;
          }
          out.add(_document(r));
        }
        return out;
      });

  @override
  Future<SalesDocument?> getById(String id) => _run(() async {
    final row = await _c
        .from('documents')
        .select(_select)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : _document(row);
  });

  @override
  Future<List<DocumentLine>> getLines({String? documentId}) => _run(() async {
    final List<Map<String, dynamic>> rows;
    if (documentId == null) {
      final cid = await SupabaseSession.companyId(_c);
      rows = await _c.from('document_lines').select().eq('company_id', cid);
    } else {
      rows = await _c
          .from('document_lines')
          .select()
          .eq('document_id', documentId);
    }
    return _lines(rows).map(DocumentLine.fromJson).toList();
  });

  @override
  Future<String> nextNumber(DocumentKind kind) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final company = await _c
        .from('companies')
        .select('estimate_prefix, invoice_prefix')
        .eq('id', cid)
        .single();
    final prefix = kind == DocumentKind.estimate
        ? '${company['estimate_prefix'] ?? kind.numberPrefix}'
        : '${company['invoice_prefix'] ?? kind.numberPrefix}';
    final rows = await _c
        .from('documents')
        .select('number')
        .eq('company_id', cid)
        .eq('kind', kind.key);
    final used = rows.map((r) => '${r['number']}').toSet();
    var n = 0;
    for (final number in used) {
      if (!number.startsWith(prefix)) continue;
      final seq = int.tryParse(number.substring(prefix.length));
      if (seq != null && seq > n) n = seq;
    }
    String candidate;
    do {
      n++;
      candidate = '$prefix${n.toString().padLeft(4, '0')}';
    } while (used.contains(candidate));
    return candidate;
  });

  @override
  Future<void> updateStatus(String id, DocumentStatus status) => _run(() async {
    final row = await _c
        .from('documents')
        .select('kind, status')
        .eq('id', id)
        .maybeSingle();
    if (row == null) return;
    final isInvoice = row['kind'] == DocumentKind.invoice.key;
    final current = '${row['status']}';
    if (current == DocumentStatus.voided.key) {
      throw StateError('A void invoice cannot change status.');
    }
    if (isInvoice &&
        current != DocumentStatus.draft.key &&
        status == DocumentStatus.draft) {
      throw StateError('An issued invoice cannot go back to draft.');
    }
    // Paid / partially paid come from recorded payments.
    if (isInvoice && status == DocumentStatus.paid) {
      await _c.rpc('mark_invoice_paid', params: {'p_document': id});
      return;
    }
    if (isInvoice && status == DocumentStatus.partiallyPaid) {
      throw StateError('Record a payment to mark the invoice partially paid.');
    }
    await _c.from('documents').update({'status': status.key}).eq('id', id);
  });

  @override
  Future<void> recordPayment({
    required String documentId,
    required double amount,
    required DateTime date,
    required PaymentMethod method,
    String reference = '',
    String notes = '',
  }) => _run(() async {
    final row = await _c
        .from('documents')
        .select('kind, status, balance_due')
        .eq('id', documentId)
        .maybeSingle();
    if (row == null) throw StateError('Invoice not found.');
    if (row['kind'] != DocumentKind.invoice.key) {
      throw StateError('Payments can only be recorded on invoices.');
    }
    if (row['status'] == DocumentStatus.voided.key) {
      throw StateError('Cannot record a payment on a void invoice.');
    }
    if (amount <= 0) throw StateError('Payment amount must be greater than 0.');
    if (amount > _num(row['balance_due']) + 0.005) {
      throw StateError('Payment exceeds the balance due.');
    }
    await _c.rpc(
      'record_payment',
      params: {
        'p_document': documentId,
        'p_amount': amount,
        'p_date': _day(date),
        'p_method': method.key,
        'p_reference': reference,
        'p_notes': notes,
      },
    );
  });

  @override
  Future<void> markPaid(
    String id, {
    PaymentMethod method = PaymentMethod.ach,
    String reference = '',
  }) => _run(() async {
    await _c.rpc(
      'mark_invoice_paid',
      params: {
        'p_document': id,
        'p_method': method.key,
        'p_reference': reference,
      },
    );
  });

  @override
  Future<void> markUnpaid(String id) => _run(() async {
    await _c.rpc('mark_invoice_unpaid', params: {'p_document': id});
  });

  @override
  Future<String> upsert(DocumentUpsertPayload p) => _run(() async {
    // Sales tax exemption on the issue date (as in the local repository).
    final customerRow = await _c
        .from('customers')
        .select()
        .eq('id', p.customerId)
        .maybeSingle();
    final exempt = customerRow == null
        ? false
        : Customer.fromJson(_row(customerRow)).isExemptOn(p.issueDate);

    final productIds = {
      for (final l in p.lines)
        if ((l.productId ?? '').isNotEmpty) l.productId!,
    };
    final images = <String, String>{};
    if (productIds.isNotEmpty) {
      final rows = await _c
          .from('products')
          .select('id, image_url')
          .inFilter('id', productIds.toList());
      for (final r in rows) {
        images['${r['id']}'] = '${r['image_url'] ?? ''}';
      }
    }

    final issue = DateTime(
      p.issueDate.year,
      p.issueDate.month,
      p.issueDate.day,
    );
    final due = p.dueDate.isBefore(issue) ? issue : p.dueDate;
    final id = await _c.rpc(
      'save_document',
      params: {
        'p_id': (p.id ?? '').trim().isEmpty ? null : p.id,
        'p_doc': {
          'kind': p.kind.key,
          'number': p.number.trim(),
          'customer_id': p.customerId,
          'issue_date': _day(issue),
          'due_date': _day(due),
          'payment_terms': p.paymentTerms.key,
          'po_number': p.poNumber,
          'discount_type': p.discountType == 'percent' ? 'percent' : 'amount',
          'discount_value': p.discountValue,
          'partial_deposit': p.partialDeposit,
          'tax_rate_id': p.taxRateId,
          'tax_rate_name': p.taxRateName,
          'tax_percent': p.taxPercent,
          'shipping_amount': p.shippingAmount,
          'shipping_taxable': p.shippingTaxable,
          'tax_exempt': exempt,
          'notes': p.notes,
          'private_notes': p.privateNotes,
          'terms': p.terms,
          'footer': p.footer,
          'status': p.status.key,
          'source_document_id': p.sourceDocumentId,
        },
        'p_lines': [
          for (final l in p.lines)
            {
              'product_id': l.productId ?? '',
              'concept': l.concept,
              'description': l.description,
              'unit_price': l.unitPrice,
              'unit': l.unit,
              'discount': l.discount,
              'quantity': l.quantity,
              'taxable': l.taxable,
              'sort_order': l.order,
              'product_image_url': images[l.productId] ?? '',
            },
        ],
      },
    );
    return '$id';
  });

  @override
  Future<String> convertToInvoice(String estimateId) => _run(() async {
    final id = await _c.rpc(
      'convert_estimate_to_invoice',
      params: {'p_estimate': estimateId},
    );
    return '$id';
  });

  @override
  Future<void> voidDocument(String id, {String reason = ''}) => _run(() async {
    await _c.rpc(
      'void_invoice',
      params: {'p_document': id, 'p_reason': reason},
    );
  });

  /// Deletes the document with its lines and, for invoices, its payments.
  @override
  Future<void> delete(String id) => _run(() async {
    await _c.rpc('delete_document', params: {'p_document': id});
  });
}

// -----------------------------------------------------------------------------
// Money
// -----------------------------------------------------------------------------

class SupabaseIncomesRepository implements IncomesRepository {
  SupabaseIncomesRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<List<Income>> getAll() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c
        .from('incomes')
        .select()
        .eq('company_id', cid)
        .order('date', ascending: false);
    return rows.map((r) => Income.fromJson(_row(r))).toList();
  });

  @override
  Future<List<IncomeCategory>> getCategories() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c
        .from('income_categories')
        .select()
        .eq('company_id', cid)
        .order('name');
    return rows.map((r) => IncomeCategory.fromJson(_row(r))).toList();
  });

  @override
  Future<String> createCategory({
    required String name,
    String description = '',
  }) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final row = await _c
        .from('income_categories')
        .insert({
          'company_id': cid,
          'name': name.trim(),
          'description': description,
        })
        .select('id')
        .single();
    return '${row['id']}';
  });

  @override
  Future<void> updateCategory({
    required String id,
    required String name,
    String description = '',
  }) => _run(() async {
    await _c
        .from('income_categories')
        .update({'name': name.trim(), 'description': description})
        .eq('id', id);
  });

  @override
  Future<void> deleteCategory(String id) => _run(() async {
    await _c.from('income_categories').delete().eq('id', id);
  });

  @override
  Future<void> upsert(Income income) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final payload =
        _payload(
            income.toJson(),
            nullIfEmpty: const [
              'income_category_id',
              'customer_id',
              'document_id',
              'source_expense_id',
            ],
          )
          ..['company_id'] = cid
          ..['amount'] = double.parse(income.amount.toStringAsFixed(2))
          ..['date'] = _day(income.date)
          ..['recurrence_start_date'] = _dayOrNull(income.recurrenceStartDate);
    if (payload.containsKey('id')) {
      await _c.from('incomes').upsert(payload);
    } else {
      await _c.from('incomes').insert(payload);
    }
  });

  @override
  Future<void> delete(String id) => _run(() async {
    await _c.from('incomes').delete().eq('id', id);
  });
}

class SupabaseExpensesRepository implements ExpensesRepository {
  SupabaseExpensesRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<List<Expense>> getAll() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c
        .from('expenses')
        .select()
        .eq('company_id', cid)
        .order('date', ascending: false);
    return rows.map((r) => Expense.fromJson(_row(r))).toList();
  });

  @override
  Future<List<RecurringExpense>> getRecurringItems() async {
    final expenses = await getAll();
    return expenses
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
  Future<List<ExpenseCategory>> getCategories() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c
        .from('expense_categories')
        .select()
        .eq('company_id', cid)
        .order('name');
    return rows.map((r) => ExpenseCategory.fromJson(_row(r))).toList();
  });

  @override
  Future<String> createCategory({
    required String name,
    String description = '',
  }) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final row = await _c
        .from('expense_categories')
        .insert({
          'company_id': cid,
          'name': name.trim(),
          'description': description,
        })
        .select('id')
        .single();
    return '${row['id']}';
  });

  @override
  Future<void> updateCategory({
    required String id,
    required String name,
    String description = '',
  }) => _run(() async {
    await _c
        .from('expense_categories')
        .update({'name': name.trim(), 'description': description})
        .eq('id', id);
  });

  @override
  Future<void> deleteCategory(String id) => _run(() async {
    await _c.from('expense_categories').delete().eq('id', id);
  });

  @override
  Future<void> upsert(Expense expense) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final payload =
        _payload(
            expense.toJson(),
            nullIfEmpty: const ['expense_category_id', 'vendor_id'],
          )
          ..['company_id'] = cid
          ..['amount'] = double.parse(expense.amount.toStringAsFixed(2))
          ..['date'] = _day(expense.date)
          ..['recurrence_start_date'] = _dayOrNull(expense.recurrenceStartDate);
    if (payload.containsKey('id')) {
      await _c.from('expenses').upsert(payload);
    } else {
      await _c.from('expenses').insert(payload);
    }
  });

  @override
  Future<void> delete(String id) => _run(() async {
    await _c.from('incomes').delete().eq('source_expense_id', id);
    await _c.from('expenses').delete().eq('id', id);
  });
}

class SupabaseRemindersRepository implements RemindersRepository {
  SupabaseRemindersRepository(this._c);

  final SupabaseClient _c;

  static const _times = {'date', 'recurrence_start_date', 'end_date'};

  @override
  Future<List<Reminder>> getAll() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c
        .from('reminders')
        .select()
        .eq('company_id', cid)
        .order('date');
    return rows.map((r) => Reminder.fromJson(_row(r, _times))).toList();
  });

  @override
  Future<void> upsert(Reminder reminder) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final payload =
        _payload(
            reminder.toJson(),
            nullIfEmpty: const ['customer_id', 'document_id'],
          )
          ..['company_id'] = cid
          ..['date'] = _ts(reminder.date)
          ..['recurrence_start_date'] = _tsOrNull(reminder.recurrenceStartDate)
          ..['end_date'] = _tsOrNull(reminder.endDate);
    if (payload.containsKey('id')) {
      await _c.from('reminders').upsert(payload);
    } else {
      await _c.from('reminders').insert(payload);
    }
  });

  @override
  Future<void> delete(String id) => _run(() async {
    await _c.from('reminders').delete().eq('id', id);
  });
}

// -----------------------------------------------------------------------------
// Company, user, workspace, team, plan
// -----------------------------------------------------------------------------

class SupabaseSettingsRepository implements SettingsRepository {
  SupabaseSettingsRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<CompanyProfile> getCompany() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final row = await _c.from('companies').select().eq('id', cid).single();
    return CompanyProfile.fromJson(_row(row));
  });

  @override
  Future<void> updateCompany(CompanyProfile company) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final payload = _payload(company.toJson(), drop: const ['id']);
    payload['logo_url'] = await _storeImage(
      _c,
      bucket: 'company-logos',
      companyId: cid,
      name: 'logo',
      url: company.logoUrl,
    );
    await _c.from('companies').update(payload).eq('id', cid);
  });

  @override
  Future<void> updateCompanyData(CompanyProfile company) =>
      updateCompany(company);

  @override
  Future<CurrentUser> getCurrentUser() => _run(() async {
    final uid = SupabaseSession.userId(_c);
    final profile = await _c
        .from('profiles')
        .select()
        .eq('id', uid)
        .maybeSingle();
    final cid = await SupabaseSession.tryCompanyId(_c);
    var role = UserRole.admin.key;
    if (cid != null) {
      final member = await _c
          .from('company_members')
          .select('role')
          .eq('company_id', cid)
          .eq('user_id', uid)
          .maybeSingle();
      role = '${member?['role'] ?? role}';
    }
    final email = _c.auth.currentUser?.email ?? '';
    return CurrentUser.fromJson({
      'id': uid,
      'name': email.split('@').first,
      'email': email,
      ...?(profile == null ? null : _row(profile)),
      'role': role,
    });
  });

  @override
  Future<void> updateCurrentUserThemeMode(bool darkMode) => _run(() async {
    final uid = SupabaseSession.userId(_c);
    await _c.from('profiles').update({'dark_mode': darkMode}).eq('id', uid);
  });

  @override
  Future<void> updateCurrentUserName(String name) => _run(() async {
    final uid = SupabaseSession.userId(_c);
    await _c.from('profiles').update({'name': name.trim()}).eq('id', uid);
  });

  @override
  Future<List<CompanyCatalogItem>> getCompaniesCatalog() => _run(() async {
    final rows = await _c.rpc('list_my_companies') as List;
    return [
      for (final r in rows.cast<Map>())
        CompanyCatalogItem(
          id: '${r['id']}',
          tradeName: '${r['trade_name'] ?? ''}',
        ),
    ];
  });

  @override
  Future<void> deleteCompany() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    await _c.rpc('delete_company', params: {'p_company': cid});
    SupabaseSession.reset();
  });
}

class SupabaseWorkspaceRepository implements WorkspaceRepository {
  SupabaseWorkspaceRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<WorkspaceStatus> getStatus() => _run(() async {
    SupabaseSession.reset();
    final cid = await SupabaseSession.tryCompanyId(_c);
    _c.rpc('touch_last_access').ignore();
    return WorkspaceStatus(hasCompany: cid != null, companyId: cid);
  });

  @override
  Future<void> createInitialCompany({
    required String companyName,
    String logoUrl = '',
    String state = '',
  }) => _run(() async {
    final id =
        '${await _c.rpc('create_company', params: {'p_trade_name': companyName.trim(), 'p_state': state.trim().toUpperCase(), 'p_logo_url': logoUrl.startsWith('data:') ? '' : logoUrl})}';
    SupabaseSession.reset();
    if (logoUrl.startsWith('data:')) {
      try {
        final url = await _storeImage(
          _c,
          bucket: 'company-logos',
          companyId: id,
          name: 'logo',
          url: logoUrl,
        );
        await _c.from('companies').update({'logo_url': url}).eq('id', id);
      } catch (_) {
        // The company exists; the logo can be uploaded again from Settings.
      }
    }
  });

  @override
  Future<void> joinByInvitationCode(String code) => _run(() async {
    await _c.rpc('join_company_by_code', params: {'p_code': code.trim()});
    SupabaseSession.reset();
  });

  @override
  Future<CompanyInvitationCode> getInvitationCode() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows =
        await _c.rpc('get_invitation_code', params: {'p_company': cid}) as List;
    final row = rows.isEmpty ? const {} : rows.first as Map;
    return CompanyInvitationCode(
      companyId: '${row['company_id'] ?? cid}',
      code: '${row['code'] ?? ''}',
    );
  });

  @override
  Future<InviteUserCandidate?> findUserCandidateForTeamInvite(String email) =>
      _run(() async {
        final normalized = email.trim().toLowerCase();
        if (!normalized.contains('@')) return null;
        final rows =
            await _c.rpc(
                  'find_user_for_invite',
                  params: {'p_email': normalized},
                )
                as List;
        if (rows.isNotEmpty) {
          final r = rows.first as Map;
          return InviteUserCandidate(
            id: '${r['id']}',
            name: '${r['name'] ?? ''}',
            email: '${r['email'] ?? normalized}',
          );
        }
        // Not registered yet: they see the invitation after signing up.
        return InviteUserCandidate(
          id: '',
          name: normalized.split('@').first,
          email: normalized,
        );
      });

  @override
  Future<void> inviteMemberByEmail(String email) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    await _c.rpc(
      'invite_member',
      params: {'p_email': email.trim().toLowerCase(), 'p_company': cid},
    );
  });

  @override
  Future<List<TeamMemberInvite>> listMyPendingTeamInvites() => _run(() async {
    final rows = await _c.rpc('list_my_pending_invites') as List;
    return [
      for (final r in rows.cast<Map>()) TeamMemberInvite.fromJson(_row(r)),
    ];
  });

  @override
  Future<void> respondToTeamInvite({
    required String inviteId,
    required bool accept,
  }) => _run(() async {
    await _c.rpc(
      'respond_to_invite',
      params: {'p_invite': inviteId, 'p_accept': accept},
    );
    SupabaseSession.reset();
  });
}

class SupabaseUsersRepository implements UsersRepository {
  SupabaseUsersRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<List<CompanyMember>> getMembers() => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    final rows = await _c
        .from('v_company_members')
        .select()
        .eq('company_id', cid)
        .order('created_at');
    return rows.map((r) => CompanyMember.fromJson(_row(r))).toList();
  });

  @override
  Future<void> updateMemberRole({
    required String userId,
    required UserRole role,
  }) => _run(() async {
    final cid = await SupabaseSession.companyId(_c);
    await _c.rpc(
      'update_member_role',
      params: {'p_user': userId, 'p_role': role.key, 'p_company': cid},
    );
  });
}

class SupabaseSubscriptionRepository implements SubscriptionRepository {
  SupabaseSubscriptionRepository(this._c);

  final SupabaseClient _c;

  @override
  Future<Subscription> get() => _run(() async {
    final cid = await SupabaseSession.tryCompanyId(_c);
    if (cid == null) {
      // No company yet: Pro may already be bought on the plans page. It is
      // kept on the user and moves to the company when it is created.
      final sub = await _ownerBilling();
      PlanStatusCache.isPro = sub.isPro;
      return sub;
    }
    final rows =
        await _c.rpc('get_plan_status', params: {'p_company': cid}) as List;
    if (rows.isEmpty) return const Subscription();
    final r = rows.first as Map;
    final period = '${r['period'] ?? usagePeriodKey(DateTime.now())}';
    final sub = Subscription(
      tier: PlanTier.fromKey(r['plan']),
      trialEndsAt: DateTime.tryParse('${r['trial_ends_at'] ?? ''}')?.toLocal(),
      trialUsed: r['trial_used'] == true,
      proSince: DateTime.tryParse('${r['pro_since'] ?? ''}')?.toLocal(),
      documentsCreated: {
        period: (r['documents_created'] as num?)?.toInt() ?? 0,
      },
    );
    PlanStatusCache.isPro = sub.isPro;
    return sub;
  });

  @override
  bool get trialNeedsCard => true;

  /// The trial now starts in Stripe Checkout; kept for the interface.
  @override
  Future<Subscription> startTrial() async {
    await _run(() async {
      final cid = await SupabaseSession.companyId(_c);
      await _c.rpc('start_pro_trial', params: {'p_company': cid});
    });
    return get();
  }

  @override
  Future<String> checkoutUrl({
    required String returnUrl,
    bool withTrial = true,
  }) => _billingUrl('create-checkout-session', returnUrl, {'trial': withTrial});

  @override
  Future<String> billingPortalUrl({
    required String returnUrl,
    bool cancel = false,
  }) => _billingUrl('create-portal-session', returnUrl, {
    if (cancel) 'flow': 'cancel',
  });

  /// What the user bought before creating a company (owner_billing).
  Future<Subscription> _ownerBilling() async {
    final uid = _c.auth.currentUser?.id;
    if (uid == null) return const Subscription();
    final row = await _c
        .from('owner_billing')
        .select('plan, trial_ends_at, trial_used')
        .eq('user_id', uid)
        .maybeSingle();
    if (row == null) return const Subscription();
    return Subscription(
      tier: PlanTier.fromKey(row['plan']),
      trialEndsAt: DateTime.tryParse(
        '${row['trial_ends_at'] ?? ''}',
      )?.toLocal(),
      trialUsed: row['trial_used'] == true,
    );
  }

  /// Calls a billing Edge Function (see supabase/functions) and returns the
  /// Stripe URL it created. Without a company yet (plans page before setup)
  /// the purchase is kept on the user.
  Future<String> _billingUrl(
    String function,
    String returnUrl, [
    Map<String, Object> extra = const {},
  ]) async {
    final cid = await SupabaseSession.tryCompanyId(_c);
    try {
      final res = await _c.functions.invoke(
        function,
        body: {'company_id': ?cid, 'return_url': returnUrl, ...extra},
      );
      final data = res.data;
      final url = data is Map ? data['url'] : null;
      if (url is String && url.isNotEmpty) return url;
      throw StateError('Could not open billing. Try again.');
    } on FunctionException catch (e) {
      final details = e.details;
      final message = details is Map ? details['error'] : null;
      throw StateError(
        message is String && message.isNotEmpty
            ? message
            : 'Billing is not available right now. Try again in a moment.',
      );
    }
  }

  @override
  Future<Subscription> setTierForTesting(PlanTier tier) async {
    throw StateError(
      'On a real account the plan only changes through billing. Start the '
      'free trial, or run select public.set_company_plan(\'<company id>\', '
      '\'${tier.key}\'); in the Supabase SQL editor.',
    );
  }
}

/// Records that reference the entities about to be deleted (for the delete
/// confirmation dialog).
Future<Map<String, int>> supabaseDeleteDependencyCounts({
  required String entityType,
  required Set<String> ids,
}) async {
  final c = DataBackend.client!;
  final list = ids.toList();

  Future<int> count(String table, String column) async {
    final res = await c
        .from(table)
        .select('id')
        .inFilter(column, list)
        .count(CountOption.exact);
    return res.count;
  }

  Future<int> documentsUsingProducts() async {
    final rows = await c
        .from('document_lines')
        .select('document_id')
        .inFilter('product_id', list);
    return rows.map((r) => r['document_id']).toSet().length;
  }

  return _run(() async {
    switch (entityType) {
      case 'customer':
      case 'cliente':
        return {
          'documents': await count('documents', 'customer_id'),
          'incomes': await count('incomes', 'customer_id'),
          'reminders': await count('reminders', 'customer_id'),
        };
      case 'vendor':
      case 'proveedor':
        return {
          'expenses': await count('expenses', 'vendor_id'),
          'materials': await count('materials', 'vendor_id'),
        };
      case 'product':
      case 'producto':
        return {'documents': await documentsUsingProducts()};
      case 'document':
      case 'cotizacion':
        return {
          'incomes': await count('incomes', 'document_id'),
          'reminders': await count('reminders', 'document_id'),
        };
      case 'expense':
      case 'gasto':
        return {'incomes': await count('incomes', 'source_expense_id')};
      default:
        return const {};
    }
  });
}

/// Company and document sources for the PDF engine.
abstract final class SupabasePdfSources {
  static Future<CompanyProfile> company() =>
      SupabaseSettingsRepository(DataBackend.client!).getCompany();

  static Future<Customer?> customer(String id) => _run(() async {
    if (id.isEmpty) return null;
    final row = await DataBackend.client!
        .from('customers')
        .select()
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : Customer.fromJson(_row(row));
  });

  static Future<List<DocumentLine>?> lines(String documentId) => _run(() async {
    if (documentId.isEmpty) return null;
    final rows = await DataBackend.client!
        .from('document_lines')
        .select()
        .eq('document_id', documentId);
    if (rows.isEmpty) return null;
    return SupabaseDocumentsRepository._lines(
      rows,
    ).map(DocumentLine.fromJson).toList();
  });
}
