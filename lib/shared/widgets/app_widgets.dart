import 'dart:async';

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/constants/app_spacing.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/core/utils/delete_dependencies.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/features/workspace/application/workspace_controller.dart';
import 'package:invoicevelo/features/workspace/presentation/team_invites_dialog.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:invoicevelo/shared/widgets/searchable_dropdown.dart';
import 'package:invoicevelo/shared/widgets/motion.dart';
import 'package:invoicevelo/core/plans/plan.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';

export 'package:invoicevelo/shared/widgets/motion.dart';
export 'package:invoicevelo/shared/widgets/searchable_dropdown.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

List<(String label, IconData icon, String path)> get appNavEntries => const [
  ('Home', Icons.home_outlined, RoutePaths.dashboard),
  ('Estimates', Icons.request_quote_outlined, RoutePaths.estimates),
  ('Invoices', Icons.receipt_long_outlined, RoutePaths.invoices),
  ('Income', Icons.trending_up_rounded, RoutePaths.incomes),
  ('Expenses', Icons.trending_down_rounded, RoutePaths.expenses),
  ('Customers', Icons.people_outline_rounded, RoutePaths.customers),
  ('Products', Icons.inventory_2_outlined, RoutePaths.products),
  ('Vendors', Icons.local_shipping_outlined, RoutePaths.vendors),
  ('Materials', Icons.category_outlined, RoutePaths.materials),
  ('Reminders', Icons.event_outlined, RoutePaths.reminders),
  ('Reports', Icons.assessment_outlined, RoutePaths.reports),
  ('Analytics', Icons.insights_outlined, RoutePaths.analytics),
  ('Settings', Icons.settings_outlined, RoutePaths.settings),
  ('Users', Icons.group_outlined, RoutePaths.users),
];

const primaryNavIndexes = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
const secondaryNavIndexes = <int>[12, 13];

/// Sidebar structure: a single index is a top-level item, several indexes
/// form a collapsible group (indexes point into [appNavEntries]).
const appNavGroups = <(String? label, IconData? icon, List<int> items)>[
  (null, null, [0]),
  ('Sales', Icons.sell_outlined, [1, 2, 5]),
  ('Money', Icons.account_balance_wallet_outlined, [3, 4, 7]),
  ('Catalog', Icons.inventory_2_outlined, [6, 8]),
  (null, null, [9]),
  ('Insights', Icons.insights_outlined, [10, 11]),
  ('Company', Icons.business_outlined, [12, 13]),
];

/// Groups the user opened or closed by hand (label -> expanded). Groups
/// without an entry follow the current page: the one holding it is open.
final navGroupOverridesProvider =
    NotifierProvider<NavGroupOverrides, Map<String, bool>>(
      NavGroupOverrides.new,
    );

class NavGroupOverrides extends Notifier<Map<String, bool>> {
  @override
  Map<String, bool> build() => const {};

  void set(String group, bool expanded) {
    state = {...state, group: expanded};
  }
}

const creatablePaths = <String>{
  RoutePaths.invoices,
  RoutePaths.customers,
  RoutePaths.vendors,
  RoutePaths.products,
  RoutePaths.materials,
  RoutePaths.estimates,
  RoutePaths.incomes,
  RoutePaths.expenses,
  RoutePaths.reminders,
};

String userRoleLabel(UserRole role) {
  return switch (role) {
    UserRole.admin => 'Admin',
    UserRole.user => 'User',
  };
}

String initialsFromName(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.trim().isNotEmpty)
      .toList(growable: false);
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) {
    final single = parts.first;
    final trimmed = single.trim();
    if (trimmed.isEmpty) return 'U';
    return trimmed.substring(0, trimmed.length >= 2 ? 2 : 1).toUpperCase();
  }
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

const _microInteractionDuration = Duration(milliseconds: 260);
const _microInteractionCurve = Curves.easeOutCubic;
TextStyle get appDropdownTextStyle => TextStyle(
  color: AppColors.textPrimary,
  fontSize: 13,
  fontWeight: FontWeight.w600,
);
Icon get appDropdownIcon => Icon(
  Icons.keyboard_arrow_down_rounded,
  size: 18,
  color: AppColors.textSecondary,
);
final BorderRadius appMenuBorderRadius = BorderRadius.circular(18);

InputDecoration appDropdownDecoration({
  String? hintText,
  String? helperText,
  bool isDense = false,
  EdgeInsetsGeometry? contentPadding,
}) {
  return InputDecoration(
    hintText: hintText == null ? null : trText(hintText),
    helperText: helperText == null ? null : trText(helperText),
    isDense: isDense,
    contentPadding:
        contentPadding ?? EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  );
}

TextEditingController seededTextController([String? text]) {
  final safeText = text ?? '';
  return TextEditingController.fromValue(
    TextEditingValue(
      text: safeText,
      selection: TextSelection.collapsed(offset: safeText.length),
    ),
  );
}

void assignControllerText(TextEditingController controller, String text) {
  controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

void clearControllerText(TextEditingController controller) {
  assignControllerText(controller, '');
}

String buildActionErrorMessage(Object error, String fallback) {
  final localizedFallback = trText(fallback);
  final detail = _humanizeErrorDetail(error);
  if (detail.isEmpty) return localizedFallback;
  return '$localizedFallback ${"Reason:"} $detail';
}

String _humanizeErrorDetail(Object error) {
  var raw = error.toString().trim();
  if (raw.isEmpty) return '';

  final messageMatch = RegExp(
    r'message:\s*(.*?)(?:,\s*(?:code|details|hint|statusCode):|\)$)',
    caseSensitive: false,
  ).firstMatch(raw);
  final detailsMatch = RegExp(
    r'details:\s*(.*?)(?:,\s*(?:hint|code|statusCode):|\)$)',
    caseSensitive: false,
  ).firstMatch(raw);

  final extractedMessage = messageMatch?.group(1)?.trim();
  final extractedDetails = detailsMatch?.group(1)?.trim();
  if (extractedMessage != null && extractedMessage.isNotEmpty) {
    raw = extractedMessage;
    if (extractedDetails != null &&
        extractedDetails.isNotEmpty &&
        extractedDetails.toLowerCase() != 'null' &&
        !raw.contains(extractedDetails)) {
      raw = '$raw. $extractedDetails';
    }
  }

  raw = raw
      .replaceFirst(RegExp(r'^[A-Za-z_]+Exception:\s*'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final lower = raw.toLowerCase();
  if (lower.isEmpty || lower == 'null') return '';
  if (lower.contains('failed to fetch') ||
      lower.contains('clientexception') ||
      lower.contains('socketexception') ||
      lower.contains('network')) {
    return 'Could not connect to the server.';
  }
  if (lower.contains('duplicate key value') ||
      lower.contains('unique constraint') ||
      lower.contains('already exists')) {
    return 'A record with those values already exists.';
  }
  if (lower.contains('foreign key constraint')) {
    return 'Related data prevents completing this action.';
  }
  if (lower.contains('not-null constraint') ||
      lower.contains('null value in column')) {
    return 'Required fields are missing.';
  }
  if (lower.contains('invalid input syntax') ||
      lower.contains('invalid uuid') ||
      lower.contains('numeric field overflow')) {
    return 'One of the entered values has an invalid format.';
  }
  if (lower.contains('row-level security') ||
      lower.contains('permission denied') ||
      lower.contains('app_require_company_access')) {
    return 'You do not have permission to perform this action.';
  }
  if (lower.contains('violates check constraint')) {
    return 'One of the values does not satisfy the required rules.';
  }
  return raw;
}

int? parseSequenceNumber(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  return int.tryParse(digits);
}

String nextSequentialValue(
  Iterable<String?> values, {
  int startingAt = 1,
  int minWidth = 1,
}) {
  var maxValue = startingAt - 1;
  var maxWidth = minWidth;

  for (final raw in values) {
    final sanitized = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (sanitized.isEmpty) continue;
    final parsed = int.tryParse(sanitized);
    if (parsed == null) continue;
    if (parsed > maxValue) {
      maxValue = parsed;
    }
    if (sanitized.length > maxWidth) {
      maxWidth = sanitized.length;
    }
  }

  final nextValue = maxValue + 1;
  return nextValue.toString().padLeft(maxWidth, '0');
}

bool sequenceValuesMatch(String left, String right) {
  final leftParsed = parseSequenceNumber(left);
  final rightParsed = parseSequenceNumber(right);
  if (leftParsed != null && rightParsed != null) {
    return leftParsed == rightParsed;
  }
  return left.trim().toLowerCase() == right.trim().toLowerCase();
}

String sanitizeNumericText(String value) => value.replaceAll(',', '').trim();

double? parseNumericText(String value) {
  return double.tryParse(sanitizeNumericText(value));
}

String formatNumericValue(
  num value, {
  int decimalDigits = 2,
  bool useGrouping = false,
}) {
  final pattern = useGrouping ? '#,##0' : '0';
  final decimals = decimalDigits > 0 ? '.${'0' * decimalDigits}' : '';
  return NumberFormat('$pattern$decimals', 'en_US').format(value);
}

class NumericTextInputFormatter extends TextInputFormatter {
  const NumericTextInputFormatter({
    this.maxDecimalDigits = 2,
    this.useGrouping = false,
    this.moneyInputBehavior = false,
  });

  final int maxDecimalDigits;
  final bool useGrouping;
  final bool moneyInputBehavior;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final sanitized = sanitizeNumericText(newValue.text);

    if (sanitized.isEmpty) {
      return TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    if (!_isValidNumericText(sanitized)) {
      return oldValue;
    }

    final decimalIndex = sanitized.indexOf('.');
    if (decimalIndex != -1) {
      final decimals = sanitized.length - decimalIndex - 1;
      if (decimals > maxDecimalDigits) {
        final shiftedValue = _shiftTrailingOverflowToInteger(
          oldValue: oldValue,
          newValue: newValue,
          sanitizedNewValue: sanitized,
        );
        if (shiftedValue == null) {
          return oldValue;
        }
        final formattedShifted = useGrouping
            ? _applyGroupingToNumericText(shiftedValue)
            : shiftedValue;
        return TextEditingValue(
          text: formattedShifted,
          selection: TextSelection.collapsed(offset: formattedShifted.length),
        );
      }
    }

    final normalized = _normalizeNumericText(sanitized);
    final formatted = useGrouping
        ? _applyGroupingToNumericText(normalized)
        : normalized;

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  bool _isValidNumericText(String value) {
    return RegExp(r'^\d*\.?\d*$').hasMatch(value);
  }

  String? _shiftTrailingOverflowToInteger({
    required TextEditingValue oldValue,
    required TextEditingValue newValue,
    required String sanitizedNewValue,
  }) {
    if (!moneyInputBehavior || maxDecimalDigits <= 0) return null;
    if (!newValue.selection.isCollapsed ||
        newValue.selection.baseOffset != newValue.text.length) {
      return null;
    }

    final oldSanitized = sanitizeNumericText(oldValue.text);
    if (oldSanitized.isEmpty || !oldSanitized.contains('.')) return null;

    final oldParts = oldSanitized.split('.');
    if (oldParts.length != 2) return null;
    if (oldParts[1].length != maxDecimalDigits) return null;
    if (oldParts[1].replaceAll('0', '').isNotEmpty) return null;
    if (!sanitizedNewValue.startsWith(oldSanitized)) return null;

    final appendedDigits = sanitizedNewValue.substring(oldSanitized.length);
    if (appendedDigits.isEmpty || !RegExp(r'^\d+$').hasMatch(appendedDigits)) {
      return null;
    }

    final integerPart = oldParts.first.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final mergedInteger =
        '${integerPart == '0' ? '' : integerPart}$appendedDigits';
    final normalizedInteger = mergedInteger.isEmpty ? '0' : mergedInteger;
    return '$normalizedInteger.${'0' * maxDecimalDigits}';
  }

  String _normalizeNumericText(String value) {
    if (value == '.') return '0.';

    final hasDecimal = value.contains('.');
    final parts = value.split('.');
    var integerPart = parts.first;
    final decimalPart = hasDecimal ? parts[1] : '';

    if (integerPart.isEmpty) {
      integerPart = '0';
    } else {
      integerPart = integerPart.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    }

    if (!hasDecimal) return integerPart;
    return '$integerPart.$decimalPart';
  }

  String _applyGroupingToNumericText(String value) {
    final hasDecimal = value.contains('.');
    final parts = value.split('.');
    final integerPart = parts.first;
    final parsedInteger = int.tryParse(integerPart) ?? 0;
    final groupedInteger = NumberFormat('#,##0', 'en_US').format(parsedInteger);

    if (!hasDecimal) return groupedInteger;
    return '$groupedInteger.${parts[1]}';
  }
}

bool shouldShowChartLabel(int index, int total, {int maxLabels = 5}) {
  if (total <= maxLabels) return true;
  final step = ((total - 1) / (maxLabels - 1)).ceil();
  if (index % step == 0) return true;
  if (index != total - 1) return false;
  // The last label only when it is not crammed against the previous one.
  final lastRegular = ((total - 1) ~/ step) * step;
  return (total - 1 - lastRegular) >= (step * 0.6);
}

/// fl_chart always labels the axis min and max; hide them when they are not
/// on the grid interval, so they never overlap the neighbouring label.
bool hideOffGridAxisLabel(double value, TitleMeta meta) {
  if (value != meta.max && value != meta.min) return false;
  final interval = meta.appliedInterval;
  if (interval <= 0) return false;
  final steps = value / interval;
  return (steps - steps.roundToDouble()).abs() > 0.001;
}

Widget rankingMedalIcon(int index, {double size = 14}) {
  if (index > 2) return SizedBox.shrink();
  final colors = [Color(0xFFD4AF37), Color(0xFFC0C0C0), Color(0xFFCD7F32)];
  return Icon(FontAwesomeIcons.medal.data, size: size, color: colors[index]);
}

class AmountBadge extends StatelessWidget {
  AmountBadge({required this.amount, required this.positive, super.key});

  final double amount;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final color = positive ? AppColors.success : AppColors.error;
    return Text(
      formatMoney(amount),
      style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
    );
  }
}

class _OpenCommandPaletteIntent extends Intent {
  const _OpenCommandPaletteIntent();
}

/// Muse-style shell: narrow icon rail on the left, floating pill top bar and a
/// centered content column with generous whitespace.
class AppShell extends ConsumerStatefulWidget {
  AppShell({
    required this.child,
    required this.location,
    required this.title,
    super.key,
  });

  final Widget child;
  final String location;
  final String title;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _OpenUpgradeIntent extends Intent {
  const _OpenUpgradeIntent();
}

class _AppShellState extends ConsumerState<AppShell> {
  bool _sidebarExpanded = true;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleBillingReturn();
      _maybeShowLoginUpsell();
    });
  }

  /// Back from Stripe Checkout / billing portal with `?billing=…`.
  void _handleBillingReturn() {
    if (!mounted) return;
    final router = GoRouter.of(context);
    final uri = router.state.uri;
    final status = uri.queryParameters['billing'];
    if (status == null) return;
    handleBillingReturn(context, ref, status);
    // Drop the parameter so a reload does not repeat the message.
    final rest = Map<String, String>.from(uri.queryParameters)
      ..remove('billing');
    router.go(
      Uri(
        path: uri.path,
        queryParameters: rest.isEmpty ? null : rest,
      ).toString(),
    );
  }

  /// Free companies see the Pro offer once right after signing in.
  Future<void> _maybeShowLoginUpsell() async {
    if (!ref.read(loginUpsellProvider)) return;
    ref.read(loginUpsellProvider.notifier).consume();
    final sub = await ref.read(subscriptionProvider.future);
    if (!mounted || sub.isPro) return;
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (mounted) unawaited(showUpgradeDialog(context));
  }

  void _openCommandPalette() {
    showAppCommandPalette(context);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final mobile = width < 900;
    final horizontalPadding = mobile ? AppSpacing.md : AppSpacing.xl;

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final columnWidth = constraints.maxWidth.clamp(
          0.0,
          AppSpacing.contentMaxWidth + horizontalPadding * 2,
        );
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: columnWidth,
            height: constraints.maxHeight,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                mobile ? AppSpacing.sm : AppSpacing.md,
                horizontalPadding,
                AppSpacing.md,
              ),
              child: TweenAnimationBuilder<double>(
                key: ValueKey(widget.location),
                tween: Tween(begin: 0.0, end: 1.0),
                duration: Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(0, 6 * (1 - value)),
                      child: child,
                    ),
                  );
                },
                child: widget.child,
              ),
            ),
          ),
        );
      },
    );

    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _OpenCommandPaletteIntent(),
        SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _OpenCommandPaletteIntent(),
        SingleActivator(LogicalKeyboardKey.keyU, control: true):
            _OpenUpgradeIntent(),
        SingleActivator(LogicalKeyboardKey.keyU, meta: true):
            _OpenUpgradeIntent(),
      },
      child: Actions(
        actions: {
          _OpenCommandPaletteIntent: CallbackAction<_OpenCommandPaletteIntent>(
            onInvoke: (_) {
              _openCommandPalette();
              return null;
            },
          ),
          _OpenUpgradeIntent: CallbackAction<_OpenUpgradeIntent>(
            onInvoke: (_) {
              unawaited(showUpgradeDialog(context));
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            key: _scaffoldKey,
            backgroundColor: AppColors.background,
            drawer: mobile
                ? Drawer(
                    width: 300,
                    child: SidebarNavigation(
                      activePath: widget.location,
                      collapsed: false,
                      mobile: true,
                    ),
                  )
                : null,
            bottomNavigationBar: mobile
                ? _MobileBottomNavigation(
                    activePath: widget.location,
                    onMore: () => _scaffoldKey.currentState?.openDrawer(),
                  )
                : null,
            body: mobile
                ? Column(
                    children: [
                      Topbar(
                        title: widget.title,
                        activePath: widget.location,
                        onMenuTap: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                        onSearchTap: _openCommandPalette,
                      ),
                      Expanded(child: content),
                    ],
                  )
                : Row(
                    children: [
                      SidebarNavigation(
                        activePath: widget.location,
                        collapsed: !_sidebarExpanded,
                        onToggleCollapsed: () => setState(
                          () => _sidebarExpanded = !_sidebarExpanded,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Topbar(
                              title: widget.title,
                              activePath: widget.location,
                              sidebarExpanded: _sidebarExpanded,
                              onMenuTap: () => setState(
                                () => _sidebarExpanded = !_sidebarExpanded,
                              ),
                              onSearchTap: _openCommandPalette,
                            ),
                            Expanded(child: content),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

String _navLabelForPath(String path) {
  for (final entry in appNavEntries) {
    if (path.startsWith(entry.$3)) return entry.$1;
  }
  return '';
}

class SidebarNavigation extends ConsumerWidget {
  SidebarNavigation({
    required this.activePath,
    this.collapsed = false,
    this.mobile = false,
    this.onToggleCollapsed,
    super.key,
  });

  final String activePath;
  final bool collapsed;
  final bool mobile;
  final VoidCallback? onToggleCollapsed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = mobile ? false : collapsed;
    final currentUserAsync = ref.watch(currentUserControllerProvider);

    Future<void> logout() async {
      try {
        await ref.read(authControllerProvider.notifier).signOut();
      } catch (error) {
        if (context.mounted) {
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not sign out.'),
          );
        }
      } finally {
        ref.invalidate(workspaceStatusProvider);
        ref.invalidate(currentUserControllerProvider);
        ref.invalidate(companyProfileControllerProvider);
        if (context.mounted) {
          context.go(RoutePaths.login);
        }
      }
    }

    final user = currentUserAsync.value;
    final displayName = user == null
        ? trText('Account')
        : (user.name.trim().isNotEmpty
              ? user.name.trim()
              : (user.email.trim().isNotEmpty
                    ? user.email.trim()
                    : trText('Account')));
    final roleLabel = user == null ? '' : userRoleLabel(user.role);

    Widget navItem(int index) {
      final entry = appNavEntries[index];
      return Padding(
        padding: EdgeInsets.only(bottom: compact ? 6 : 4),
        child: _NavItem(
          entry: entry,
          compact: compact,
          selected: activePath.startsWith(entry.$3),
          showCreate: creatablePaths.contains(entry.$3),
          closeAfterTap: mobile,
        ),
      );
    }

    final accountMenu = _AccountMenuButton(
      compact: compact,
      displayName: displayName,
      roleLabel: roleLabel,
      onLogout: () => unawaited(logout()),
      closeAfterTap: mobile,
    );

    final railWidth = compact ? 84.0 : 264.0;
    return AnimatedContainer(
      duration: Duration(milliseconds: 320),
      curve: Curves.easeInOutCubic,
      width: mobile ? double.infinity : railWidth,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: mobile ? AppColors.container : AppColors.rail,
        border: mobile
            ? null
            : Border(right: BorderSide(color: AppColors.border)),
      ),
      child: _SidebarViewport(
        width: mobile ? null : railWidth,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 0 : 14,
              vertical: 18,
            ),
            child: Column(
              crossAxisAlignment: compact
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.stretch,
              children: [
                if (compact)
                  Tooltip(
                    message: trText('Expand menu'),
                    child: InkWell(
                      hoverDuration: const Duration(milliseconds: 240),
                      borderRadius: BorderRadius.circular(12),
                      onTap: onToggleCollapsed,
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Image.asset(
                          'assets/img/invoicevelo-favicon.png',
                          width: 30,
                          height: 30,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: EdgeInsets.only(left: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Image.asset(
                              'assets/img/invoicevelo-logo.png',
                              height: 30,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                        if (!mobile)
                          IconButton(
                            tooltip: trText('Collapse menu'),
                            onPressed: onToggleCollapsed,
                            icon: Icon(CupertinoIcons.sidebar_left, size: 20),
                          ),
                      ],
                    ),
                  ),
                SizedBox(height: compact ? 28 : 24),
                Expanded(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        if (compact) ...[
                          ...primaryNavIndexes.map(navItem),
                          ...secondaryNavIndexes.map(navItem),
                        ] else
                          for (final group in appNavGroups)
                            if (group.$1 == null)
                              ...group.$3.map(navItem)
                            else
                              _NavGroup(
                                label: group.$1!,
                                icon: group.$2!,
                                items: group.$3,
                                activePath: activePath,
                                closeAfterTap: mobile,
                              ),
                        SizedBox(height: 6),
                        _QuickCreateButton(
                          compact: compact,
                          closeAfterTap: mobile,
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 8),
                SidebarPlanCard(compact: compact),
                accountMenu,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays the sidebar out at its target width immediately while the outer
/// container animates, so labels never reflow or overflow mid-transition.
class _SidebarViewport extends StatelessWidget {
  const _SidebarViewport({required this.child, this.width});

  final Widget child;
  final double? width;

  @override
  Widget build(BuildContext context) {
    if (width == null) return child;
    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: width,
      maxWidth: width,
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: KeyedSubtree(key: ValueKey(width), child: child),
      ),
    );
  }
}

/// "+" square in the rail: opens a quick-create popover (Muse new-item button).
class _QuickCreateButton extends StatelessWidget {
  const _QuickCreateButton({required this.compact, this.closeAfterTap = false});

  final bool compact;
  final bool closeAfterTap;

  @override
  Widget build(BuildContext context) {
    final entries = appNavEntries
        .where((entry) => creatablePaths.contains(entry.$3))
        .toList(growable: false);

    return PopupMenuButton<String>(
      tooltip: trText('Create new'),
      position: PopupMenuPosition.over,
      offset: Offset(compact ? 64 : 0, 0),
      onSelected: (path) {
        if (closeAfterTap) Navigator.of(context).pop();
        context.go('$path?create=1');
      },
      itemBuilder: (_) => [
        for (final entry in entries)
          PopupMenuItem<String>(
            value: entry.$3,
            height: 42,
            child: Row(
              children: [
                Icon(entry.$2, size: 19, color: AppColors.textPrimary),
                SizedBox(width: 12),
                Text(entry.$1),
              ],
            ),
          ),
      ],
      child: _RailIconSurface(
        compact: compact,
        icon: Icons.add_box_outlined,
        label: trText('Create new'),
        selected: false,
      ),
    );
  }
}

/// Bottom "≡" button: account popover with profile, settings and logout.
class _AccountMenuButton extends StatelessWidget {
  const _AccountMenuButton({
    required this.compact,
    required this.displayName,
    required this.roleLabel,
    required this.onLogout,
    this.closeAfterTap = false,
  });

  final bool compact;
  final String displayName;
  final String roleLabel;
  final VoidCallback onLogout;
  final bool closeAfterTap;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: trText('Account'),
      position: PopupMenuPosition.over,
      offset: Offset(compact ? 64 : 0, -8),
      onSelected: (value) {
        if (closeAfterTap) Navigator.of(context).pop();
        switch (value) {
          case 'settings':
            context.go(RoutePaths.settings);
          case 'users':
            context.go(RoutePaths.users);
          case 'logout':
            onLogout();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          height: 64,
          child: Row(
            children: [
              _InitialsAvatar(name: displayName, size: 38),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    if (roleLabel.isNotEmpty)
                      Text(
                        roleLabel,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        PopupMenuDivider(height: 8),
        PopupMenuItem<String>(
          value: 'settings',
          height: 42,
          child: _MenuRow(
            icon: Icons.settings_outlined,
            label: trText('Settings'),
          ),
        ),
        PopupMenuItem<String>(
          value: 'users',
          height: 42,
          child: _MenuRow(icon: Icons.group_outlined, label: trText('Users')),
        ),
        PopupMenuDivider(height: 8),
        PopupMenuItem<String>(
          value: 'logout',
          height: 42,
          child: _MenuRow(
            icon: Icons.logout_rounded,
            label: trText('Sign out'),
          ),
        ),
      ],
      child: compact
          ? _RailIconSurface(
              compact: true,
              icon: Icons.menu_rounded,
              label: displayName,
              selected: false,
            )
          : Container(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  _InitialsAvatar(name: displayName, size: 34),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        if (roleLabel.isNotEmpty)
                          Text(
                            roleLabel,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.unfold_more_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ],
              ),
            ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 19, color: AppColors.textPrimary),
        SizedBox(width: 12),
        Text(label),
      ],
    );
  }
}

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({required this.name, this.size = 36});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: AppColors.muted, shape: BoxShape.circle),
      child: Text(
        initialsFromName(name),
        style: TextStyle(
          fontSize: size * 0.34,
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Shared visual for rail items: 48px circle, muted when selected/hovered.
class _RailIconSurface extends StatefulWidget {
  const _RailIconSurface({
    required this.compact,
    required this.icon,
    required this.label,
    required this.selected,
    this.locked = false,
    this.dense = false,
  });

  final bool compact;
  final IconData icon;
  final String label;
  final bool selected;
  final bool dense;

  /// Pro-only section on a Free company: shows a lock.
  final bool locked;

  @override
  State<_RailIconSurface> createState() => _RailIconSurfaceState();
}

class _RailIconSurfaceState extends State<_RailIconSurface> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final background = widget.selected
        ? AppColors.ink
        : _hovered
        ? AppColors.hover
        : AppColors.hover.withValues(alpha: 0);
    final foreground = widget.selected
        ? AppColors.onInk
        : AppColors.textPrimary;
    final surface = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1,
          duration: Duration(milliseconds: _pressed ? 90 : 240),
          curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
          child: AnimatedContainer(
            duration: _microInteractionDuration,
            curve: _microInteractionCurve,
            width: widget.compact ? 50 : double.infinity,
            height: widget.compact ? 50 : (widget.dense ? 44 : 52),
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 0 : (widget.dense ? 12 : 16),
            ),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: widget.compact
                ? AnimatedScale(
                    scale: _hovered && !widget.selected ? 1.1 : 1,
                    duration: _microInteractionDuration,
                    curve: Curves.easeOutBack,
                    child: Icon(widget.icon, size: 23, color: foreground),
                  )
                : Row(
                    children: [
                      AnimatedScale(
                        scale: _hovered && !widget.selected ? 1.1 : 1,
                        duration: _microInteractionDuration,
                        curve: Curves.easeOutBack,
                        child: Icon(
                          widget.icon,
                          size: widget.dense ? 19 : 22,
                          color: foreground,
                        ),
                      ),
                      AnimatedContainer(
                        duration: _microInteractionDuration,
                        curve: Curves.easeOutCubic,
                        width: _hovered && !widget.selected
                            ? (widget.dense ? 15 : 19)
                            : (widget.dense ? 12 : 16),
                      ),
                      Expanded(
                        child: Text(
                          widget.label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: foreground,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            fontSize: widget.dense ? 15 : 16,
                          ),
                        ),
                      ),
                      if (widget.locked)
                        Padding(
                          padding: EdgeInsets.only(
                            right: widget.selected ? 8 : 0,
                          ),
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: 16,
                            color: widget.selected
                                ? foreground
                                : AppColors.textMuted,
                          ),
                        ),
                      if (widget.selected)
                        AppPopIn(
                          trigger: widget.label,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: AppColors.navDot,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
    return widget.compact ? Center(child: surface) : surface;
  }
}

/// Floating white pill used in the top bar (Muse "☰ Chats" / "Invite").
class _TopbarPill extends StatefulWidget {
  const _TopbarPill({
    required this.child,
    this.onTap,
    this.circular = false,
    this.tooltip,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool circular;
  final String? tooltip;

  @override
  State<_TopbarPill> createState() => _TopbarPillState();
}

class _TopbarPillState extends State<_TopbarPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    Widget pill = MouseRegion(
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _microInteractionDuration,
          curve: _microInteractionCurve,
          height: 44,
          width: widget.circular ? 44 : null,
          padding: widget.circular
              ? EdgeInsets.zero
              : EdgeInsets.symmetric(horizontal: 16),
          // Text pills hug their content (centering would stretch them).
          alignment: widget.circular ? Alignment.center : null,
          decoration: BoxDecoration(
            color: _hovered ? AppColors.hover : AppColors.container,
            borderRadius: BorderRadius.circular(widget.circular ? 999 : 14),
            border: Border.all(color: AppColors.border),
          ),
          child: widget.child,
        ),
      ),
    );
    pill = AnimatedScale(
      scale: _hovered && widget.onTap != null ? 1.04 : 1,
      duration: _microInteractionDuration,
      curve: Curves.easeOutCubic,
      child: pill,
    );
    if (widget.tooltip != null) {
      pill = Tooltip(message: widget.tooltip!, child: pill);
    }
    return pill;
  }
}

class Topbar extends ConsumerWidget {
  Topbar({
    required this.title,
    this.activePath = '',
    this.sidebarExpanded = false,
    this.onMenuTap,
    this.onSearchTap,
    super.key,
  });

  final String title;
  final String activePath;
  final bool sidebarExpanded;
  final VoidCallback? onMenuTap;
  final VoidCallback? onSearchTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 1180;
    final mobile = width < 900;
    final pendingInvitesCount =
        ref.watch(pendingTeamInvitesCountProvider).value ?? 0;
    final sectionLabel = _navLabelForPath(activePath).isNotEmpty
        ? _navLabelForPath(activePath)
        : title;

    return Container(
      height: mobile ? 68 : 76,
      color: AppColors.background,
      padding: EdgeInsets.symmetric(horizontal: mobile ? 12 : 24),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _TopbarPill(
                onTap: onMenuTap,
                tooltip: mobile
                    ? null
                    : (sidebarExpanded
                          ? trText('Collapse menu')
                          : trText('Expand menu')),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.menu_rounded,
                      size: 20,
                      color: AppColors.textPrimary,
                    ),
                    SizedBox(width: 10),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: mobile ? 150 : 260,
                        ),
                        child: Text(
                          sectionLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(width: 10),
          if (!compact)
            _TopbarPill(
              onTap: onSearchTap,
              child: SizedBox(
                width: 300,
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        trText('Search'),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    _CommandPaletteShortcutHint(),
                  ],
                ),
              ),
            )
          else
            _TopbarPill(
              circular: true,
              onTap: onSearchTap,
              tooltip: trText('Search'),
              child: Icon(
                Icons.search_rounded,
                size: 20,
                color: AppColors.textPrimary,
              ),
            ),
          SizedBox(width: 10),
          if (!mobile) const TopbarUpgradeButton(),
          _TopbarPill(
            onTap: () {
              ref.invalidate(pendingTeamInvitesProvider);
              showAppDialog(
                context: context,
                builder: (_) => TeamInvitesDialog(),
              );
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      size: 21,
                      color: AppColors.textPrimary,
                    ),
                    if (pendingInvitesCount > 0)
                      Positioned(
                        right: -1,
                        top: -1,
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: AppColors.error,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.container,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (!mobile) ...[
                  SizedBox(width: 8),
                  Text(
                    pendingInvitesCount > 0
                        ? '${trText('Invitaciones')} · ${pendingInvitesCount > 99 ? '99+' : pendingInvitesCount}'
                        : trText('Invitations'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CommandPaletteShortcutHint extends StatelessWidget {
  _CommandPaletteShortcutHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(color: Colors.transparent),
      child: Text(
        '⌘K',
        style: TextStyle(
          color: AppColors.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class BreadCrumbs extends StatelessWidget {
  BreadCrumbs({required this.items, super.key});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      children: [
        for (var i = 0; i < items.length; i++)
          Text(
            i == items.length - 1 ? trText(items[i]) : '${trText(items[i])}  ›',
            style: TextStyle(
              color: i == items.length - 1
                  ? AppColors.textSecondary
                  : AppColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
      ],
    );
  }
}

/// Muse page header: big bold title, calm gray subtitle, pill actions.
/// Large headline that always ends with a period ("Welcome back.").
String headlineText(String value) {
  final t = value.trim();
  if (t.isEmpty) return t;
  final last = t[t.length - 1];
  return '.!?'.contains(last) ? t : '$t.';
}

const _bentoValueStyle = TextStyle(
  color: Colors.white,
  fontSize: 44,
  height: 1,
  fontWeight: FontWeight.w500,
  letterSpacing: -1.2,
);

/// Solid colour bento tile: white icon + title, big number, white caption.
class BentoTile extends StatelessWidget {
  const BentoTile({
    required this.color,
    required this.title,
    required this.value,
    this.icon,
    this.caption,
    this.onTap,
    this.minHeight = 168,
    this.countUp = true,
    super.key,
  });

  /// Animate the number in [value] counting up from zero.
  final bool countUp;
  final Color color;
  final String title;
  final String value;
  final IconData? icon;
  final String? caption;
  final VoidCallback? onTap;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: Colors.white, size: 20),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  trText(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: countUp
                ? AnimatedNumberText(value, style: _bentoValueStyle)
                : Text(value, style: _bentoValueStyle),
          ),
          if (caption != null && caption!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              trText(caption!),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.92),
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return AppHoverRise(child: tile);
    return AppPressable(onTap: onTap, child: tile);
  }
}

/// Colored rounded square with a white number (step badges).
class StepBadge extends StatelessWidget {
  const StepBadge(this.number, {this.color, this.size = 32, super.key});

  final int number;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color ?? AppColors.tileBlue,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        '$number',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.44,
        ),
      ),
    );
  }
}

/// Gray info note without border (lock icon + text).
class InfoNote extends StatelessWidget {
  const InfoNote({
    required this.text,
    this.icon = Icons.lock_outline_rounded,
    this.trailing,
    super.key,
  });

  final String text;
  final IconData icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final message = Row(
            children: [
              Icon(icon, size: 18, color: AppColors.textPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  trText(text),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
              ),
              if (trailing != null && box.maxWidth >= 440) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          );
          if (trailing == null || box.maxWidth >= 440) return message;
          // Narrow: the action goes under the text.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              message,
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerRight, child: trailing),
            ],
          );
        },
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  PageHeader({
    required this.title,
    required this.subtitle,
    this.actions,
    super.key,
  });

  final String title;
  final String subtitle;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < 900;
    final titleText = Text(
      headlineText(trText(title)),
      style: TextStyle(
        fontSize: mobile ? 34 : 52,
        fontWeight: FontWeight.w500,
        letterSpacing: mobile ? -1.0 : -1.8,
        height: 1.04,
        color: AppColors.textPrimary,
      ),
    );
    final subtitleText = subtitle.trim().isEmpty
        ? null
        : Text(
            trText(subtitle),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w400,
              fontSize: mobile ? 15 : 17,
              height: 1.4,
            ),
          );

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppStaggered(
          key: ValueKey('title-$title'),
          offset: const Offset(0, 18),
          child: titleText,
        ),
        if (subtitleText != null) ...[
          SizedBox(height: 12),
          AppStaggered(
            key: ValueKey('subtitle-$title'),
            index: 1,
            step: const Duration(milliseconds: 80),
            child: subtitleText,
          ),
        ],
      ],
    );
    Widget actionsWrap() => AppStaggered(
      key: ValueKey('actions-$title'),
      index: 2,
      step: const Duration(milliseconds: 80),
      offset: const Offset(0, 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: mobile ? WrapAlignment.start : WrapAlignment.end,
        children: actions!,
      ),
    );

    return Padding(
      padding: EdgeInsets.only(top: mobile ? 4 : 8, bottom: 12),
      child: mobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                if (actions != null) ...[SizedBox(height: 16), actionsWrap()],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: heading),
                if (actions != null) ...[
                  SizedBox(width: 16),
                  Flexible(
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: actionsWrap(),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

List<Widget> buildImportExportHeaderActions(
  BuildContext context, {
  required String entityLabel,
}) {
  final translatedEntityLabel = trText(entityLabel);
  return [
    OutlinedButton.icon(
      onPressed: () => ToastHelper.show(
        context,
        'Import for $translatedEntityLabel coming soon.',
      ),
      icon: Icon(Icons.file_upload_outlined),
      label: Text(trText('Import')),
    ),
    OutlinedButton.icon(
      onPressed: () => ToastHelper.show(
        context,
        'Export for $translatedEntityLabel coming soon.',
      ),
      icon: Icon(Icons.file_download_outlined),
      label: Text(trText('Export')),
    ),
  ];
}

class KpiStatCard extends StatelessWidget {
  KpiStatCard({
    required this.label,
    required this.value,
    required this.delta,
    this.color,
    this.icon,
    super.key,
  });

  final String label;
  final String value;
  final String delta;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return BentoTile(
      color: color ?? AppColors.tileBlue,
      icon: icon,
      title: label,
      value: value,
      caption: delta,
    );
  }
}

String? resolveContainerHelpText(String title) {
  final normalized = title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  const helpByTitle = <String, String>{
    'general settings':
        'Set the look of your documents: template, page size, fonts, colors and layout rules.',
    'cliente': 'Choose which customer details appear on the PDF.',
    'document design':
        'Visual identity and PDF layout settings, so every estimate and invoice looks consistent.',
    'apariencia': 'Configure the app theme.',
    'danger zone':
        'Irreversible actions. Review carefully before confirming anything here.',
    'company details':
        'Legal, tax and contact details used on your estimates and invoices.',
    'document defaults': 'Default text used on new estimates and invoices.',
    'localization': 'Set your time zone, date format and currency.',
    'taxes': 'Manage the sales tax rates applied to estimates and invoices.',
    'account summary': 'Account overview and company status.',
    'current activity':
        'How many customers, products, materials and documents you have. No usage limits.',
    'key indicators': 'Key financial health metrics at a glance.',
    'linked expense impact': 'Links expenses with the income they produced.',
    'scenarios and interpretation':
        'Compares conservative, base and growth scenarios.',
    'weekly pulse': 'Week-by-week trend to catch changes early.',
    'monthly close': 'Monthly results at a glance.',
    'operating projection':
        'Projected income, expenses and net result for the selected horizon, based on history.',
    'results table': 'Metrics and changes by period.',
    'total income': 'Total income for the selected period and how it changed.',
    'total expenses': 'Total expenses for the selected period.',
    'quick actions': 'Shortcuts for common tasks.',
    'priority estimates':
        'Estimates that need attention because of amount, age or status.',
    'top products by profit': 'Products that contribute the most profit.',
    'profit by customer':
        'Compares profit by customer to find your most valuable accounts.',
    'income concentration': 'Shows how much you depend on a few customers.',
    'latest income': 'Recent income.',
    'latest expenses': 'Recent expenses.',
    'profitable accepted estimates':
        'Accepted estimates with a positive margin.',
    'pdf preview': 'Preview the document before sharing it.',
    'customers':
        'Manage customers, billing and shipping addresses, payment terms and tax exemptions.',
    'vendors': 'Manage vendors, W-9 details and 1099 eligibility.',
    'products':
        'Products and services with prices, SKUs and taxability for estimates and invoices.',
    'materials':
        'Track materials, costs and units to price your work accurately.',
    'estimates': 'Follow each estimate from draft to acceptance.',
    'income entries': 'Payments received and other income, by category.',
    'expense entries':
        'Business expenses by Schedule C category, vendor and payment method.',
    'analytics': 'Historical metrics and projections in one place.',
  };
  return helpByTitle[normalized];
}

class ContainerHelpTooltip extends StatelessWidget {
  const ContainerHelpTooltip({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: trText(message),
      child: Icon(
        Icons.help_outline_rounded,
        size: 18,
        color: AppColors.textMuted,
      ),
    );
  }
}

/// Muse / call-card surface: white, large radius, hairline border and a soft
/// diffuse shadow. Titled cards get a header row separated by a hairline.
class SectionCard extends StatelessWidget {
  SectionCard({
    required this.child,
    this.title,
    this.titleIcon,
    this.trailing,
    this.headerBackgroundColor,
    super.key,
  });

  final Widget child;
  final String? title;
  final IconData? titleIcon;
  final Widget? trailing;
  final Color? headerBackgroundColor;

  @override
  Widget build(BuildContext context) {
    final helpText = title == null ? null : resolveContainerHelpText(title!);
    final hasHeaderDivider = title != null && headerBackgroundColor != null;

    Widget header() => Row(
      children: [
        if (titleIcon != null) ...[
          Icon(titleIcon, size: 20, color: AppColors.primary),
          SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            trText(title!),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 19,
              letterSpacing: -0.3,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        if (trailing != null) ...[
          SizedBox(width: 8),
          Flexible(
            child: Align(alignment: Alignment.centerRight, child: trailing!),
          ),
          if (helpText != null) SizedBox(width: 8),
        ],
        if (helpText != null) ContainerHelpTooltip(message: helpText),
      ],
    );

    return AppEntrance(
      offset: 12,
      child: _HoverSurface(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
          child: hasHeaderDivider
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(24, 22, 24, 18),
                      child: header(),
                    ),
                    Container(height: 1, color: AppColors.border),
                    Padding(padding: EdgeInsets.all(24), child: child),
                  ],
                )
              : Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title != null) ...[header(), SizedBox(height: 18)],
                      child,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// White card surface whose hairline darkens softly on hover.
class _HoverSurface extends StatefulWidget {
  const _HoverSurface({required this.child});

  final Widget child;

  @override
  State<_HoverSurface> createState() => _HoverSurfaceState();
}

class _HoverSurfaceState extends State<_HoverSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: AppColors.container,
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
          border: Border.all(
            color: _hovered
                ? (AppColors.isDark
                      ? AppColors.mutedStrong
                      : const Color(0xFFD2D2D2))
                : AppColors.border,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Soft inner panel (call-card transcript / player area).
class MusePanel extends StatelessWidget {
  const MusePanel({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.tone = MusePanelTone.neutral,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final MusePanelTone tone;

  @override
  Widget build(BuildContext context) {
    // Flat gray note: no tinted fills and no borders, whatever the tone.
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.isDark ? AppColors.muted : const Color(0xFFF2F2F2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

enum MusePanelTone { neutral, success, error }

/// iOS-style switch with the smooth native Cupertino spring animation.
class AppSwitch extends StatelessWidget {
  const AppSwitch({required this.value, this.onChanged, super.key});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: 0.82,
      child: CupertinoSwitch(
        value: value,
        onChanged: onChanged,
        activeTrackColor: AppColors.success,
        inactiveTrackColor: AppColors.mutedStrong,
      ),
    );
  }
}

/// Pill-shaped tab (Muse settings list / segmented selection).
class AppTabPill extends StatelessWidget {
  const AppTabPill({
    required this.label,
    required this.selected,
    this.onTap,
    this.icon,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        hoverDuration: const Duration(milliseconds: 240),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: _microInteractionDuration,
          curve: _microInteractionCurve,
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? AppColors.onInk : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 17,
                  color: selected ? AppColors.ink : AppColors.onInk,
                ),
                SizedBox(width: 8),
              ],
              Text(
                trText(label),
                style: TextStyle(
                  color: selected
                      ? AppColors.ink
                      : AppColors.onInk.withValues(alpha: 0.85),
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Muted track that hosts [AppTabPill]s (Muse "Available / Connected").
/// Dark tab track. On narrow screens it scrolls sideways and fades the edge
/// that has more tabs, so a cut-off tab reads as "swipe for more".
class AppTabTrack extends StatefulWidget {
  const AppTabTrack({required this.children, super.key});

  final List<Widget> children;

  @override
  State<AppTabTrack> createState() => _AppTabTrackState();
}

class _AppTabTrackState extends State<AppTabTrack> {
  final _controller = ScrollController();
  bool _moreLeft = false;
  bool _moreRight = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _update() {
    if (!mounted || !_controller.hasClients) return;
    final p = _controller.position;
    final left = p.pixels > 1;
    final right = p.pixels < p.maxScrollExtent - 1;
    if (left != _moreLeft || right != _moreRight) {
      setState(() {
        _moreLeft = left;
        _moreRight = right;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _update());
        return false;
      },
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        child: Row(mainAxisSize: MainAxisSize.min, children: widget.children),
      ),
    );
    return Container(
      padding: EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(14),
      ),
      child: (!_moreLeft && !_moreRight)
          ? track
          : ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => LinearGradient(
                colors: [
                  _moreLeft ? Colors.transparent : Colors.black,
                  Colors.black,
                  Colors.black,
                  _moreRight ? Colors.transparent : Colors.black,
                ],
                stops: [
                  0,
                  (28 / rect.width).clamp(0.0, 0.5),
                  1 - (28 / rect.width).clamp(0.0, 0.5),
                  1,
                ],
              ).createShader(rect),
              child: track,
            ),
    );
  }
}

class SearchField extends StatelessWidget {
  SearchField({
    required this.hint,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.readOnly = false,
    this.onTap,
    this.suffix,
    super.key,
  });

  final String hint;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool readOnly;
  final VoidCallback? onTap;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide.none,
    );
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      readOnly: readOnly,
      onTap: onTap,
      showCursor: !readOnly,
      style: TextStyle(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        prefixIcon: Padding(
          padding: EdgeInsets.only(left: 16, right: 8),
          child: Icon(
            Icons.search_rounded,
            size: 20,
            color: AppColors.textSecondary,
          ),
        ),
        hintText: trText(hint),
        prefixIconConstraints: BoxConstraints(minWidth: 44),
        suffixIcon: suffix == null
            ? null
            : Padding(padding: EdgeInsets.only(right: 12), child: suffix),
        suffixIconConstraints: BoxConstraints(minWidth: 0, minHeight: 0),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: pill,
        enabledBorder: pill,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: AppColors.ink, width: 1.5),
        ),
      ),
    );

    if (!readOnly) return field;

    return MouseRegion(cursor: SystemMouseCursors.click, child: field);
  }
}

class FilterBar extends StatelessWidget {
  FilterBar({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 600 || !box.hasBoundedWidth) {
          return Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: children,
          );
        }
        // Phones: search takes the full row, fixed-width filters share rows
        // two by two, and buttons/chips keep their natural size.
        final half = ((box.maxWidth - AppSpacing.sm) / 2).floorToDouble();
        final sized = [
          for (final child in children)
            if (child is SizedBox && child.width != null)
              SizedBox(
                key: child.key,
                width: child.child is SearchField || child.width! >= 280
                    ? box.maxWidth
                    : half,
                height: child.height,
                child: child.child,
              )
            else
              child,
        ];
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: sized,
        );
      },
    );
  }
}

class InlineEmptyMessage extends StatelessWidget {
  InlineEmptyMessage({this.message = 'No data to display.', super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Text(
          trText(message),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
            height: 1.45,
          ),
        ),
      ),
    );
  }
}

class EmptyFieldState extends StatelessWidget {
  EmptyFieldState({
    required this.message,
    required this.buttonLabel,
    required this.onPressed,
    this.hintText = 'No data.',
    super.key,
  });

  final String message;
  final String buttonLabel;
  final VoidCallback onPressed;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          enabled: false,
          decoration: InputDecoration(
            hintText: trText(hintText),
            helperText: trText(message),
            helperMaxLines: 3,
          ),
        ),
        SizedBox(height: 8),
        TextButton.icon(
          onPressed: onPressed,
          icon: Icon(Icons.add_rounded, size: 16),
          label: Text(trText(buttonLabel)),
        ),
      ],
    );
  }
}

class EmptyStateWidget extends StatelessWidget {
  EmptyStateWidget({
    required this.title,
    required this.subtitle,
    this.action,
    super.key,
  });

  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 56, horizontal: 16),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppPopIn(
                  child: AppFloat(
                    child: _MuseEmptyIcon(icon: Icons.inbox_outlined),
                  ),
                ),
                SizedBox(height: 20),
                Text(
                  trText(title),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 20,
                    letterSpacing: -0.2,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  trText(subtitle),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                if (action != null) ...[SizedBox(height: 20), action!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MuseEmptyIcon extends StatelessWidget {
  const _MuseEmptyIcon({required this.icon, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Icon(icon, size: 40, color: color ?? AppColors.primary);
  }
}

class ErrorStateWidget extends StatelessWidget {
  ErrorStateWidget({
    required this.message,
    required this.onRetry,
    this.details,
    super.key,
  });

  final String message;
  final VoidCallback onRetry;
  final String? details;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 48, horizontal: 16),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MuseEmptyIcon(
                  icon: Icons.error_outline_rounded,
                  color: AppColors.error,
                ),
                SizedBox(height: 20),
                Text(
                  trText('An error occurred'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 20,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  trText(message),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                if (details != null && details!.trim().isNotEmpty) ...[
                  SizedBox(height: 16),
                  MusePanel(
                    padding: EdgeInsets.all(14),
                    child: SelectableText(
                      details!,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
                SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: Icon(Icons.refresh_rounded, size: 18),
                  label: Text(trText('Retry')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LoadingStateWidget extends StatelessWidget {
  LoadingStateWidget({this.message, super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: 160),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.textSecondary,
              ),
            ),
            if (message != null) ...[
              SizedBox(height: 14),
              Text(
                trText(message!),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class LoadingSkeleton extends StatelessWidget {
  LoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SkeletonBox(
                  width: compact ? constraints.maxWidth : 300,
                  height: 52,
                  radius: 16,
                ),
                SkeletonBox(
                  width: compact ? constraints.maxWidth : 190,
                  height: 52,
                  radius: 16,
                ),
                SkeletonBox(
                  width: compact ? constraints.maxWidth : 190,
                  height: 52,
                  radius: 16,
                ),
              ],
            ),
            SizedBox(height: 14),
            SkeletonBox(height: 56, radius: 20),
            SizedBox(height: 12),
            for (var index = 0; index < 5; index++) ...[
              SkeletonBox(height: index == 0 ? 72 : 58, radius: 18),
              SizedBox(height: 10),
            ],
          ],
        );
      },
    );
  }
}

class SkeletonBox extends StatefulWidget {
  SkeletonBox({this.width, required this.height, this.radius = 14, super.key});

  final double? width;
  final double height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 920),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = Tween<double>(
      begin: 0.46,
      end: 0.94,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    return FadeTransition(
      opacity: animation,
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: AppColors.border,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

class ConfirmDialog extends StatefulWidget {
  ConfirmDialog({
    required this.title,
    required this.message,
    this.onConfirmAsync,
    this.dependencyEntityType,
    this.dependencyIds = const <String>[],
    super.key,
  });

  final String title;
  final String message;
  final Future<void> Function()? onConfirmAsync;
  final String? dependencyEntityType;
  final List<String> dependencyIds;

  @override
  State<ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<ConfirmDialog> {
  bool _isSubmitting = false;
  bool _isLoadingDependencies = false;
  String _dependencyMessage = '';

  @override
  void initState() {
    super.initState();
    _loadDependencies();
  }

  Future<void> _loadDependencies() async {
    final entityType = widget.dependencyEntityType?.trim();
    if (entityType == null ||
        entityType.isEmpty ||
        widget.dependencyIds.isEmpty) {
      return;
    }

    setState(() => _isLoadingDependencies = true);
    try {
      final dependencies = await fetchDeleteDependencies(
        entityType: entityType,
        ids: widget.dependencyIds,
      );
      if (!mounted) return;
      setState(() {
        _dependencyMessage = buildDeleteDependencyMessage(dependencies);
        _isLoadingDependencies = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingDependencies = false);
    }
  }

  Future<void> _handleConfirm() async {
    if (_isSubmitting) return;
    if (widget.onConfirmAsync == null) {
      Navigator.of(context).pop(true);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await widget.onConfirmAsync!.call();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDependencyMessage = _dependencyMessage.trim().isNotEmpty;

    return AlertDialog(
      title: Text(trText(widget.title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trText(widget.message)),
          if (_isLoadingDependencies || hasDependencyMessage) ...[
            SizedBox(height: 12),
            MusePanel(
              padding: EdgeInsets.all(14),
              child: _isLoadingDependencies
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            trText(
                              'Checking linked records before deleting...',
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text(_dependencyMessage),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: _isSubmitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: Text(trText('Cancel')),
        ),
        ElevatedButton(
          onPressed: _isLoadingDependencies ? null : _handleConfirm,
          child: _isSubmitting
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(trText('Confirm')),
        ),
      ],
    );
  }
}

Future<bool> showDeleteConfirmation(
  BuildContext context, {
  required String entityLabel,
  String? title,
  String? message,
  Future<void> Function()? onConfirmAsync,
  String? dependencyEntityType,
  List<String> dependencyIds = const <String>[],
}) async {
  final translatedEntityLabel = trText(entityLabel);
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (_) => ConfirmDialog(
      title: title ?? 'Delete $translatedEntityLabel',
      message:
          message ??
          'Are you sure you want to delete this $translatedEntityLabel?',
      onConfirmAsync: onConfirmAsync,
      dependencyEntityType: dependencyEntityType,
      dependencyIds: dependencyIds,
    ),
  );
  return confirmed ?? false;
}

/// Two form fields side by side; stacked on phones so neither gets cramped.
class ResponsiveFieldPair extends StatelessWidget {
  const ResponsiveFieldPair({
    required this.first,
    required this.second,
    this.breakpoint = 420,
    super.key,
  });

  final Widget first;
  final Widget second;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 12), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

/// Cancel + primary action at the bottom of a form. Right-aligned on wide
/// screens; on phones both buttons share the full width.
class FormFooterActions extends StatelessWidget {
  const FormFooterActions({
    required this.cancel,
    required this.primary,
    super.key,
  });

  final Widget cancel;
  final Widget primary;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 480) {
          return Row(
            children: [
              Expanded(child: SizedBox(height: 48, child: cancel)),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: SizedBox(height: 48, child: primary)),
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [cancel, const SizedBox(width: 10), primary],
        );
      },
    );
  }
}

class ModalBase extends StatelessWidget {
  ModalBase({
    required this.title,
    required this.child,
    this.showCloseButton = true,
    super.key,
  });

  final String title;
  final Widget child;
  final bool showCloseButton;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final maxHeight = size.height * 0.94;
    final minHeight = size.height < 760
        ? size.height * 0.86
        : size.height * 0.82;
    final maxWidth = size.width * 0.94;
    final minWidth = size.width < 1200 ? size.width * 0.9 : size.width * 0.84;
    // Phones: the form takes the whole screen.
    final phone = size.width < 600;
    return Dialog(
      insetPadding: phone ? EdgeInsets.zero : EdgeInsets.all(16),
      backgroundColor: AppColors.container,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          phone ? 0 : AppSpacing.dialogRadius,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: phone
            ? BoxConstraints.tight(size)
            : BoxConstraints(
                minWidth: minWidth.clamp(340.0, 1240.0).toDouble(),
                maxWidth: maxWidth.clamp(980.0, 1480.0).toDouble(),
                minHeight: minHeight.clamp(420.0, 980.0).toDouble(),
                maxHeight: maxHeight,
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: phone
                  ? EdgeInsets.fromLTRB(
                      16,
                      12 + MediaQuery.paddingOf(context).top,
                      8,
                      12,
                    )
                  : EdgeInsets.fromLTRB(28, 22, 18, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      trText(title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: phone ? 22 : 28,
                        letterSpacing: -0.4,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (showCloseButton)
                    _HoverCircleButton(
                      onTap: () => Navigator.of(context).pop(),
                      icon: Icons.close_rounded,
                      size: 38,
                      iconSize: 19,
                      baseColor: Colors.transparent,
                      hoverColor: AppColors.hover,
                      baseIconColor: AppColors.textPrimary,
                      hoverIconColor: AppColors.textPrimary,
                    ),
                ],
              ),
            ),
            Container(height: 1, color: AppColors.border),
            Expanded(
              child: Padding(
                padding: phone
                    ? EdgeInsets.fromLTRB(
                        16,
                        14,
                        16,
                        12 + MediaQuery.paddingOf(context).bottom,
                      )
                    : EdgeInsets.fromLTRB(28, 20, 28, 24),
                child: FocusTraversalGroup(
                  policy: WidgetOrderTraversalPolicy(),
                  child: SizedBox.expand(child: child),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SideDrawerForm extends StatelessWidget {
  SideDrawerForm({required this.title, required this.child, super.key});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      width: 560,
      child: SafeArea(
        child: FocusTraversalGroup(
          policy: WidgetOrderTraversalPolicy(),
          child: SectionCard(title: trText(title), child: child),
        ),
      ),
    );
  }
}

class FormFieldWrapper extends StatelessWidget {
  FormFieldWrapper({required this.label, required this.child, super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          trText(label),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: AppColors.textSecondary,
          ),
        ),
        SizedBox(height: 6),
        child,
      ],
    );
  }
}

class CurrencyInput extends StatelessWidget {
  CurrencyInput({
    required this.controller,
    this.label = 'Amount',
    this.focusNode,
    this.textInputAction,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return FormFieldWrapper(
      label: label,
      child: TextFormField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: TextInputType.numberWithOptions(decimal: true),
        textInputAction: textInputAction,
        onFieldSubmitted: onSubmitted,
        inputFormatters: const [
          NumericTextInputFormatter(
            useGrouping: true,
            maxDecimalDigits: 2,
            moneyInputBehavior: true,
          ),
        ],
        decoration: InputDecoration(
          hintText: '0.00',
          suffixText: currentCurrencyCode(),
        ),
      ),
    );
  }
}

class DatePickerField extends StatelessWidget {
  DatePickerField({
    required this.label,
    required this.value,
    required this.onTap,
    super.key,
  });

  final String label;
  final DateTime value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FormFieldWrapper(
      label: label,
      child: InkWell(
        hoverDuration: const Duration(milliseconds: 240),
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(),
          child: Text(formatAppDate(value)),
        ),
      ),
    );
  }
}

Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? currentDate,
  Locale? locale,
  String? helpText,
  String? cancelText,
  String? confirmText,
}) {
  final baseTheme = Theme.of(context);
  final scheme = baseTheme.colorScheme;

  return showDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    currentDate: currentDate,
    locale: locale,
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
    builder: (context, child) {
      final themed = baseTheme.copyWith(
        datePickerTheme: baseTheme.datePickerTheme.copyWith(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: scheme.outline.withValues(alpha: 0.65)),
          ),
          headerBackgroundColor: scheme.surface,
          headerForegroundColor: scheme.onSurface,
          dayForegroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.onPrimary;
            }
            return scheme.onSurface;
          }),
          dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.primary;
            }
            return null;
          }),
          todayBorder: BorderSide(color: scheme.primary, width: 1.4),
          todayForegroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.onPrimary;
            }
            return scheme.primary;
          }),
          yearForegroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.onPrimary;
            }
            return scheme.onSurface;
          }),
          yearBackgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.primary;
            }
            return null;
          }),
        ),
      );

      return Theme(data: themed, child: child ?? const SizedBox.shrink());
    },
  );
}

class SelectField<T> extends StatelessWidget {
  SelectField({
    required this.label,
    required this.value,
    required this.options,
    this.onChanged,
    this.labelOf,
    super.key,
  });

  final String label;
  final T value;
  final List<T> options;
  final ValueChanged<T?>? onChanged;

  /// Visible label of each option. Defaults to the enum name or the text.
  final String Function(T option)? labelOf;

  String _label(T option) {
    if (labelOf != null) return labelOf!(option);
    if (option is Enum) return trText(option.name);
    return trText(option.toString());
  }

  @override
  Widget build(BuildContext context) {
    // If the selected option no longer exists (e.g. a customer was deleted),
    // show the first one instead of breaking the dropdown.
    final effectiveValue = options.contains(value)
        ? value
        : (options.isEmpty ? null : options.first);
    return FormFieldWrapper(
      label: label,
      child: AppSearchableDropdown<T>(
        value: effectiveValue,
        options: options,
        labelOf: _label,
        searchable: options.length > 7,
        onChanged: onChanged == null ? null : (v) => onChanged!(v),
      ),
    );
  }
}

/// Standard date filter options for lists.
const String dateFilterAll = 'All dates';
const List<String> dateFilterOptions = [
  dateFilterAll,
  'Today',
  'Last 7 days',
  'Last 30 days',
  'Last 60 days',
  'Last 90 days',
  'This month',
  'This year',
];

/// True when [date] falls inside the range picked in [option].
bool matchesDateFilter(DateTime date, String option) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  switch (option) {
    case 'Today':
      return day == today;
    case 'Last 7 days':
      return !day.isBefore(today.subtract(Duration(days: 6)));
    case 'Last 30 days':
      return !day.isBefore(today.subtract(Duration(days: 29)));
    case 'Last 60 days':
      return !day.isBefore(today.subtract(Duration(days: 59)));
    case 'Last 90 days':
      return !day.isBefore(today.subtract(Duration(days: 89)));
    case 'This month':
      return day.year == today.year && day.month == today.month;
    case 'This year':
      return day.year == today.year;
    default:
      return true;
  }
}

/// "No filter" sentinel for selects with dynamic options (ids).
const String filterAllId = '__todos__';

class MultiSelectField extends StatelessWidget {
  MultiSelectField({
    required this.label,
    required this.options,
    required this.selected,
    super.key,
  });

  final String label;
  final List<String> options;
  final List<String> selected;

  @override
  Widget build(BuildContext context) {
    return FormFieldWrapper(
      label: label,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: options
            .map(
              (option) => FilterChip(
                selected: selected.contains(option),
                label: Text(trText(option)),
                onSelected: (_) {},
              ),
            )
            .toList(),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  StatusBadge({required this.status, super.key});

  final DocumentStatus status;

  @override
  Widget build(BuildContext context) {
    final style = (documentStatusColor(status), status.label);

    return Container(
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(color: Colors.transparent),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppPopIn(
            trigger: status,
            child: AnimatedContainer(
              duration: _microInteractionDuration,
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: style.$1,
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
          ),
          SizedBox(width: 7),
          Flexible(
            child: Text(
              trText(style.$2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PdfPreviewCard extends StatelessWidget {
  PdfPreviewCard({required this.folio, super.key});

  final String folio;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'PDF preview',
      child: SizedBox(
        height: 230,
        child: MusePanel(
          child: Center(
            child: Text(
              'Document $folio',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
          ),
        ),
      ),
    );
  }
}

class ChartCard extends StatelessWidget {
  ChartCard({required this.title, required this.child, super.key});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: title,
      child: SizedBox(height: 250, child: child),
    );
  }
}

class RowActionMenu extends StatelessWidget {
  RowActionMenu({required this.actions, this.onSelected, super.key});

  final List<PopupMenuEntry<String>> actions;
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      itemBuilder: (_) => actions,
      onSelected: onSelected,
      tooltip: 'More actions',
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      offset: Offset(0, 6),
      child: _HoverCircleButton(
        onTap: null,
        icon: Icons.more_horiz_rounded,
        size: 34,
        iconSize: 20,
        baseColor: Colors.transparent,
        hoverColor: AppColors.hover,
        baseIconColor: AppColors.textSecondary,
        hoverIconColor: AppColors.textPrimary,
      ),
    );
  }
}

class PaginationWidget extends StatelessWidget {
  PaginationWidget({
    required this.page,
    required this.totalPages,
    required this.onChanged,
    super.key,
  });

  final int page;
  final int totalPages;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton(
          onPressed: page <= 1 ? null : () => onChanged(1),
          icon: Icon(Icons.first_page_rounded, size: 20),
        ),
        IconButton(
          onPressed: page <= 1 ? null : () => onChanged(page - 1),
          icon: Icon(Icons.chevron_left_rounded, size: 20),
        ),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          margin: EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: AppColors.muted,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '${trText('Page')} $page / $totalPages',
            style: TextStyle(
              fontWeight: FontWeight.w500,
              fontSize: 13,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        IconButton(
          onPressed: page >= totalPages ? null : () => onChanged(page + 1),
          icon: Icon(Icons.chevron_right_rounded, size: 20),
        ),
        IconButton(
          onPressed: page >= totalPages ? null : () => onChanged(totalPages),
          icon: Icon(Icons.last_page_rounded, size: 20),
        ),
      ],
    );
  }
}

class AppDataTable extends StatelessWidget {
  AppDataTable({
    required this.columns,
    required this.rows,
    this.title,
    this.trailing,
    this.toolbar,
    this.emptyTitle = 'No records to display.',
    this.emptySubtitle = 'Adjust the range or add data to see activity.',
    super.key,
  });

  final List<DataColumn> columns;
  final List<DataRow> rows;
  final String? title;
  final Widget? trailing;
  final Widget? toolbar;
  final String emptyTitle;
  final String emptySubtitle;

  /// Phones show one card per row once the table has more than three data
  /// columns (small summary tables still fit as a table).
  bool get _useCards =>
      columns
          .where((c) => !_isCheckboxColumn(c) && !_isActionsColumn(c))
          .length >
      3;

  @override
  Widget build(BuildContext context) {
    // Phones: the row cards stand on their own, without the outer card.
    if (rows.isNotEmpty &&
        _useCards &&
        MediaQuery.sizeOf(context).width < 600) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null || trailing != null) ...[
            Row(
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      trText(title!),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (trailing != null) trailing!,
              ],
            ),
            SizedBox(height: 12),
          ],
          if (toolbar != null) ...[toolbar!, SizedBox(height: 12)],
          _MobileTableCards(columns: columns, rows: rows),
        ],
      );
    }
    return SectionCard(
      title: title,
      trailing: trailing,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (toolbar != null) ...[toolbar!, SizedBox(height: 12)],
          if (rows.isEmpty)
            _InlineEmptyTableState(title: emptyTitle, subtitle: emptySubtitle)
          else
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 600 && _useCards) {
                  return _MobileTableCards(columns: columns, rows: rows);
                }
                final columnCount = columns.isEmpty ? 1 : columns.length;
                const horizontalMargin = 10.0;
                const columnSpacing = 14.0;
                final availableWidth =
                    constraints.maxWidth - (horizontalMargin * 2);
                final cellsWidth =
                    availableWidth - (columnSpacing * (columnCount - 1));
                // Narrow summary tables: the name column gets more room and
                // the value columns share the rest.
                final narrow = constraints.maxWidth < 600 && columnCount >= 2;
                final firstCellWidth = narrow
                    ? (cellsWidth * 0.42).clamp(96.0, 220.0).toDouble()
                    : null;
                final baseCellWidth = narrow
                    ? ((cellsWidth - firstCellWidth!) / (columnCount - 1))
                          .clamp(56.0, 180.0)
                          .toDouble()
                    : (cellsWidth / columnCount).clamp(84.0, 180.0).toDouble();
                final normalizedRows = rows
                    .asMap()
                    .entries
                    .map(
                      (e) => _normalizeDataRow(
                        e.value,
                        rowIndex: e.key,
                        columnCount: columnCount,
                        baseCellWidth: baseCellWidth,
                        firstCellWidth: firstCellWidth,
                        lastIsActions: _isActionsColumn(columns.last),
                      ),
                    )
                    .toList(growable: false);

                return ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.radius),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: DataTable(
                        headingRowHeight: 44,
                        // Rows open on tap; selection uses the explicit
                        // checkbox column, so no automatic one.
                        showCheckboxColumn: false,
                        columns: columns,
                        rows: normalizedRows,
                        horizontalMargin: horizontalMargin,
                        columnSpacing: columnSpacing,
                        dividerThickness: 1,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

String _columnLabel(DataColumn column) {
  final label = column.label;
  if (label is Text) return label.data ?? '';
  return '';
}

bool _isCheckboxColumn(DataColumn column) => column.label is Checkbox;

bool _isActionsColumn(DataColumn column) {
  final label = _columnLabel(column).trim().toLowerCase();
  return label == 'actions' || label == trText('Actions').toLowerCase();
}

/// Phone layout of [AppDataTable]: one card per row. The first data column
/// is the card title, the checkbox and actions sit in its header and the
/// other columns become label/value pairs in two columns.
class _MobileTableCards extends StatelessWidget {
  const _MobileTableCards({required this.columns, required this.rows});

  final List<DataColumn> columns;
  final List<DataRow> rows;

  @override
  Widget build(BuildContext context) {
    final checkboxIndex = columns.indexWhere(_isCheckboxColumn);
    final actionsIndex = columns.lastIndexWhere(_isActionsColumn);
    final titleIndex = List.generate(columns.length, (i) => i).firstWhere(
      (i) => i != checkboxIndex && i != actionsIndex,
      orElse: () => 0,
    );
    final selectAll = checkboxIndex >= 0
        ? columns[checkboxIndex].label as Checkbox
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selectAll != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                selectAll,
                const SizedBox(width: 4),
                Text(
                  trText('Select all'),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 10),
          AppStaggered(
            index: r,
            step: const Duration(milliseconds: 35),
            duration: const Duration(milliseconds: 360),
            offset: const Offset(0, 8),
            child: _card(
              rows[r],
              checkboxIndex: checkboxIndex,
              actionsIndex: actionsIndex,
              titleIndex: titleIndex,
            ),
          ),
        ],
      ],
    );
  }

  Widget _card(
    DataRow row, {
    required int checkboxIndex,
    required int actionsIndex,
    required int titleIndex,
  }) {
    final cells = row.cells;
    Widget? cellAt(int i) => i >= 0 && i < cells.length ? cells[i].child : null;
    final fields = <int>[
      for (var i = 0; i < cells.length && i < columns.length; i++)
        if (i != checkboxIndex && i != actionsIndex && i != titleIndex) i,
    ];
    final onTap = row.onSelectChanged == null
        ? null
        : () => row.onSelectChanged!(!row.selected);

    return Material(
      color: row.selected ? AppColors.hover : AppColors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: row.onLongPress,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (cellAt(checkboxIndex) != null) ...[
                    SizedBox(width: 36, child: cellAt(checkboxIndex)),
                    const SizedBox(width: 4),
                  ] else
                    const SizedBox(width: 4),
                  Expanded(
                    child: DefaultTextStyle.merge(
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: cellAt(titleIndex) ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                  if (cellAt(actionsIndex) != null) cellAt(actionsIndex)!,
                ],
              ),
              if (fields.isNotEmpty) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(left: 4, right: 6),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final half = ((box.maxWidth - 14) / 2).floorToDouble();
                      return Wrap(
                        spacing: 14,
                        runSpacing: 10,
                        children: [
                          for (final i in fields)
                            SizedBox(
                              width: half,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _columnLabel(columns[i]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  DefaultTextStyle.merge(
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.5),
                                    child: cells[i].child,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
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

DataRow _normalizeDataRow(
  DataRow row, {
  required int rowIndex,
  required int columnCount,
  required double baseCellWidth,
  double? firstCellWidth,
  bool lastIsActions = true,
}) {
  return DataRow(
    key: row.key,
    selected: row.selected,
    onSelectChanged: row.onSelectChanged,
    onLongPress: row.onLongPress,
    color:
        row.color ??
        WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.hovered) ? AppColors.hover : null,
        ),
    mouseCursor: row.mouseCursor,
    cells: row.cells
        .asMap()
        .entries
        .map(
          (entry) => _normalizeDataCell(
            entry.value,
            rowIndex: rowIndex,
            columnIndex: entry.key,
            columnCount: columnCount,
            baseCellWidth: baseCellWidth,
            firstCellWidth: firstCellWidth,
            lastIsActions: lastIsActions,
          ),
        )
        .toList(growable: false),
  );
}

DataCell _normalizeDataCell(
  DataCell cell, {
  required int rowIndex,
  required int columnIndex,
  required int columnCount,
  required double baseCellWidth,
  double? firstCellWidth,
  bool lastIsActions = true,
}) {
  // Only the actions column is narrow; a last column with values (amounts)
  // keeps the normal width.
  final isLastColumn = lastIsActions && columnIndex == columnCount - 1;
  final child = isLastColumn
      ? SizedBox(
          width: 44,
          child: Align(alignment: Alignment.centerLeft, child: cell.child),
        )
      : _normalizeDataCellChild(
          cell.child,
          maxWidth: columnIndex == 0 && firstCellWidth != null
              ? firstCellWidth
              : baseCellWidth,
        );

  return DataCell(
    // Rows cascade in on first build (first ~14 rows; later ones appear
    // together).
    AppStaggered(
      index: rowIndex,
      step: const Duration(milliseconds: 35),
      duration: const Duration(milliseconds: 360),
      offset: const Offset(0, 8),
      child: child,
    ),
    placeholder: cell.placeholder,
    showEditIcon: cell.showEditIcon,
    onTap: cell.onTap,
    onDoubleTap: cell.onDoubleTap,
    onLongPress: cell.onLongPress,
    onTapCancel: cell.onTapCancel,
    onTapDown: cell.onTapDown,
  );
}

Widget _normalizeDataCellChild(Widget child, {required double maxWidth}) {
  if (child is Checkbox) {
    return SizedBox(width: 40, child: child);
  }

  if (child is Text) {
    return SizedBox(
      width: maxWidth,
      child: Text(
        child.data ?? '',
        key: child.key,
        style: child.style,
        strutStyle: child.strutStyle,
        textAlign: child.textAlign,
        textDirection: child.textDirection,
        locale: child.locale,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textScaler: child.textScaler,
        maxLines: 1,
        semanticsLabel: child.semanticsLabel,
        textWidthBasis: child.textWidthBasis,
        textHeightBehavior: child.textHeightBehavior,
        selectionColor: child.selectionColor,
      ),
    );
  }

  if (child is Row) {
    return SizedBox(
      width: maxWidth,
      child: Row(
        key: child.key,
        mainAxisAlignment: child.mainAxisAlignment,
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: child.crossAxisAlignment,
        textDirection: child.textDirection,
        verticalDirection: child.verticalDirection,
        textBaseline: child.textBaseline,
        children: child.children
            .map(
              (rowChild) => rowChild is Text
                  ? Flexible(
                      child: Text(
                        rowChild.data ?? '',
                        key: rowChild.key,
                        style: rowChild.style,
                        strutStyle: rowChild.strutStyle,
                        textAlign: rowChild.textAlign,
                        textDirection: rowChild.textDirection,
                        locale: rowChild.locale,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        textScaler: rowChild.textScaler,
                        maxLines: 1,
                        semanticsLabel: rowChild.semanticsLabel,
                        textWidthBasis: rowChild.textWidthBasis,
                        textHeightBehavior: rowChild.textHeightBehavior,
                        selectionColor: rowChild.selectionColor,
                      ),
                    )
                  : rowChild,
            )
            .toList(growable: false),
      ),
    );
  }

  // Any other cell content (two-line columns, custom widgets): its texts stay
  // on one line with an ellipsis, so a long email or name can never grow the
  // cell past the fixed row height.
  return SizedBox(
    width: maxWidth,
    child: Align(
      alignment: Alignment.centerLeft,
      child: DefaultTextStyle.merge(
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        child: child,
      ),
    ),
  );
}

class TableSelectionToolbar extends StatelessWidget {
  TableSelectionToolbar({
    required this.count,
    required this.entityLabel,
    required this.onClear,
    required this.onDelete,
    this.onEdit,
    this.pluralLabel,
    super.key,
  });

  final int count;
  final String entityLabel;
  final String? pluralLabel;
  final VoidCallback onClear;
  final VoidCallback onDelete;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final singular = trText(entityLabel);
    final plural = trText(pluralLabel ?? '${entityLabel}s');
    final label = count == 1
        ? '1 $singular selected'
        : '$count $plural selected';

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.onInk,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onEdit != null)
            _InkToolbarButton(
              onTap: onEdit!,
              icon: Icons.edit_outlined,
              label: trText('Edit'),
            ),
          _InkToolbarButton(
            onTap: onDelete,
            icon: Icons.delete_outline_rounded,
            label: trText('Delete'),
          ),
          _InkToolbarButton(
            onTap: onClear,
            icon: Icons.close_rounded,
            label: trText('Clear'),
          ),
        ],
      ),
    );
  }
}

class _InkToolbarButton extends StatelessWidget {
  const _InkToolbarButton({
    required this.onTap,
    required this.icon,
    required this.label,
  });

  final VoidCallback onTap;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.onInk.withValues(alpha: 0.10),
      shape: StadiumBorder(),
      child: InkWell(
        hoverDuration: const Duration(milliseconds: 240),
        onTap: onTap,
        customBorder: StadiumBorder(),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: AppColors.onInk),
              SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: AppColors.onInk,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineEmptyTableState extends StatelessWidget {
  _InlineEmptyTableState({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      child: Column(
        children: [
          AppFloat(
            child: Icon(
              Icons.insights_outlined,
              size: 32,
              color: AppColors.primary,
            ),
          ),
          SizedBox(height: 14),
          Text(
            trText(title),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
          SizedBox(height: 4),
          Text(
            trText(subtitle),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends ConsumerWidget {
  _NavItem({
    required this.entry,
    required this.compact,
    required this.selected,
    required this.showCreate,
    this.closeAfterTap = false,
    this.dense = false,
  });

  final (String label, IconData icon, String path) entry;
  final bool compact;

  /// Item inside a group: shorter row, smaller icon.
  final bool dense;
  final bool selected;
  final bool showCreate;
  final bool closeAfterTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void go() {
      if (closeAfterTap) Navigator.of(context).pop();
      if (!context.mounted) return;
      context.go(entry.$3);
    }

    final lockedFeature = switch (entry.$3) {
      RoutePaths.reports => ProFeature.reports,
      RoutePaths.analytics => ProFeature.analytics,
      _ => null,
    };
    final locked = lockedFeature != null && ref.watch(isProProvider) == false;
    final surface = GestureDetector(
      onTap: go,
      child: _RailIconSurface(
        compact: compact,
        icon: entry.$2,
        label: entry.$1,
        selected: selected,
        locked: locked,
        dense: dense,
      ),
    );

    if (compact) {
      return Tooltip(
        message: entry.$1,
        waitDuration: Duration(milliseconds: 600),
        verticalOffset: 30,
        child: surface,
      );
    }

    return surface;
  }

  // ignore: unused_element
  Widget _legacyCreateOverlay(BuildContext context, Widget surface) {
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        surface,
        Padding(
          padding: EdgeInsets.only(right: 8),
          child: _HoverCircleButton(
            onTap: () {
              if (closeAfterTap) Navigator.of(context).pop();
              context.go('${entry.$3}?create=1');
            },
            icon: Icons.add_rounded,
            size: 26,
            iconSize: 16,
            baseColor: Colors.transparent,
            hoverColor: AppColors.container,
            baseIconColor: AppColors.textMuted,
            hoverIconColor: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// Collapsible sidebar group (e.g. "Sales" with Estimates, Invoices and
/// Customers). Opens by itself when it holds the current page.
class _NavGroup extends ConsumerWidget {
  const _NavGroup({
    required this.label,
    required this.icon,
    required this.items,
    required this.activePath,
    this.closeAfterTap = false,
  });

  final String label;
  final IconData icon;
  final List<int> items;
  final String activePath;
  final bool closeAfterTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final holdsActive = items.any(
      (i) => activePath.startsWith(appNavEntries[i].$3),
    );
    final override = ref.watch(navGroupOverridesProvider)[label];
    final expanded = override ?? holdsActive;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _NavGroupHeader(
            label: label,
            icon: icon,
            expanded: expanded,
            // Closed group with the current page inside: mark it.
            holdsActive: holdsActive && !expanded,
            onTap: () => ref
                .read(navGroupOverridesProvider.notifier)
                .set(label, !expanded),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.only(left: 26, top: 2),
                    child: Container(
                      padding: const EdgeInsets.only(left: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: AppColors.border, width: 1.5),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final i in items)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: _NavItem(
                                entry: appNavEntries[i],
                                compact: false,
                                dense: true,
                                selected: activePath.startsWith(
                                  appNavEntries[i].$3,
                                ),
                                showCreate: creatablePaths.contains(
                                  appNavEntries[i].$3,
                                ),
                                closeAfterTap: closeAfterTap,
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _NavGroupHeader extends StatefulWidget {
  const _NavGroupHeader({
    required this.label,
    required this.icon,
    required this.expanded,
    required this.holdsActive,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool expanded;
  final bool holdsActive;
  final VoidCallback onTap;

  @override
  State<_NavGroupHeader> createState() => _NavGroupHeaderState();
}

class _NavGroupHeaderState extends State<_NavGroupHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final strong = widget.holdsActive;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          expanded: widget.expanded,
          label: trText(widget.label),
          child: AnimatedContainer(
            duration: _microInteractionDuration,
            curve: _microInteractionCurve,
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: _hovered
                  ? AppColors.hover
                  : AppColors.hover.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 22, color: AppColors.textPrimary),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    trText(widget.label),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (strong) ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: AppColors.navDot,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                AnimatedRotation(
                  turns: widget.expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Phone tab bar: the four most used sections plus "More", which opens the
/// full menu. Every slot has the same width, so nothing is cut off.
class _MobileBottomNavigation extends ConsumerWidget {
  _MobileBottomNavigation({required this.activePath, required this.onMore});

  final String activePath;
  final VoidCallback onMore;

  static const _tabs = <int>[0, 1, 2, 5];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inTabs = _tabs.any((i) => activePath.startsWith(appNavEntries[i].$3));
    return Container(
      decoration: BoxDecoration(
        color: AppColors.container,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                for (final index in _tabs)
                  Expanded(
                    child: _MobileTab(
                      icon: appNavEntries[index].$2,
                      label: appNavEntries[index].$1,
                      selected: activePath.startsWith(appNavEntries[index].$3),
                      onTap: () {
                        if (!context.mounted) return;
                        context.go(appNavEntries[index].$3);
                      },
                    ),
                  ),
                Expanded(
                  child: _MobileTab(
                    icon: Icons.menu_rounded,
                    label: 'More',
                    selected: !inTabs,
                    onTap: onMore,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileTab extends StatelessWidget {
  const _MobileTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      onTap: onTap,
      child: Semantics(
        button: true,
        selected: selected,
        label: trText(label),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: _microInteractionDuration,
              curve: _microInteractionCurve,
              width: 44,
              height: 30,
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.ink
                    : AppColors.ink.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 20,
                color: selected ? AppColors.onInk : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              trText(label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HoverCircleButton extends StatefulWidget {
  _HoverCircleButton({
    required this.onTap,
    required this.icon,
    required this.baseColor,
    required this.hoverColor,
    required this.baseIconColor,
    required this.hoverIconColor,
    this.size = 34,
    this.iconSize = 18,
  });

  final VoidCallback? onTap;
  final IconData icon;
  final Color baseColor;
  final Color hoverColor;
  final Color baseIconColor;
  final Color hoverIconColor;
  final double size;
  final double iconSize;

  @override
  State<_HoverCircleButton> createState() => _HoverCircleButtonState();
}

class _HoverCircleButtonState extends State<_HoverCircleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final surface = AnimatedContainer(
      duration: _microInteractionDuration,
      curve: _microInteractionCurve,
      width: widget.size,
      height: widget.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _hovered ? widget.hoverColor : widget.baseColor,
        shape: BoxShape.circle,
      ),
      child: Icon(
        widget.icon,
        size: widget.iconSize,
        color: _hovered ? widget.hoverIconColor : widget.baseIconColor,
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: widget.onTap == null
          ? surface
          : GestureDetector(onTap: widget.onTap, child: surface),
    );
  }
}

class ToastHelper {
  /// Installed by the billing feature: plan-limit errors open the upgrade
  /// modal instead of an error toast.
  static void Function(
    BuildContext context,
    ProFeature feature,
    String message,
  )?
  planLimitHandler;

  static void show(
    BuildContext context,
    String message, {
    ToastVariant variant = ToastVariant.success,
  }) {
    if (variant != ToastVariant.success) {
      final planError = PlanLimitException.tryParse(message);
      final handler = planLimitHandler;
      if (planError != null && handler != null && context.mounted) {
        handler(
          context,
          planError.feature,
          PlanLimitException.cleanMessage(message),
        );
        return;
      }
    }
    final host = ToastViewport.maybeOf(context) ?? ToastViewportState.current;
    host?.show(trText(message), variant: variant);
  }

  static void showSuccess(BuildContext context, String message) {
    show(context, message, variant: ToastVariant.success);
  }

  static void showError(BuildContext context, String message) {
    show(context, message, variant: ToastVariant.error);
  }

  static void showWarning(BuildContext context, String message) {
    show(context, message, variant: ToastVariant.warning);
  }
}

enum ToastVariant { success, error, warning }

class ToastViewport extends StatefulWidget {
  ToastViewport({required this.child, super.key});

  final Widget child;

  static ToastViewportState? maybeOf(BuildContext context) {
    return context.findAncestorStateOfType<ToastViewportState>();
  }

  @override
  State<ToastViewport> createState() => ToastViewportState();
}

class ToastViewportState extends State<ToastViewport> {
  static ToastViewportState? current;

  Timer? _dismissTimer;
  _ToastMessage? _toast;
  int _nextId = 0;

  @override
  void initState() {
    super.initState();
    current = this;
  }

  void show(String message, {required ToastVariant variant}) {
    _dismissTimer?.cancel();
    setState(() {
      _toast = _ToastMessage(id: _nextId++, message: message, variant: variant);
    });
    _dismissTimer = Timer(Duration(seconds: 4), dismiss);
  }

  void dismiss() {
    if (_toast == null) return;
    _dismissTimer?.cancel();
    setState(() {
      _toast = null;
    });
  }

  @override
  void dispose() {
    if (identical(current, this)) {
      current = null;
    }
    _dismissTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final toastWidth = media.size.width < 520 ? media.size.width - 32 : 420.0;
    final topInset = media.padding.top + 16;

    return Stack(
      children: [
        widget.child,
        Positioned(
          top: topInset,
          right: 16,
          child: IgnorePointer(
            ignoring: _toast == null,
            child: AnimatedSwitcher(
              duration: Duration(milliseconds: 220),
              reverseDuration: Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final slide = Tween<Offset>(
                  begin: Offset(0.18, 0),
                  end: Offset.zero,
                ).animate(animation);
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(position: slide, child: child),
                );
              },
              child: _toast == null
                  ? SizedBox.shrink(key: ValueKey('toast-empty'))
                  : _ToastCard(
                      key: ValueKey(_toast!.id),
                      width: toastWidth,
                      message: _toast!.message,
                      variant: _toast!.variant,
                      onClose: dismiss,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ToastMessage {
  _ToastMessage({
    required this.id,
    required this.message,
    required this.variant,
  });

  final int id;
  final String message;
  final ToastVariant variant;
}

class _ToastCard extends StatelessWidget {
  _ToastCard({
    required this.width,
    required this.message,
    required this.variant,
    required this.onClose,
    super.key,
  });

  final double width;
  final String message;
  final ToastVariant variant;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final (accent, iconData) = switch (variant) {
      ToastVariant.success => (AppColors.success, Icons.check_rounded),
      ToastVariant.error => (AppColors.error, Icons.close_rounded),
      ToastVariant.warning => (AppColors.warning, Icons.priority_high_rounded),
    };

    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(20),
            boxShadow: AppColors.floatingShadow,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(iconData, color: accent, size: 22),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      color: AppColors.onInk,
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ),
                SizedBox(width: 8),
                InkWell(
                  hoverDuration: const Duration(milliseconds: 240),
                  onTap: onClose,
                  customBorder: CircleBorder(),
                  child: Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.close_rounded,
                      size: 17,
                      color: AppColors.onInk.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showAppCommandPalette(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.34),
    builder: (_) => _CommandPaletteDialog(originContext: context),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  _CommandPaletteDialog({required this.originContext});

  final BuildContext originContext;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late final List<_CommandPaletteEntry> _entries;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode();
    _entries = _buildCommandPaletteEntries();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matches = _filterCommandPaletteEntries(_entries, _query);
    final noBorder = InputBorder.none;
    return Dialog(
      alignment: Alignment(0, -0.45),
      insetPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 28),
      backgroundColor: AppColors.container,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.dialogRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 660, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(26, 12, 20, 12),
              child: Row(
                children: [
                  Icon(
                    Icons.search_rounded,
                    size: 22,
                    color: AppColors.textSecondary,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      onChanged: (value) => setState(() => _query = value),
                      onSubmitted: (_) {
                        if (matches.isEmpty) return;
                        _selectEntry(matches.first);
                      },
                      style: TextStyle(
                        fontSize: 20,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        filled: false,
                        hintText: trText('Search'),
                        hintStyle: TextStyle(
                          fontSize: 20,
                          color: AppColors.textMuted,
                        ),
                        border: noBorder,
                        enabledBorder: noBorder,
                        focusedBorder: noBorder,
                        contentPadding: EdgeInsets.symmetric(vertical: 18),
                      ),
                    ),
                  ),
                  _CommandPaletteShortcutHint(),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Container(height: 1, color: AppColors.border),
            ),
            Flexible(
              child: matches.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(18),
                      child: _InlineEmptyTableState(
                        title: 'No matches found.',
                        subtitle:
                            'Try a customer, a folio, a product, or a quick action.',
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: EdgeInsets.fromLTRB(12, 14, 12, 14),
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(14, 0, 14, 8),
                          child: Text(
                            tr(
                              _query.trim().isEmpty
                                  ? 'Suggestions'
                                  : '${matches.length} results',
                              _query.trim().isEmpty
                                  ? 'Suggestions'
                                  : '${matches.length} results',
                            ),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        for (var i = 0; i < matches.length; i++)
                          _CommandPaletteTile(
                            entry: matches[i],
                            highlighted: i == 0,
                            onTap: () => _selectEntry(matches[i]),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _selectEntry(_CommandPaletteEntry entry) {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.originContext.mounted) return;
      if (entry.route == _upgradeCommandRoute) {
        unawaited(showUpgradeDialog(widget.originContext));
        return;
      }
      widget.originContext.go(entry.route);
      if (entry.feedbackMessage != null) {
        ToastHelper.show(widget.originContext, entry.feedbackMessage!);
      }
    });
  }
}

class _CommandPaletteTile extends StatefulWidget {
  _CommandPaletteTile({
    required this.entry,
    required this.onTap,
    this.highlighted = false,
  });

  final _CommandPaletteEntry entry;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  State<_CommandPaletteTile> createState() => _CommandPaletteTileState();
}

class _CommandPaletteTileState extends State<_CommandPaletteTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _microInteractionDuration,
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: widget.highlighted
                ? AppColors.muted
                : _hovered
                ? AppColors.hover
                : AppColors.hover.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(entry.icon, size: 20, color: AppColors.textPrimary),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trText(entry.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      entry.subtitle.isEmpty
                          ? trText(entry.kind.label)
                          : '${trText(entry.subtitle)} · ${trText(entry.kind.label)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.highlighted || _hovered)
                Icon(
                  Icons.keyboard_return_rounded,
                  size: 16,
                  color: AppColors.textMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _CommandPaletteKind { action, module, customer, estimate, product }

extension on _CommandPaletteKind {
  String get label {
    switch (this) {
      case _CommandPaletteKind.action:
        return 'Action';
      case _CommandPaletteKind.module:
        return 'Module';
      case _CommandPaletteKind.customer:
        return 'Customer';
      case _CommandPaletteKind.estimate:
        return 'Estimate';
      case _CommandPaletteKind.product:
        return 'Product';
    }
  }
}

class _CommandPaletteEntry {
  _CommandPaletteEntry({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.route,
    required this.searchTerms,
    required this.priority,
    this.feedbackMessage,
    this.pinned = false,
  });

  final _CommandPaletteKind kind;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String route;
  final List<String> searchTerms;
  final int priority;
  final String? feedbackMessage;
  final bool pinned;
}

const _upgradeCommandRoute = '#upgrade';

List<_CommandPaletteEntry> _buildCommandPaletteEntries() {
  final entries = <_CommandPaletteEntry>[
    _CommandPaletteEntry(
      kind: _CommandPaletteKind.action,
      title: 'Upgrade to Pro',
      subtitle: 'Unlimited documents, reports and more · ⌘U',
      icon: Icons.workspace_premium_outlined,
      color: AppColors.tileBlue,
      route: _upgradeCommandRoute,
      searchTerms: const ['upgrade', 'pro', 'plan', 'pricing', 'billing'],
      priority: 90,
      pinned: true,
    ),
    ...appNavEntries.map(
      (entry) => _CommandPaletteEntry(
        kind: _CommandPaletteKind.module,
        title: entry.$1,
        subtitle: 'Open ${entry.$1.toLowerCase()}',
        icon: entry.$2,
        color: AppColors.primary,
        route: entry.$3,
        searchTerms: [entry.$1, entry.$3],
        priority: 52,
        pinned: primaryNavIndexes.contains(appNavEntries.indexOf(entry)),
      ),
    ),
    _CommandPaletteEntry(
      kind: _CommandPaletteKind.action,
      title: 'New customer',
      subtitle: 'Create a new customer from anywhere',
      icon: FontAwesomeIcons.users.data,
      color: AppColors.accent,
      route: Uri(
        path: RoutePaths.customers,
        queryParameters: const {'create': '1'},
      ).toString(),
      searchTerms: const ['new customer', 'create customer', 'client'],
      priority: 100,
      feedbackMessage: 'Opening the new customer form.',
      pinned: true,
    ),
    _CommandPaletteEntry(
      kind: _CommandPaletteKind.action,
      title: 'New estimate',
      subtitle: 'Go straight to the form',
      icon: FontAwesomeIcons.fileInvoiceDollar.data,
      color: AppColors.accent,
      route: Uri(
        path: RoutePaths.estimates,
        queryParameters: const {'create': '1'},
      ).toString(),
      searchTerms: const ['new estimate', 'create estimate', 'quote'],
      priority: 100,
      feedbackMessage: 'Opening the new estimate form.',
      pinned: true,
    ),
    _CommandPaletteEntry(
      kind: _CommandPaletteKind.action,
      title: 'New invoice',
      subtitle: 'Bill a customer',
      icon: FontAwesomeIcons.fileInvoice.data,
      color: AppColors.primary,
      route: Uri(
        path: RoutePaths.invoices,
        queryParameters: const {'create': '1'},
      ).toString(),
      searchTerms: const ['new invoice', 'create invoice', 'bill'],
      priority: 101,
      feedbackMessage: 'Opening the new invoice form.',
      pinned: true,
    ),
    _CommandPaletteEntry(
      kind: _CommandPaletteKind.action,
      title: 'New product',
      subtitle: 'Add a product or service',
      icon: FontAwesomeIcons.boxOpen.data,
      color: AppColors.accent,
      route: Uri(
        path: RoutePaths.products,
        queryParameters: const {'create': '1'},
      ).toString(),
      searchTerms: const ['new product', 'create product', 'service'],
      priority: 98,
      feedbackMessage: 'Opening the new product form.',
      pinned: true,
    ),
    _CommandPaletteEntry(
      kind: _CommandPaletteKind.action,
      title: 'Record income',
      subtitle: 'Record new income',
      icon: FontAwesomeIcons.wallet.data,
      color: AppColors.success,
      route: Uri(
        path: RoutePaths.incomes,
        queryParameters: const {'create': '1'},
      ).toString(),
      searchTerms: const ['record income', 'new income', 'payment received'],
      priority: 94,
      feedbackMessage: 'Opening the new income form.',
      pinned: true,
    ),
    _CommandPaletteEntry(
      kind: _CommandPaletteKind.action,
      title: 'Record expense',
      subtitle: 'Record a new expense',
      icon: FontAwesomeIcons.receipt.data,
      color: AppColors.warning,
      route: Uri(
        path: RoutePaths.expenses,
        queryParameters: const {'create': '1'},
      ).toString(),
      searchTerms: const ['record expense', 'new expense', 'spend'],
      priority: 94,
      feedbackMessage: 'Opening the new expense form.',
      pinned: true,
    ),
  ];
  return entries;
}

List<_CommandPaletteEntry> _filterCommandPaletteEntries(
  List<_CommandPaletteEntry> entries,
  String query,
) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) {
    return entries.where((item) => item.pinned).take(10).toList();
  }

  final matches = <(_CommandPaletteEntry, int)>[];
  for (final entry in entries) {
    final score = _commandPaletteScore(entry, normalized);
    if (score > 0) {
      matches.add((entry, score));
    }
  }

  matches.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    if (byScore != 0) return byScore;
    return a.$1.title.compareTo(b.$1.title);
  });

  return matches.take(14).map((item) => item.$1).toList();
}

int _commandPaletteScore(_CommandPaletteEntry entry, String query) {
  var score = 0;
  for (final term in entry.searchTerms) {
    final value = term.toLowerCase();
    if (value.startsWith(query)) {
      score = score < 120 ? 120 : score;
      continue;
    }
    if (value.contains(query)) {
      score = score < 72 ? 72 : score;
    }
  }
  if (score == 0) return 0;
  return score + entry.priority;
}

class ImageUploadField extends StatelessWidget {
  ImageUploadField({super.key});

  @override
  Widget build(BuildContext context) {
    return FormFieldWrapper(
      label: 'Logo',
      child: OutlinedButton.icon(
        onPressed: () {},
        icon: Icon(Icons.upload_file),
        label: Text(trText('Upload image')),
      ),
    );
  }
}

class ColorPickerSimple extends StatelessWidget {
  ColorPickerSimple({required this.label, required this.value, super.key});

  final String label;
  final Color value;

  @override
  Widget build(BuildContext context) {
    return FormFieldWrapper(
      label: label,
      child: Row(
        children: [
          Container(
            height: 24,
            width: 24,
            decoration: BoxDecoration(
              color: value,
              border: Border.all(color: AppColors.border),
            ),
          ),
          SizedBox(width: 8),
          Text(
            '#${value.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class SummaryCards extends StatelessWidget {
  SummaryCards({required this.items, super.key});

  final List<(String label, String value)> items;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width > 1320
        ? 3
        : width > 720
        ? 2
        : 1;
    return GridView.builder(
      shrinkWrap: true,
      physics: NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisExtent: 132,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        return SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                item.$1,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 12),
              Text(
                item.$2,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 28,
                  letterSpacing: -0.5,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// =============================================================================
// Motion: entrances, hover and soft dialogs
// =============================================================================

const Duration _entranceDuration = Duration(milliseconds: 380);

/// Fades in and rises a few pixels when first mounted.
class AppEntrance extends StatelessWidget {
  const AppEntrance({required this.child, this.offset = 6, super.key});

  final Widget child;
  final double offset;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: _entranceDuration,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, offset * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

/// Clickable element that lifts slightly on hover.
class AppHoverLift extends StatefulWidget {
  const AppHoverLift({
    required this.child,
    this.lift = 2,
    this.scale = 1.01,
    super.key,
  });

  final Widget child;
  final double lift;
  final double scale;

  @override
  State<AppHoverLift> createState() => _AppHoverLiftState();
}

class _AppHoverLiftState extends State<AppHoverLift> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedSlide(
        offset: Offset(0, _hovered ? -widget.lift / 100 : 0),
        duration: _microInteractionDuration,
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: _hovered ? widget.scale : 1,
          duration: _microInteractionDuration,
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Like showDialog, but the dialog fades and zooms in slightly (96% → 100%)
/// and leaves smoothly instead of popping.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
}) {
  final theme = Theme.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor:
        barrierColor ??
        theme.dialogTheme.barrierColor ??
        Colors.black.withValues(alpha: 0.18),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogContext, animation, secondaryAnimation) =>
        SafeArea(child: Builder(builder: builder)),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Brand color for each document status (lists, badges, kanban).
Color documentStatusColor(DocumentStatus status, {bool overdue = false}) {
  if (overdue) return AppColors.error;
  switch (status) {
    case DocumentStatus.draft:
      return AppColors.textSecondary;
    case DocumentStatus.sent:
    case DocumentStatus.viewed:
      return AppColors.primary;
    case DocumentStatus.accepted:
    case DocumentStatus.converted:
    case DocumentStatus.paid:
      return AppColors.success;
    case DocumentStatus.partiallyPaid:
      return AppColors.warning;
    case DocumentStatus.declined:
    case DocumentStatus.voided:
      return AppColors.error;
    case DocumentStatus.expired:
      return AppColors.textMuted;
  }
}
