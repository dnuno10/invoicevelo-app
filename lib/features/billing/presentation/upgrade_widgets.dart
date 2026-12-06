import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimate_pdf_service.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

// =============================================================================
// Actions
// =============================================================================

/// Refreshes everything that depends on the plan (locks, watermark, usage).
void refreshPlan(WidgetRef ref) {
  ref.invalidate(subscriptionProvider);
  EstimatePdfService.invalidateCompanyCache();
}

/// Opens Stripe Checkout: the first time it starts the card-first
/// ${PlanLimits.trialDays}-day trial, later it subscribes straight away.
/// In the local demo the trial starts here. Returns true when Pro got
/// unlocked without leaving the app.
Future<bool> runUpgrade(BuildContext context, WidgetRef ref) async {
  final sub = await ref.read(subscriptionProvider.future);
  if (sub.tier == PlanTier.pro) return true;
  final repo = ref.read(subscriptionRepositoryProvider);
  if (sub.canStartTrial && !repo.trialNeedsCard) {
    try {
      await repo.startTrial();
      refreshPlan(ref);
      if (context.mounted) {
        ToastHelper.showSuccess(
          context,
          'Pro unlocked. Enjoy ${PlanLimits.trialDays} days of everything.',
        );
      }
      return true;
    } catch (error) {
      if (context.mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(error, 'Could not start the trial.'),
        );
      }
      return false;
    }
  }
  if (context.mounted) await startCheckout(context, ref);
  return false;
}

/// Terms shown next to every "start trial" button.
const trialTerms =
    "Add a card to start. You won't be charged for ${PlanLimits.trialDays} days, "
    'then Pro is \$${PlanLimits.proMonthlyPrice}/month. Cancel any time before '
    'the trial ends and you stay on Free.';

String _usDate(DateTime d) =>
    '${d.month.toString().padLeft(2, '0')}/'
    '${d.day.toString().padLeft(2, '0')}/${d.year}';

/// Where Stripe sends the browser back: the Settings page of this app.
String _billingReturnUrl() {
  if (!kIsWeb) return 'https://app.invoicevelo.com/#${RoutePaths.settings}';
  return '${Uri.base.removeFragment()}#${RoutePaths.settings}';
}

/// Opens Stripe Checkout for Pro in this tab. [withTrial] false buys Pro
/// straight away (charged today, no trial).
Future<void> startCheckout(
  BuildContext context,
  WidgetRef ref, {
  bool withTrial = true,
}) async {
  try {
    final url = await ref
        .read(subscriptionRepositoryProvider)
        .checkoutUrl(returnUrl: _billingReturnUrl(), withTrial: withTrial);
    await launchUrl(Uri.parse(url), webOnlyWindowName: '_self');
  } catch (error) {
    if (context.mounted) {
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not open checkout.'),
      );
    }
  }
}

/// Opens the Stripe billing portal (card, invoices, cancel) in this tab.
Future<void> openBillingPortal(
  BuildContext context,
  WidgetRef ref, {
  bool cancel = false,
}) async {
  try {
    final url = await ref
        .read(subscriptionRepositoryProvider)
        .billingPortalUrl(returnUrl: _billingReturnUrl(), cancel: cancel);
    await launchUrl(Uri.parse(url), webOnlyWindowName: '_self');
  } catch (error) {
    if (context.mounted) {
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not open billing.'),
      );
    }
  }
}

/// Back from Stripe (`?billing=success|cancel`): tell the user and refresh
/// the plan a few times while the webhook lands.
void handleBillingReturn(BuildContext context, WidgetRef ref, String? status) {
  if (status == 'success') {
    ToastHelper.showSuccess(context, 'Thanks! Activating Pro on your account…');
    for (final seconds in const [0, 2, 5, 10, 20]) {
      Future<void>.delayed(Duration(seconds: seconds), () {
        if (context.mounted) refreshPlan(ref);
      });
    }
  } else if (status == 'cancel') {
    ToastHelper.showWarning(
      context,
      'Checkout canceled. Your plan did not change.',
    );
  }
}

/// True when the company may use [feature]; otherwise opens the upgrade
/// modal and returns false.
Future<bool> requirePro(
  BuildContext context,
  WidgetRef ref,
  ProFeature feature,
) async {
  final sub = await ref.read(subscriptionProvider.future);
  if (sub.isPro) return true;
  if (context.mounted) await showUpgradeDialog(context, feature: feature);
  return false;
}

/// Call before opening a "new estimate / invoice" flow.
Future<bool> ensureCanCreateDocument(
  BuildContext context,
  WidgetRef ref,
) async {
  final sub = await ref.read(subscriptionProvider.future);
  if (sub.canCreateDocument) {
    final left = sub.documentsLeft();
    if (left == 1 && context.mounted) {
      ToastHelper.showWarning(
        context,
        'Heads up: this is your last free document this month.',
      );
    }
    return true;
  }
  if (context.mounted) {
    await showUpgradeDialog(context, feature: ProFeature.unlimitedDocuments);
  }
  return false;
}

/// Hooks plan errors raised anywhere (repositories or Supabase) into the
/// upgrade modal instead of a plain error toast.
void installPlanLimitHandler() {
  ToastHelper.planLimitHandler = (context, feature, message) {
    unawaited(showUpgradeDialog(context, feature: feature, message: message));
  };
}

// =============================================================================
// Upgrade modal
// =============================================================================

const _proHighlights = <(IconData, String)>[
  (Icons.all_inclusive_rounded, 'Unlimited estimates and invoices'),
  (Icons.water_drop_outlined, 'No watermark on your documents'),
  (Icons.palette_outlined, 'Every template, color and font'),
  (Icons.bar_chart_rounded, 'Reports: P&L, A/R aging, sales tax, 1099'),
  (Icons.insights_outlined, 'Analytics and projections'),
  (Icons.notifications_active_outlined, 'Automatic overdue reminders'),
  (Icons.autorenew_rounded, 'Recurring expenses'),
  (Icons.group_add_outlined, 'Invite a teammate — both get Pro'),
];

Future<void> showUpgradeDialog(
  BuildContext context, {
  ProFeature? feature,
  String? message,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => _UpgradeDialog(feature: feature, message: message),
  );
}

class _UpgradeDialog extends ConsumerStatefulWidget {
  const _UpgradeDialog({this.feature, this.message});

  final ProFeature? feature;
  final String? message;

  @override
  ConsumerState<_UpgradeDialog> createState() => _UpgradeDialogState();
}

class _UpgradeDialogState extends ConsumerState<_UpgradeDialog> {
  bool _busy = false;

  Future<void> _upgrade() async {
    setState(() => _busy = true);
    final ok = await runUpgrade(context, ref);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final sub = ref.watch(subscriptionProvider).value ?? const Subscription();
    final wide = MediaQuery.sizeOf(context).width >= 820;
    final feature = widget.feature;
    final headline = switch (feature) {
      ProFeature.unlimitedDocuments => 'Keep billing.',
      ProFeature.reports => 'Know your numbers.',
      ProFeature.analytics => 'See what\'s next.',
      ProFeature.team => 'Work as a team.',
      ProFeature.noWatermark ||
      ProFeature.documentDesign => 'Look like your brand.',
      _ => 'Go Pro.',
    };
    final pitch = (widget.message?.trim().isNotEmpty ?? false)
        ? PlanLimitException.cleanMessage(widget.message!)
        : (feature?.pitch ??
              'Everything in InvoiceVelo, without limits, for one simple price.');

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppStaggered(
          offset: const Offset(0, 16),
          child: Text(
            headline,
            style: TextStyle(
              fontSize: wide ? 46 : 36,
              fontWeight: FontWeight.w500,
              letterSpacing: -1.5,
              height: 1.04,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        AppStaggered(
          index: 1,
          child: Text(
            pitch,
            style: TextStyle(
              fontSize: 15.5,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        if (feature == ProFeature.unlimitedDocuments) ...[
          const SizedBox(height: 18),
          AppStaggered(index: 2, child: DocumentUsageMeter(subscription: sub)),
        ],
        const SizedBox(height: 22),
        for (final (i, item) in _proHighlights.indexed)
          AppStaggered(
            index: i + 2,
            step: const Duration(milliseconds: 45),
            offset: const Offset(-10, 0),
            child: _CheckRow(icon: item.$1, text: item.$2),
          ),
        const SizedBox(height: 22),
        AppStaggered(
          index: 11,
          step: const Duration(milliseconds: 45),
          child: AppArrowButton(
            label: sub.canStartTrial
                ? 'Start ${PlanLimits.trialDays}-day free trial'
                : 'Upgrade to Pro — \$${PlanLimits.proMonthlyPrice}/mo',
            loading: _busy,
            color: AppColors.primary,
            onPressed: _upgrade,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 48,
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Continue on Free'),
          ),
        ),
        if (sub.canStartTrial) ...[
          const SizedBox(height: 6),
          const Center(child: BuyNowLink()),
          const SizedBox(height: 6),
          Text(
            trialTerms,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ],
      ],
    );

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 860 : 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: wide
              ? IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 11, child: left),
                      const SizedBox(width: 24),
                      Expanded(flex: 9, child: _PriceTile(subscription: sub)),
                    ],
                  ),
                )
              : left,
        ),
      ),
    );
  }
}

class _PriceTile extends StatelessWidget {
  const _PriceTile({required this.subscription});

  final Subscription subscription;

  @override
  Widget build(BuildContext context) {
    return AppStaggered(
      index: 1,
      scaleFrom: 0.94,
      offset: const Offset(0, 20),
      child: AppHoverRise(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.tileBlue,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.workspace_premium_outlined, color: Colors.white),
                  SizedBox(width: 8),
                  Text(
                    'InvoiceVelo Pro',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AnimatedNumberText(
                  '\$${PlanLimits.proMonthlyPrice}',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 64,
                    height: 1,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -2,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'per month · cancel anytime',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 22),
              _TileLine('Unlimited documents'),
              _TileLine('You + 1 teammate'),
              _TileLine('Reports, analytics and more'),
              if (subscription.canStartTrial) ...[
                const SizedBox(height: 14),
                Text(
                  'Try it free for ${PlanLimits.trialDays} days.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TileLine extends StatelessWidget {
  const _TileLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          const Icon(Icons.check_rounded, size: 18, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.tileGreen,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Icon(
              Icons.check_rounded,
              size: 13,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14.5),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Usage meter
// =============================================================================

class DocumentUsageMeter extends StatelessWidget {
  const DocumentUsageMeter({
    required this.subscription,
    this.dense = false,
    super.key,
  });

  final Subscription subscription;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final used = subscription.documentsThisMonth().clamp(
      0,
      PlanLimits.freeDocumentsPerMonth,
    );
    final ratio = used / PlanLimits.freeDocumentsPerMonth;
    final color = ratio >= 1
        ? AppColors.error
        : ratio >= 0.6
        ? AppColors.tileOrange
        : AppColors.tileGreen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$used of ${PlanLimits.freeDocumentsPerMonth} free documents this month',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: dense ? 12.5 : 13.5,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: dense ? 6 : 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: ratio.toDouble()),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => LinearProgressIndicator(
              value: v,
              minHeight: dense ? 6 : 8,
              backgroundColor: AppColors.mutedStrong,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Sidebar shortcut
// =============================================================================

/// Shown above the account menu: usage + upgrade (Free), days left (trial).
class SidebarPlanCard extends ConsumerWidget {
  const SidebarPlanCard({required this.compact, super.key});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).value;
    if (sub == null || sub.tier == PlanTier.pro) return const SizedBox.shrink();

    if (compact) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Tooltip(
          message: sub.isTrialing
              ? 'Pro trial · ${sub.trialDaysLeft()} days left'
              : 'Upgrade to Pro',
          child: AppPressable(
            onTap: () => showUpgradeDialog(context),
            child: Container(
              width: 50,
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.workspace_premium_outlined,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
        ),
      );
    }

    if (sub.isTrialing) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppPressable(
          onTap: () => showUpgradeDialog(context),
          lift: 2,
          hoverScale: 1.01,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.tileBlue,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.workspace_premium_outlined,
                  color: Colors.white,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pro trial · ${sub.trialDaysLeft()} days left',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppStaggered(
        offset: const Offset(0, 10),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'Free plan',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.bolt_rounded,
                    size: 18,
                    color: AppColors.tileOrange,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DocumentUsageMeter(subscription: sub, dense: true),
              const SizedBox(height: 12),
              AppArrowButton(
                label: 'Upgrade to Pro',
                height: 42,
                color: AppColors.primary,
                onPressed: () => showUpgradeDialog(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Topbar shortcut (Free and trial only).
class TopbarUpgradeButton extends ConsumerWidget {
  const TopbarUpgradeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).value;
    if (sub == null || sub.tier == PlanTier.pro) return const SizedBox.shrink();
    final label = sub.isTrialing
        ? '${sub.trialDaysLeft()}d of Pro left'
        : 'Go Pro';
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: AppPressable(
        onTap: () => showUpgradeDialog(context),
        lift: 2,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.workspace_premium_outlined,
                size: 18,
                color: Colors.white,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Locked sections
// =============================================================================

/// Shows [child] on Pro. On Free shows a blurred, non-interactive preview of
/// [child] under an upgrade card. [compact] is for panels inside a page.
class ProGate extends ConsumerWidget {
  const ProGate({
    required this.feature,
    required this.child,
    this.compact = false,
    super.key,
  });

  final ProFeature feature;
  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPro = ref.watch(isProProvider);
    if (isPro == null) return const SizedBox.shrink();
    if (isPro) return child;

    final preview = IgnorePointer(
      child: ExcludeSemantics(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: compact ? 5 : 7,
            sigmaY: compact ? 5 : 7,
          ),
          child: Opacity(opacity: 0.55, child: child),
        ),
      ),
    );

    if (compact) {
      return LayoutBuilder(
        builder: (context, outer) {
          // In a list (unbounded height) the panel grows to fit the card, so
          // the card is never cut off; in a fixed-height grid cell it scrolls.
          if (!outer.hasBoundedHeight) {
            // Both children size the panel: it is as tall as the taller of
            // the preview and the card.
            return Stack(
              alignment: Alignment.center,
              children: [
                ClipRect(child: preview),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: _LockedCard(
                    feature: feature,
                    compact: true,
                    dense: outer.maxWidth < 340,
                  ),
                ),
              ],
            );
          }
          return _boundedCompact(preview);
        },
      );
    }

    return Stack(
      children: [
        Positioned.fill(child: ClipRect(child: preview)),
        Positioned.fill(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 8),
            child: Center(child: _LockedCard(feature: feature)),
          ),
        ),
      ],
    );
  }

  Widget _boundedCompact(Widget preview) {
    return Stack(
      children: [
        ClipRect(child: preview),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (box.maxHeight - 24).clamp(0, double.infinity),
                ),
                child: Center(
                  child: _LockedCard(
                    feature: feature,
                    compact: true,
                    dense: box.maxHeight < 320 || box.maxWidth < 340,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LockedCard extends ConsumerWidget {
  const _LockedCard({
    required this.feature,
    this.compact = false,
    this.dense = false,
  });

  final ProFeature feature;
  final bool compact;

  /// Tight panels: headline + button only.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).value ?? const Subscription();
    final headline = switch (feature) {
      ProFeature.reports => 'Know your numbers.',
      ProFeature.analytics => 'See what\'s next.',
      ProFeature.autoReminders => 'Never chase late.',
      ProFeature.advancedDashboard => 'See the full picture.',
      _ => 'Unlock with Pro.',
    };
    return AppStaggered(
      scaleFrom: 0.95,
      offset: const Offset(0, 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: compact ? 420 : 560),
        child: Container(
          padding: EdgeInsets.all(dense ? 16 : (compact ? 22 : 32)),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 40,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!dense) ...[
                AppPopIn(
                  child: AppFloat(
                    amplitude: 3,
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: compact ? 26 : 32,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                SizedBox(height: compact ? 12 : 16),
              ],
              Text(
                headline,
                style: TextStyle(
                  fontSize: dense ? 21 : (compact ? 26 : 40),
                  fontWeight: FontWeight.w500,
                  letterSpacing: compact ? -0.8 : -1.4,
                  height: 1.05,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: dense ? 6 : 10),
              Text(
                dense
                    ? '${feature.title} is part of Pro.'
                    : '${feature.title} is part of Pro. ${feature.pitch}',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: compact ? 14 : 15.5,
                  height: 1.45,
                ),
              ),
              SizedBox(height: dense ? 12 : (compact ? 18 : 24)),
              AppArrowButton(
                label: sub.canStartTrial
                    ? (compact
                          ? 'Try Pro free'
                          : 'Try Pro free for ${PlanLimits.trialDays} days')
                    : (compact
                          ? 'Upgrade to Pro'
                          : 'Upgrade — \$${PlanLimits.proMonthlyPrice}/mo'),
                height: dense ? 42 : (compact ? 46 : 52),
                color: AppColors.primary,
                onPressed: () => runUpgrade(context, ref),
              ),
              if (!compact) ...[
                const SizedBox(height: 10),
                Center(
                  child: TextButton(
                    onPressed: () =>
                        showUpgradeDialog(context, feature: feature),
                    child: const Text('Compare plans'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Small lock shown next to Pro-only controls (template picker, etc).
class ProLockHint extends StatelessWidget {
  const ProLockHint({required this.feature, super.key});

  final ProFeature feature;

  @override
  Widget build(BuildContext context) {
    return InfoNote(
      icon: Icons.lock_outline_rounded,
      text: '${feature.title} is available on Pro.',
      trailing: TextButton(
        onPressed: () => showUpgradeDialog(context, feature: feature),
        style: TextButton.styleFrom(foregroundColor: AppColors.primary),
        child: const Text('Upgrade →'),
      ),
    );
  }
}

// =============================================================================
// Plans page (first sign-in, before the company exists)
// =============================================================================

class PlansPage extends ConsumerStatefulWidget {
  const PlansPage({super.key});

  @override
  ConsumerState<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends ConsumerState<PlansPage> {
  bool _busy = false;

  void _continue() {
    ref.read(loginUpsellProvider.notifier).consume();
    final redirect = GoRouterState.of(context).uri.queryParameters['redirect'];
    context.go(
      Uri(
        path: RoutePaths.workspaceSetup,
        queryParameters: redirect == null ? null : {'redirect': redirect},
      ).toString(),
    );
  }

  Future<void> _upgrade() async {
    setState(() => _busy = true);
    final ok = await runUpgrade(context, ref);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _continue();
  }

  @override
  Widget build(BuildContext context) {
    final sub = ref.watch(subscriptionProvider).value ?? const Subscription();
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;

    final free = _PlanColumn(
      index: 1,
      title: 'Free',
      price: '\$0',
      caption: 'For getting started',
      highlighted: false,
      lines: const [
        '${PlanLimits.freeDocumentsPerMonth} estimates or invoices a month',
        'Unlimited customers and products',
        'Income and expense tracking',
        'Manual reminders',
        'One document template',
        '“Made with InvoiceVelo” watermark',
      ],
      action: SizedBox(
        height: 52,
        child: OutlinedButton(
          onPressed: _busy ? null : _continue,
          child: const Text('Continue free'),
        ),
      ),
    );
    final pro = _PlanColumn(
      index: 2,
      title: 'Pro',
      price: '\$${PlanLimits.proMonthlyPrice}',
      caption: 'per month · everything unlimited',
      highlighted: true,
      lines: const [
        'Unlimited estimates and invoices',
        'No watermark',
        'Every template, color and font',
        'Reports and exports (P&L, sales tax, 1099)',
        'Analytics and projections',
        'Automatic overdue reminders',
        'Recurring expenses',
        'You + 1 teammate, both on Pro',
      ],
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppArrowButton(
            label: sub.canStartTrial
                ? 'Start ${PlanLimits.trialDays}-day free trial'
                : 'Upgrade to Pro',
            loading: _busy,
            onPressed: _upgrade,
          ),
          if (sub.canStartTrial) ...[
            const SizedBox(height: 6),
            const Center(child: BuyNowLink(onLight: false)),
          ],
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 56 : 22,
            vertical: 36,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppStaggered(
                    offset: const Offset(0, -10),
                    child: Image.asset(
                      'assets/img/invoicevelo-logo.png',
                      height: 48,
                    ),
                  ),
                  const SizedBox(height: 40),
                  AppStaggered(
                    offset: const Offset(0, 18),
                    child: Text(
                      'Choose your plan.',
                      style: TextStyle(
                        fontSize: wide ? 56 : 38,
                        fontWeight: FontWeight.w500,
                        letterSpacing: wide ? -2 : -1.2,
                        height: 1.02,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppStaggered(
                    index: 1,
                    child: Text(
                      'Start free and upgrade whenever you\'re ready. Next, you\'ll set up your company.',
                      style: TextStyle(
                        fontSize: 16.5,
                        height: 1.45,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (wide)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: free),
                          const SizedBox(width: 18),
                          Expanded(child: pro),
                        ],
                      ),
                    )
                  else ...[
                    pro,
                    const SizedBox(height: 16),
                    free,
                  ],
                  const SizedBox(height: 22),
                  const InfoNote(
                    text: '$trialTerms Nothing you created is ever deleted.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanColumn extends StatelessWidget {
  const _PlanColumn({
    required this.index,
    required this.title,
    required this.price,
    required this.caption,
    required this.highlighted,
    required this.lines,
    required this.action,
  });

  final int index;
  final String title;
  final String price;
  final String caption;
  final bool highlighted;
  final List<String> lines;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final fg = highlighted ? Colors.white : AppColors.textPrimary;
    final sub = highlighted
        ? Colors.white.withValues(alpha: 0.9)
        : AppColors.textSecondary;
    return AppStaggered(
      index: index + 1,
      step: const Duration(milliseconds: 90),
      scaleFrom: 0.95,
      offset: const Offset(0, 22),
      child: AppHoverRise(
        lift: 3,
        child: Container(
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            color: highlighted ? AppColors.tileBlue : Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: highlighted ? AppColors.tileBlue : AppColors.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: fg,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  if (highlighted)
                    const Icon(
                      Icons.workspace_premium_outlined,
                      color: Colors.white,
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerLeft,
                child: AnimatedNumberText(
                  price,
                  style: TextStyle(
                    color: fg,
                    fontSize: 56,
                    height: 1,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -2,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(caption, style: TextStyle(color: sub, fontSize: 14)),
              const SizedBox(height: 22),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.only(top: 1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: highlighted
                              ? Colors.white
                              : AppColors.tileGreen,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: highlighted
                              ? AppColors.tileBlue
                              : Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          line,
                          style: TextStyle(
                            color: fg,
                            fontSize: 15,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              if (highlighted)
                Theme(
                  data: Theme.of(context).copyWith(
                    // Keep the app's button shape; only the colors change.
                    elevatedButtonTheme: ElevatedButtonThemeData(
                      style:
                          (Theme.of(context).elevatedButtonTheme.style ??
                                  const ButtonStyle())
                              .copyWith(
                                backgroundColor: const WidgetStatePropertyAll(
                                  Colors.white,
                                ),
                                foregroundColor: WidgetStatePropertyAll(
                                  AppColors.tileBlue,
                                ),
                                iconColor: WidgetStatePropertyAll(
                                  AppColors.tileBlue,
                                ),
                              ),
                    ),
                  ),
                  child: action,
                )
              else
                action,
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Settings: plan & billing
// =============================================================================

class PlanSettingsCard extends ConsumerWidget {
  const PlanSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).value;
    if (sub == null) return const SizedBox.shrink();
    final trialEnds = sub.trialEndsAt;
    final status =
        sub.tier == PlanTier.pro &&
            trialEnds != null &&
            trialEnds.isAfter(DateTime.now())
        ? 'Pro trial · first charge ${_usDate(trialEnds)}'
        : sub.tier == PlanTier.pro
        ? 'Pro · \$${PlanLimits.proMonthlyPrice}/month'
        : sub.isTrialing
        ? 'Pro trial · ${sub.trialDaysLeft()} days left'
        : 'Free';

    return SectionCard(
      title: 'Plan',
      titleIcon: Icons.workspace_premium_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            status,
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.8,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          if (!sub.isPro) ...[
            DocumentUsageMeter(subscription: sub),
            const SizedBox(height: 18),
          ],
          if (sub.tier == PlanTier.pro) ...[
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: () => openBillingPortal(context, ref),
                icon: const Icon(Icons.credit_card_rounded, size: 18),
                label: const Text('Manage billing'),
              ),
            ),
            const SizedBox(height: 6),
            // Kept quiet on purpose, but always reachable.
            TextButton(
              onPressed: () => _confirmCancel(context, ref, sub),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textMuted,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: const TextStyle(fontSize: 13),
              ),
              child: Text(
                _onTrial(sub) ? 'Cancel trial' : 'Cancel subscription',
              ),
            ),
          ],
          if (sub.tier != PlanTier.pro)
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 280,
                  child: AppArrowButton(
                    label: sub.canStartTrial
                        ? 'Start ${PlanLimits.trialDays}-day free trial'
                        : sub.isTrialing
                        ? 'Subscribe — \$${PlanLimits.proMonthlyPrice}/mo'
                        : 'Upgrade to Pro',
                    height: 48,
                    color: AppColors.primary,
                    // During the trial, subscribing keeps Pro after the trial ends.
                    onPressed: () => sub.isTrialing
                        ? startCheckout(context, ref)
                        : runUpgrade(context, ref),
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: () => showUpgradeDialog(context),
                    child: const Text('Compare plans'),
                  ),
                ),
              ],
            ),
          if (sub.tier != PlanTier.pro && sub.canStartTrial) ...[
            const SizedBox(height: 6),
            const BuyNowLink(),
          ],
          if (kDebugMode) ...[
            const SizedBox(height: 18),
            InfoNote(
              icon: Icons.science_outlined,
              text:
                  'Debug build: switch the plan to test both experiences. Real plan changes will come from Stripe.',
              trailing: TextButton(
                onPressed: () async {
                  await ref
                      .read(subscriptionRepositoryProvider)
                      .setTierForTesting(
                        sub.isPro ? PlanTier.free : PlanTier.pro,
                      );
                  refreshPlan(ref);
                },
                child: Text(sub.isPro ? 'Use Free' : 'Use Pro'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Skip the trial": buys Pro straight away (charged today). Shown next to
/// every trial button, since the trial is optional.
class BuyNowLink extends ConsumerWidget {
  const BuyNowLink({super.key, this.onLight = true});

  /// False on a coloured (primary) background.
  final bool onLight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TextButton(
      onPressed: () => startCheckout(context, ref, withTrial: false),
      style: TextButton.styleFrom(
        foregroundColor: onLight ? AppColors.primary : Colors.white,
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
      child: Text(
        'Skip the trial · subscribe now for \$${PlanLimits.proMonthlyPrice}/mo',
      ),
    );
  }
}

bool _onTrial(Subscription sub) {
  final ends = sub.trialEndsAt;
  return sub.tier == PlanTier.pro &&
      ends != null &&
      ends.isAfter(DateTime.now());
}

/// Confirms, then opens Stripe on the cancel step. Pro stays on until the
/// end of the paid period (or the trial), then the company moves to Free.
Future<void> _confirmCancel(
  BuildContext context,
  WidgetRef ref,
  Subscription sub,
) async {
  final trial = _onTrial(sub);
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(trial ? 'Cancel your trial?' : 'Cancel your subscription?'),
      content: Text(
        trial
            ? "You won't be charged. Pro stays on until "
                  '${_usDate(sub.trialEndsAt!)}, then your company moves to '
                  'Free for everyone on the team. Nothing you created is deleted.'
            : 'Pro stays on until the end of the period you already paid for. '
                  'Then your company moves to Free for everyone on the team. '
                  'Nothing you created is deleted.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Keep Pro'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          child: const Text('Continue to cancel'),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await openBillingPortal(context, ref, cancel: true);
  }
}
