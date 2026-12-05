import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final expensesRepositoryProvider = Provider<ExpensesRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseExpensesRepository(DataBackend.client!)
      : LocalExpensesRepository(ref.watch(localDatabaseProvider));
});

final expensesControllerProvider = FutureProvider<List<Expense>>((ref) async {
  return ref.watch(expensesRepositoryProvider).getAll();
});

final expenseCategoriesControllerProvider =
    FutureProvider<List<ExpenseCategory>>((ref) async {
      return ref.watch(expensesRepositoryProvider).getCategories();
    });

final recurringExpensesControllerProvider =
    FutureProvider<List<RecurringExpense>>((ref) async {
      return ref.watch(expensesRepositoryProvider).getRecurringItems();
    });
