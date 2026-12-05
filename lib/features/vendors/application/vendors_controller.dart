import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

final vendorsRepositoryProvider = Provider<VendorsRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseVendorsRepository(DataBackend.client!)
      : LocalVendorsRepository(ref.watch(localDatabaseProvider));
});

final vendorsSearchProvider = StateProvider<String>((ref) => '');

final vendorsControllerProvider = FutureProvider<List<Vendor>>((ref) async {
  final query = ref.watch(vendorsSearchProvider);
  return ref.watch(vendorsRepositoryProvider).getAll(query: query);
});

final vendorsCatalogControllerProvider = FutureProvider<List<Vendor>>((
  ref,
) async {
  return ref.watch(vendorsRepositoryProvider).getAll();
});
