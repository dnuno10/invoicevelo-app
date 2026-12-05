import 'dart:async';

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/features/workspace/application/workspace_controller.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TeamInvitesDialog extends ConsumerStatefulWidget {
  const TeamInvitesDialog({super.key});

  @override
  ConsumerState<TeamInvitesDialog> createState() => _TeamInvitesDialogState();
}

class _TeamInvitesDialogState extends ConsumerState<TeamInvitesDialog> {
  final Set<String> _busyInviteIds = <String>{};

  Future<void> _respond({
    required TeamMemberInvite invite,
    required bool accept,
  }) async {
    if (_busyInviteIds.contains(invite.id)) return;
    setState(() => _busyInviteIds.add(invite.id));
    try {
      await ref
          .read(workspaceRepositoryProvider)
          .respondToTeamInvite(inviteId: invite.id, accept: accept);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        accept
            ? 'Invite accepted. You can now use: ${invite.companyName}.'
            : 'Invite declined.',
      );
      ref.invalidate(pendingTeamInvitesProvider);
      ref.invalidate(workspaceStatusProvider);
      ref.invalidate(companiesCatalogControllerProvider);
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not respond to the invitation.'),
      );
    } finally {
      if (mounted) {
        setState(() => _busyInviteIds.remove(invite.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final invitesAsync = ref.watch(pendingTeamInvitesProvider);

    return AlertDialog(
      title: Text(trText('Notifications')),
      content: SizedBox(
        width: 520,
        child: invitesAsync.when(
          loading: () => Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              buildActionErrorMessage(error, 'Could not load notifications.'),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          data: (invites) {
            if (invites.isEmpty) {
              return Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      color: AppColors.textMuted,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'No notifications right now.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return ListView.separated(
              shrinkWrap: true,
              itemCount: invites.length,
              separatorBuilder: (_, __) => Divider(height: 18),
              itemBuilder: (context, index) {
                final invite = invites[index];
                final busy = _busyInviteIds.contains(invite.id);

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Icon(
                        Icons.group_add_rounded,
                        size: 22,
                        color: AppColors.primary,
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Invite to ${invite.companyName}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'From ${invite.invitedByName}',
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: busy
                                    ? null
                                    : () => unawaited(
                                        _respond(invite: invite, accept: false),
                                      ),
                                child: busy
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Text(trText('Decline')),
                              ),
                              FilledButton(
                                onPressed: busy
                                    ? null
                                    : () => unawaited(
                                        _respond(invite: invite, accept: true),
                                      ),
                                child: busy
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.white,
                                        ),
                                      )
                                    : Text(trText('OK')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(trText('Close')),
        ),
      ],
    );
  }
}
