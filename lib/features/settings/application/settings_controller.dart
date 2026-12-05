import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseSettingsRepository(DataBackend.client!)
      : LocalSettingsRepository(ref.watch(localDatabaseProvider));
});

final companyProfileControllerProvider = FutureProvider<CompanyProfile>((
  ref,
) async {
  return ref.watch(settingsRepositoryProvider).getCompany();
});

final currentUserControllerProvider = FutureProvider<CurrentUser>((ref) async {
  return ref.watch(settingsRepositoryProvider).getCurrentUser();
});

final companiesCatalogControllerProvider =
    FutureProvider<List<CompanyCatalogItem>>((ref) async {
      return ref.watch(settingsRepositoryProvider).getCompaniesCatalog();
    });
