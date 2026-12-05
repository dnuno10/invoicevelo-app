import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/core/services/data_backend.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final workspaceRepositoryProvider = Provider<WorkspaceRepository>((ref) {
  ref.watch(sessionEpochProvider);
  return DataBackend.usesSupabase
      ? SupabaseWorkspaceRepository(DataBackend.client!)
      : LocalWorkspaceRepository(ref.watch(localDatabaseProvider));
});

final workspaceStatusProvider = FutureProvider<WorkspaceStatus>((ref) async {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isAuthenticated) {
    return WorkspaceStatus(hasCompany: false);
  }
  return ref.watch(workspaceRepositoryProvider).getStatus();
});

final companyInvitationCodeProvider = FutureProvider<CompanyInvitationCode>((
  ref,
) async {
  return ref.watch(workspaceRepositoryProvider).getInvitationCode();
});

final pendingTeamInvitesProvider = FutureProvider<List<TeamMemberInvite>>((
  ref,
) async {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isAuthenticated) return const <TeamMemberInvite>[];
  return ref.watch(workspaceRepositoryProvider).listMyPendingTeamInvites();
});

final pendingTeamInvitesCountProvider = FutureProvider<int>((ref) async {
  final invites = await ref.watch(pendingTeamInvitesProvider.future);
  return invites.length;
});
