import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:invoicevelo/core/plans/plan.dart';
import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';

export 'package:invoicevelo/core/plans/plan.dart';

final subscriptionRepositoryProvider = Provider<SubscriptionRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseSubscriptionRepository(DataBackend.client!)
      : LocalSubscriptionRepository(ref.watch(localDatabaseProvider));
});

/// The company's plan and monthly usage. Invalidate after creating documents
/// or changing the plan.
final subscriptionProvider = FutureProvider<Subscription>((ref) async {
  return ref.watch(subscriptionRepositoryProvider).get();
});

/// Null while loading (avoid flashing locks for Pro users).
final isProProvider = Provider<bool?>((ref) {
  return ref.watch(subscriptionProvider).value?.isPro;
});
