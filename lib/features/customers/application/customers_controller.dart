import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

final customersRepositoryProvider = Provider<CustomersRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseCustomersRepository(DataBackend.client!)
      : LocalCustomersRepository(ref.watch(localDatabaseProvider));
});
final customersSearchProvider = StateProvider<String>((ref) => '');

final customersControllerProvider = FutureProvider<List<Customer>>((ref) async {
  final query = ref.watch(customersSearchProvider);
  return ref.watch(customersRepositoryProvider).getAll(query: query);
});
