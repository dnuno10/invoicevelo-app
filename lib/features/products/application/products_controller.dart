import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

final productsRepositoryProvider = Provider<ProductsRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseProductsRepository(DataBackend.client!)
      : LocalProductsRepository(ref.watch(localDatabaseProvider));
});
final productsSearchProvider = StateProvider<String>((ref) => '');

final productsControllerProvider = FutureProvider<List<Product>>((ref) async {
  return ref
      .watch(productsRepositoryProvider)
      .getAll(query: ref.watch(productsSearchProvider));
});
