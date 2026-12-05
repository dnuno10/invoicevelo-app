import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final remindersRepositoryProvider = Provider<RemindersRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseRemindersRepository(DataBackend.client!)
      : LocalRemindersRepository(ref.watch(localDatabaseProvider));
});

final remindersControllerProvider = FutureProvider<List<Reminder>>((ref) async {
  return ref.watch(remindersRepositoryProvider).getAll();
});
