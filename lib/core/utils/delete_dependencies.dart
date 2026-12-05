import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';

class DeleteDependency {
  const DeleteDependency({
    required this.key,
    required this.label,
    required this.count,
  });

  final String key;
  final String label;
  final int count;
}

/// Lists records that reference the entities about to be deleted.
Future<List<DeleteDependency>> fetchDeleteDependencies({
  required String entityType,
  required Iterable<String> ids,
}) async {
  final idSet = ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
  if (idSet.isEmpty) return const <DeleteDependency>[];
  if (DataBackend.usesSupabase) {
    const labels = {
      'documents': 'estimates / invoices',
      'incomes': 'payments / income records',
      'reminders': 'reminders',
      'expenses': 'expenses',
      'materials': 'materials',
    };
    final counts = await supabaseDeleteDependencyCounts(
      entityType: entityType,
      ids: idSet,
    );
    return [
      for (final e in counts.entries)
        if (e.value > 0)
          DeleteDependency(
            key: e.key,
            label: entityType == 'expense' || entityType == 'gasto'
                ? 'linked income records'
                : entityType == 'document' || entityType == 'cotizacion'
                ? (e.key == 'incomes' ? 'payments' : labels[e.key]!)
                : labels[e.key]!,
            count: e.value,
          ),
    ];
  }
  final db = LocalDatabase.instance;

  int count(String table, String column) =>
      db.rows(table).where((r) => idSet.contains(r[column])).length;

  int countLines() => db
      .rows('documents')
      .where(
        (d) => ((d['lines'] as List?) ?? const []).any(
          (l) => l is Map && idSet.contains(l['product_id']),
        ),
      )
      .length;

  final deps = <DeleteDependency>[];
  void add(String key, String label, int n) {
    if (n > 0) deps.add(DeleteDependency(key: key, label: label, count: n));
  }

  switch (entityType) {
    case 'customer':
    case 'cliente':
      add(
        'documents',
        'estimates / invoices',
        count('documents', 'customer_id'),
      );
      add(
        'incomes',
        'payments / income records',
        count('incomes', 'customer_id'),
      );
      add('reminders', 'reminders', count('reminders', 'customer_id'));
    case 'vendor':
    case 'proveedor':
      add('expenses', 'expenses', count('expenses', 'vendor_id'));
      add('materials', 'materials', count('materials', 'vendor_id'));
    case 'product':
    case 'producto':
      add('documents', 'estimates / invoices', countLines());
    case 'document':
    case 'cotizacion':
      add('incomes', 'payments', count('incomes', 'document_id'));
      add('reminders', 'reminders', count('reminders', 'document_id'));
    case 'expense':
    case 'gasto':
      add(
        'incomes',
        'linked income records',
        count('incomes', 'source_expense_id'),
      );
    default:
      break;
  }
  return deps;
}

String buildDeleteDependencyMessage(List<DeleteDependency> dependencies) {
  if (dependencies.isEmpty) return '';
  final lines = dependencies
      .map((item) => '- ${item.count} ${item.label}')
      .join('\n');
  return [
    'This will also remove the reference in:',
    lines,
    '',
    'Related records will not be deleted.',
  ].join('\n');
}
