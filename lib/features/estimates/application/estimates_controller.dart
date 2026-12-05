import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';

/// Estimates and invoices share one repository.
final documentsRepositoryProvider = Provider<DocumentsRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseDocumentsRepository(DataBackend.client!)
      : LocalDocumentsRepository(ref.watch(localDatabaseProvider));
});

final estimatesSearchProvider = StateProvider<String>((ref) => '');
final invoicesSearchProvider = StateProvider<String>((ref) => '');

final estimatesControllerProvider = FutureProvider<List<SalesDocument>>((
  ref,
) async {
  return ref
      .watch(documentsRepositoryProvider)
      .getAll(
        kind: DocumentKind.estimate,
        query: ref.watch(estimatesSearchProvider),
      );
});

final invoicesControllerProvider = FutureProvider<List<SalesDocument>>((
  ref,
) async {
  return ref
      .watch(documentsRepositoryProvider)
      .getAll(
        kind: DocumentKind.invoice,
        query: ref.watch(invoicesSearchProvider),
      );
});

/// Every estimate and invoice (dashboard, analytics, reports).
final documentsControllerProvider = FutureProvider<List<SalesDocument>>((
  ref,
) async {
  ref.watch(estimatesControllerProvider);
  ref.watch(invoicesControllerProvider);
  return ref.watch(documentsRepositoryProvider).getAll();
});

final estimateLinesControllerProvider = FutureProvider<List<DocumentLine>>((
  ref,
) async {
  ref.watch(estimatesControllerProvider);
  ref.watch(invoicesControllerProvider);
  return ref.watch(documentsRepositoryProvider).getLines();
});

/// Call after any change to estimates, invoices or payments.
void invalidateDocuments(WidgetRef ref) {
  ref.invalidate(estimatesControllerProvider);
  ref.invalidate(invoicesControllerProvider);
  ref.invalidate(documentsControllerProvider);
  ref.invalidate(estimateLinesControllerProvider);
  // Document usage counts toward the Free monthly limit.
  ref.invalidate(subscriptionProvider);
}
