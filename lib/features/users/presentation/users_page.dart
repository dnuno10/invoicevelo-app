import 'dart:async';

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/features/users/application/users_controller.dart';
import 'package:invoicevelo/features/workspace/application/workspace_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class UsersPage extends ConsumerWidget {
  UsersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(usersControllerProvider);
    final currentUser = ref.watch(currentUserControllerProvider).value;
    final invitation = ref.watch(companyInvitationCodeProvider);

    return ListView(
      children: [
        PageHeader(
          title: 'Users',
          subtitle: 'Manage users, roles and company access.',
        ),
        SizedBox(height: 12),
        if (currentUser?.role != UserRole.admin)
          SectionCard(
            title: 'Team invitations',
            child: Text('Only administrators can invite members.'),
          )
        else
          // One lock for the whole team area (code + email invite).
          ProGate(
            feature: ProFeature.team,
            compact: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                invitation.when(
                  loading: () => SizedBox.shrink(),
                  error: (_, __) => SectionCard(
                    title: 'Team invitations',
                    child: Text('Could not generate the invitation code.'),
                  ),
                  data: (code) => SectionCard(
                    title: 'Team invitations',
                    child: Row(
                      children: [
                        Icon(Icons.key_outlined),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            code.code,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: code.code),
                            );
                            if (!context.mounted) return;
                            ToastHelper.showSuccess(
                              context,
                              'Invitation code copied.',
                            );
                          },
                          icon: Icon(Icons.copy_rounded, size: 16),
                          label: Text('Copy'),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 12),
                InviteMemberByEmailCard(enabled: true),
              ],
            ),
          ),
        if (currentUser?.role != UserRole.admin) ...[
          SizedBox(height: 12),
          ProGate(
            feature: ProFeature.team,
            compact: true,
            child: InviteMemberByEmailCard(enabled: false),
          ),
        ],
        SizedBox(height: 8),
        Text(
          'Pro includes you plus ${PlanLimits.proTeamInvites} teammate — your teammate uses Pro too.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        SizedBox(height: 12),
        users.when(
          loading: LoadingSkeleton.new,
          error: (_, __) => ErrorStateWidget(
            message: 'Could not load users.',
            onRetry: () => ref.invalidate(usersControllerProvider),
          ),
          data: (rows) => AppDataTable(
            columns: [
              DataColumn(label: Text(trText('Name'))),
              DataColumn(label: Text(trText('Email'))),
              DataColumn(label: Text(trText('Role'))),
              DataColumn(label: Text(trText('Principal'))),
            ],
            rows: rows
                .map(
                  (u) => DataRow(
                    cells: [
                      DataCell(
                        Text(u.name.trim().isNotEmpty ? u.name : u.email),
                      ),
                      DataCell(Text(u.email)),
                      DataCell(
                        _MemberRoleCell(
                          member: u,
                          canEdit:
                              (currentUser?.role == UserRole.admin) &&
                              !u.isPrimary,
                        ),
                      ),
                      DataCell(Text(trText(u.isPrimary ? 'Yes' : 'No'))),
                    ],
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }
}

class _MemberRoleCell extends ConsumerStatefulWidget {
  const _MemberRoleCell({required this.member, required this.canEdit});

  final CompanyMember member;
  final bool canEdit;

  @override
  ConsumerState<_MemberRoleCell> createState() => _MemberRoleCellState();
}

class _MemberRoleCellState extends ConsumerState<_MemberRoleCell> {
  bool _saving = false;

  Future<void> _setRole(UserRole role) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(usersRepositoryProvider)
          .updateMemberRole(userId: widget.member.id, role: role);
      ref.invalidate(usersControllerProvider);
      if (!mounted) return;
      ToastHelper.showSuccess(context, trText('Role updated.'));
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not update the role.'),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.canEdit) {
      return Text(userRoleLabel(widget.member.role));
    }

    return DropdownButtonHideUnderline(
      child: DropdownButton<UserRole>(
        value: widget.member.role,
        onChanged: _saving
            ? null
            : (value) => value == null ? null : unawaited(_setRole(value)),
        items: UserRole.values
            .map(
              (role) => DropdownMenuItem<UserRole>(
                value: role,
                child: Text(userRoleLabel(role)),
              ),
            )
            .toList(growable: false),
      ),
    );
  }
}

class InviteMemberByEmailCard extends ConsumerStatefulWidget {
  const InviteMemberByEmailCard({required this.enabled, super.key});

  final bool enabled;

  @override
  ConsumerState<InviteMemberByEmailCard> createState() =>
      _InviteMemberByEmailCardState();
}

class _InviteMemberByEmailCardState
    extends ConsumerState<InviteMemberByEmailCard> {
  final TextEditingController _emailController = TextEditingController();
  InviteUserCandidate? _candidate;
  bool _searching = false;
  bool _inviting = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) return;
    setState(() {
      _searching = true;
      _candidate = null;
    });
    try {
      final user = await ref
          .read(workspaceRepositoryProvider)
          .findUserCandidateForTeamInvite(email);
      if (!mounted) return;
      setState(() => _candidate = user);
      if (user == null) {
        ToastHelper.show(context, 'No user found for that email.');
      }
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not look up the user.'),
      );
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _invite() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) return;
    setState(() => _inviting = true);
    try {
      await ref.read(workspaceRepositoryProvider).inviteMemberByEmail(email);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        'Invite sent. The user will see it in the bell.',
      );
      ref.invalidate(pendingTeamInvitesProvider);
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not send the invitation.'),
      );
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Invite member by email',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Search by email and send an invite. The recipient will see it in the bell.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
              height: 1.45,
            ),
          ),
          SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final field = TextField(
                controller: _emailController,
                enabled: widget.enabled && !_inviting && !_searching,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: trText('Email'),
                  hintText: 'you@company.com',
                ),
                onSubmitted: (_) => unawaited(_search()),
              );
              final search = OutlinedButton.icon(
                onPressed: widget.enabled && !_searching && !_inviting
                    ? () => unawaited(_search())
                    : null,
                icon: _searching
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.search_rounded, size: 16),
                label: Text(trText('Search')),
              );
              final invite = FilledButton.icon(
                onPressed: widget.enabled && !_inviting && !_searching
                    ? () => unawaited(_invite())
                    : null,
                icon: _inviting
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.white,
                        ),
                      )
                    : Icon(Icons.send_rounded, size: 16),
                label: Text(trText('Invite')),
              );
              if (box.maxWidth >= 520) {
                return Row(
                  children: [
                    Expanded(child: field),
                    SizedBox(width: 10),
                    search,
                    SizedBox(width: 10),
                    invite,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  field,
                  SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: SizedBox(height: 46, child: search)),
                      SizedBox(width: 10),
                      Expanded(child: SizedBox(height: 46, child: invite)),
                    ],
                  ),
                ],
              );
            },
          ),
          if (!widget.enabled) ...[
            SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.lock_outline, color: AppColors.textMuted),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Only available to company administrators.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_candidate != null) ...[
            SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.verified_user_rounded, color: AppColors.primary),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _candidate!.name.trim().isEmpty
                              ? _candidate!.email
                              : _candidate!.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          _candidate!.email,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
