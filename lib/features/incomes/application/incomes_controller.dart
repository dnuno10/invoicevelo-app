import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final incomesRepositoryProvider = Provider<IncomesRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseIncomesRepository(DataBackend.client!)
      : LocalIncomesRepository(ref.watch(localDatabaseProvider));
});

final incomesControllerProvider = FutureProvider<List<Income>>((ref) async {
  return ref.watch(incomesRepositoryProvider).getAll();
});

final incomeCategoriesControllerProvider = FutureProvider<List<IncomeCategory>>(
  (ref) async {
    return ref.watch(incomesRepositoryProvider).getCategories();
  },
);
