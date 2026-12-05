import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

final materialsRepositoryProvider = Provider<MaterialsRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseMaterialsRepository(DataBackend.client!)
      : LocalMaterialsRepository(ref.watch(localDatabaseProvider));
});

final materialsSearchProvider = StateProvider<String>((ref) => '');

final materialsControllerProvider = FutureProvider<List<MaterialItem>>((
  ref,
) async {
  return ref
      .watch(materialsRepositoryProvider)
      .getAll(query: ref.watch(materialsSearchProvider));
});
