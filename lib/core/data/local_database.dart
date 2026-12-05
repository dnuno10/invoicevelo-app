import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// In-browser / on-device data store used while the new backend is built.
///
/// Data lives in memory as JSON rows (English snake_case, the same shape the
/// future API will use) and is persisted to `shared_preferences`, so a reload
/// keeps everything. Repositories are the only code that talks to it: swap
/// them for API-backed ones and the UI does not change.
class LocalDatabase {
  LocalDatabase._();

  static final LocalDatabase instance = LocalDatabase._();

  static const _storageKey = 'invoicevelo.local_db.v1';

  static const tables = <String>[
    'customers',
    'vendors',
    'products',
    'materials',
    'documents',
    'incomes',
    'income_categories',
    'expenses',
    'expense_categories',
    'reminders',
    'members',
    'invites',
  ];

  SharedPreferences? _prefs;
  final Map<String, List<Map<String, dynamic>>> _tables = {
    for (final t in tables) t: <Map<String, dynamic>>[],
  };
  Map<String, dynamic> _meta = <String, dynamic>{};
  Timer? _saveTimer;
  bool _initialized = false;

  bool get isInitialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs!.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _meta = (decoded['meta'] as Map?)?.cast<String, dynamic>() ?? {};
        final stored =
            (decoded['tables'] as Map?)?.cast<String, dynamic>() ?? {};
        for (final t in tables) {
          _tables[t] = ((stored[t] as List?) ?? const [])
              .whereType<Map>()
              .map((row) => row.cast<String, dynamic>())
              .toList();
        }
      }
    } catch (_) {
      // Corrupt or unavailable storage: start empty.
    }
    _initialized = true;
  }

  // ---------------------------------------------------------------------------
  // Meta (single values)
  // ---------------------------------------------------------------------------

  T? meta<T>(String key) => _meta[key] as T?;

  void setMeta(String key, Object? value) {
    if (value == null) {
      _meta.remove(key);
    } else {
      _meta[key] = value;
    }
    _scheduleSave();
  }

  Map<String, dynamic>? get company =>
      (_meta['company'] as Map?)?.cast<String, dynamic>();

  set company(Map<String, dynamic>? value) => setMeta('company', value);

  Map<String, dynamic>? get currentUser =>
      (_meta['current_user'] as Map?)?.cast<String, dynamic>();

  set currentUser(Map<String, dynamic>? value) =>
      setMeta('current_user', value);

  String? get sessionEmail => _meta['session_email'] as String?;

  set sessionEmail(String? value) => setMeta('session_email', value);

  // ---------------------------------------------------------------------------
  // Tables
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> rows(String table) =>
      List.unmodifiable(_tables[table]!);

  Map<String, dynamic>? find(String table, String id) {
    for (final row in _tables[table]!) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  void upsert(String table, Map<String, dynamic> row) {
    final list = _tables[table]!;
    final id = row['id'];
    final index = list.indexWhere((r) => r['id'] == id);
    if (index >= 0) {
      list[index] = row;
    } else {
      list.add(row);
    }
    _scheduleSave();
  }

  void delete(String table, String id) {
    _tables[table]!.removeWhere((r) => r['id'] == id);
    _scheduleSave();
  }

  void deleteWhere(String table, bool Function(Map<String, dynamic>) test) {
    _tables[table]!.removeWhere(test);
    _scheduleSave();
  }

  /// Next sequential number for a counter (documents, customers...).
  int nextSequence(String counter) {
    final counters =
        (_meta['counters'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    final next = ((counters[counter] as num?)?.toInt() ?? 0) + 1;
    counters[counter] = next;
    _meta['counters'] = counters;
    _scheduleSave();
    return next;
  }

  /// Raises a counter so it never re-issues a number already used.
  void bumpSequence(String counter, int atLeast) {
    final counters =
        (_meta['counters'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    final current = (counters[counter] as num?)?.toInt() ?? 0;
    if (atLeast > current) {
      counters[counter] = atLeast;
      _meta['counters'] = counters;
      _scheduleSave();
    }
  }

  /// Wipes all business data. [keepPlan] ("Delete company") keeps the plan
  /// and its monthly document counter, so recreating the company does not
  /// reset the Free limit. Switching accounts wipes everything.
  void clearAll({bool keepPlan = false}) {
    for (final t in tables) {
      _tables[t]!.clear();
    }
    final subscription = keepPlan ? _meta['subscription'] : null;
    _meta = <String, dynamic>{
      'session_email': sessionEmail,
      'subscription': ?subscription,
    };
    _scheduleSave();
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 250), saveNow);
  }

  Future<void> saveNow() async {
    _saveTimer?.cancel();
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString(
        _storageKey,
        jsonEncode({'meta': _meta, 'tables': _tables}),
      );
    } catch (_) {
      // Storage quota exceeded (large images): keep working in memory.
    }
  }
}
