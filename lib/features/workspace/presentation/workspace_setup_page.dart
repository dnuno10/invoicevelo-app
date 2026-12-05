import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/platform/logo_picker.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/auth/presentation/auth_layout.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/features/workspace/application/workspace_controller.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:invoicevelo/shared/widgets/searchable_dropdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class WorkspaceSetupPage extends ConsumerStatefulWidget {
  WorkspaceSetupPage({super.key});

  @override
  ConsumerState<WorkspaceSetupPage> createState() => _WorkspaceSetupPageState();
}

class _WorkspaceSetupPageState extends ConsumerState<WorkspaceSetupPage> {
  final _companyNameController = TextEditingController();
  final _inviteCodeController = TextEditingController();
  int _tabIndex = 0;
  bool _isSubmitting = false;
  String _logoDataUrl = '';
  String _state = '';

  String? _safeRedirectTo() {
    final raw =
        GoRouterState.of(context).uri.queryParameters['redirect']?.trim() ?? '';
    if (raw.isEmpty) return null;
    var value = raw;
    if (value.startsWith('/#/')) value = value.substring(2);
    if (value.startsWith('#/')) value = value.substring(1);
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (uri.scheme.isNotEmpty || uri.host.isNotEmpty) return null;
    final path = (uri.fragment.startsWith('/') && uri.path == '/')
        ? uri.fragment
        : uri.path;
    if (!path.startsWith('/')) return null;
    if (path == RoutePaths.login || path == RoutePaths.recover) return null;
    return Uri(
      path: path,
      queryParameters: uri.queryParameters.isEmpty ? null : uri.queryParameters,
    ).toString();
  }

  @override
  void dispose() {
    _companyNameController.dispose();
    _inviteCodeController.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    final selected = await pickLogoDataUrl();
    if (!mounted || selected == null || selected.trim().isEmpty) return;
    setState(() => _logoDataUrl = selected);
  }

  Future<void> _refreshWorkspace() async {
    ref.invalidate(workspaceStatusProvider);
    ref.invalidate(companyProfileControllerProvider);
    ref.invalidate(companyInvitationCodeProvider);
    await ref.read(workspaceStatusProvider.future);
  }

  Future<void> _createCompany() async {
    final companyName = _companyNameController.text.trim();
    if (companyName.isEmpty) {
      ToastHelper.showWarning(context, 'Enter the company name.');
      return;
    }
    if (_state.isEmpty) {
      ToastHelper.showWarning(context, 'Select your state.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final redirectTo = _safeRedirectTo();
      await ref
          .read(workspaceRepositoryProvider)
          .createInitialCompany(
            companyName: companyName,
            logoUrl: _logoDataUrl,
            state: _state,
          );
      await _refreshWorkspace();
      if (!mounted) return;
      ToastHelper.showSuccess(context, 'Company created.');
      if (redirectTo != null && redirectTo.isNotEmpty) {
        context.go(redirectTo);
      } else {
        context.go(RoutePaths.dashboard);
      }
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not create the company.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _joinCompany() async {
    final code = _inviteCodeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      ToastHelper.showWarning(context, 'Enter the invitation code.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final redirectTo = _safeRedirectTo();
      await ref.read(workspaceRepositoryProvider).joinByInvitationCode(code);
      await _refreshWorkspace();
      if (!mounted) return;
      ToastHelper.showSuccess(context, 'You joined the team.');
      if (redirectTo != null && redirectTo.isNotEmpty) {
        context.go(redirectTo);
      } else {
        context.go(RoutePaths.dashboard);
      }
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not use the invitation code.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusAsync = ref.watch(workspaceStatusProvider);
    final isCreateMode = _tabIndex == 0;

    return PopScope(
      canPop: false,
      child: AuthSplitLayout(
        maxFormWidth: 520,
        child: statusAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, __) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Set up your company.',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 44,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -1.5,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Could not load your workspace. Try again.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => ref.invalidate(workspaceStatusProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
          data: (status) {
            if (status.hasCompany) {
              return const SizedBox(
                height: 220,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Set up your company.',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 52,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -1.8,
                    height: 1.04,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Create your business profile, or join your team with an invitation code.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 16,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 8),
                _buildFormPanel(isCreateMode: isCreateMode),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFormPanel({required bool isCreateMode}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppPopIn(child: StepBadge(1, size: 28)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Choose how to continue',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 14),
          AppStaggered(
            index: 1,
            child: _WorkspaceModeButton(
              label: 'Create company',
              description: 'Register the main company and start from scratch.',
              icon: Icons.add_business_rounded,
              selected: isCreateMode,
              fillColor: AppColors.tileBlue,
              onTap: () => setState(() => _tabIndex = 0),
            ),
          ),
          SizedBox(height: 10),
          AppStaggered(
            index: 2,
            child: _WorkspaceModeButton(
              label: 'Join by invitation',
              description: 'Connect to an existing company with a unique code.',
              icon: Icons.key_rounded,
              selected: !isCreateMode,
              fillColor: AppColors.tileBlue,
              onTap: () => setState(() => _tabIndex = 1),
            ),
          ),
          SizedBox(height: 22),
          AnimatedSize(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(isCreateMode ? -0.04 : 0.04, 0),
                    end: Offset.zero,
                  ).animate(a),
                  child: child,
                ),
              ),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              child: isCreateMode ? _buildCreateCard() : _buildJoinCard(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateCard() {
    return Container(
      key: ValueKey('create-company-card'),
      padding: EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'New company',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 14),
          if (_logoDataUrl.isNotEmpty) ...[
            Center(
              child: Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: Image.network(
                    _logoDataUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            SizedBox(height: 14),
          ],
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isSubmitting ? null : _pickLogo,
              icon: Icon(Icons.upload_file_rounded),
              label: Text(_logoDataUrl.isEmpty ? 'Upload logo' : 'Change logo'),
            ),
          ),
          SizedBox(height: 16),
          Text(
            'Company name',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          SizedBox(height: 8),
          TextFormField(
            controller: _companyNameController,
            enabled: !_isSubmitting,
            decoration: InputDecoration(
              hintText: 'e.g. Velo Home Services LLC',
            ),
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _createCompany(),
          ),
          const SizedBox(height: 16),
          Text(
            'State where your business is based',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          AppSearchableDropdown<String>(
            value: _state.isEmpty ? null : _state,
            options: [for (final s in usStates) s.code],
            labelOf: usStateName,
            subtitleOf: (code) => code,
            hint: 'Select a state',
            searchHint: 'Search states…',
            leadingIcon: Icons.location_on_outlined,
            onChanged: _isSubmitting ? null : (v) => setState(() => _state = v),
          ),
          const SizedBox(height: 6),
          Text(
            'Used for your address and to suggest a starting sales tax setup.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: AppArrowButton(
              label: _isSubmitting ? 'Creating...' : 'Create company',
              loading: _isSubmitting,
              height: 50,
              onPressed: _createCompany,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJoinCard() {
    return Container(
      key: ValueKey('join-company-card'),
      padding: EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Invitation code',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 14),
          Text(
            'Team invitation code',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          SizedBox(height: 8),
          TextFormField(
            controller: _inviteCodeController,
            enabled: !_isSubmitting,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(hintText: 'Example: TEAM-4F8K2P'),
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _joinCompany(),
          ),
          SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: AppArrowButton(
              label: _isSubmitting ? 'Joining...' : 'Join team',
              loading: _isSubmitting,
              height: 50,
              onPressed: _joinCompany,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceModeButton extends StatelessWidget {
  _WorkspaceModeButton({
    required this.label,
    required this.description,
    required this.icon,
    required this.selected,
    required this.fillColor,
    required this.onTap,
  });

  final String label;
  final String description;
  final IconData icon;
  final bool selected;
  final Color fillColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final background = selected ? fillColor : Colors.white;
    final foreground = selected ? AppColors.white : AppColors.textPrimary;

    return AppPressable(
      onTap: onTap,
      lift: 2,
      hoverScale: 1.01,
      pressScale: 0.98,
      child: AnimatedContainer(
        duration: Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        width: double.infinity,
        padding: EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? fillColor : AppColors.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedScale(
              scale: selected ? 1.15 : 1,
              duration: const Duration(milliseconds: 360),
              curve: Curves.elasticOut,
              child: AnimatedRotation(
                turns: selected ? -0.03 : 0,
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutBack,
                child: Icon(
                  icon,
                  color: selected ? AppColors.white : fillColor,
                  size: 22,
                ),
              ),
            ),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    style: TextStyle(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                    child: Text(label),
                  ),
                  SizedBox(height: 4),
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    style: TextStyle(
                      color: selected
                          ? AppColors.white.withValues(alpha: 0.92)
                          : AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                      fontSize: 14,
                    ),
                    child: Text(description),
                  ),
                ],
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              transitionBuilder: (c, a) => ScaleTransition(
                scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
                child: FadeTransition(opacity: a, child: c),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_circle_rounded,
                      key: ValueKey('on'),
                      color: Colors.white,
                      size: 22,
                    )
                  : const SizedBox(key: ValueKey('off'), width: 22, height: 22),
            ),
          ],
        ),
      ),
    );
  }
}
