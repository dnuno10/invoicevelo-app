import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final usersRepositoryProvider = Provider<UsersRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseUsersRepository(DataBackend.client!)
      : LocalUsersRepository(ref.watch(localDatabaseProvider));
});

final usersControllerProvider = FutureProvider<List<CompanyMember>>((
  ref,
) async {
  return ref.watch(usersRepositoryProvider).getMembers();
});
