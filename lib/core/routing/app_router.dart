import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/features/auth/presentation/login_page.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';
import 'package:invoicevelo/features/auth/presentation/recover_page.dart';
import 'package:invoicevelo/features/analytics/presentation/analytics_page.dart';
import 'package:invoicevelo/features/reports/presentation/reports_page.dart';
import 'package:invoicevelo/features/customers/presentation/customers_page.dart';
import 'package:invoicevelo/features/settings/presentation/settings_page.dart';
import 'package:invoicevelo/features/estimates/presentation/documents_page.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/features/dashboard/presentation/dashboard_page.dart';
import 'package:invoicevelo/features/expenses/presentation/expenses_page.dart';
import 'package:invoicevelo/features/incomes/presentation/incomes_page.dart';
import 'package:invoicevelo/features/materials/presentation/materials_page.dart';
import 'package:invoicevelo/features/products/presentation/products_page.dart';
import 'package:invoicevelo/features/vendors/presentation/vendors_page.dart';
import 'package:invoicevelo/features/reminders/presentation/reminders_page.dart';
import 'package:invoicevelo/features/users/presentation/users_page.dart';
import 'package:invoicevelo/features/workspace/application/workspace_controller.dart';
import 'package:invoicevelo/features/workspace/presentation/workspace_setup_page.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

final _routerRefreshProvider = Provider<_RouterRefreshNotifier>((ref) {
  final notifier = _RouterRefreshNotifier(ref);
  ref.onDispose(notifier.dispose);
  return notifier;
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ref.read(_routerRefreshProvider);

  String normalizeRedirectLike(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return '';
    if (value.startsWith('/#/')) {
      value = value.substring(2);
    } else if (value.startsWith('#/')) {
      value = value.substring(1);
    }
    return value;
  }

  String? sanitizeRedirectParam(String? raw) {
    final value = normalizeRedirectLike(raw ?? '');
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (uri.scheme.isNotEmpty || uri.host.isNotEmpty) return null;
    final candidate = (uri.fragment.startsWith('/') && uri.path == '/')
        ? uri.fragment
        : uri.path;
    if (!candidate.startsWith('/')) return null;
    if (candidate == RoutePaths.login || candidate == RoutePaths.recover) {
      return null;
    }
    final normalized = Uri(
      path: candidate,
      queryParameters: uri.queryParameters.isEmpty ? null : uri.queryParameters,
    ).toString();
    return normalized;
  }

  String withRedirect(String path, String redirectTo) {
    return Uri(
      path: path,
      queryParameters: {'redirect': redirectTo},
    ).toString();
  }

  String pageTitle(String location) {
    for (final entry in const [
      (RoutePaths.dashboard, 'Home'),
      (RoutePaths.customers, 'Customers'),
      (RoutePaths.vendors, 'Vendors'),
      (RoutePaths.products, 'Products'),
      (RoutePaths.materials, 'Materials'),
      (RoutePaths.estimates, 'Estimates'),
      (RoutePaths.invoices, 'Invoices'),
      (RoutePaths.incomes, 'Income'),
      (RoutePaths.expenses, 'Expenses'),
      (RoutePaths.reminders, 'Reminders'),
      (RoutePaths.reports, 'Reports'),
      (RoutePaths.analytics, 'Analytics'),
      (RoutePaths.settings, 'Settings'),
      (RoutePaths.users, 'Users'),
    ]) {
      if (location.startsWith(entry.$1)) return entry.$2;
    }
    return 'InvoiceVelo';
  }

  return GoRouter(
    initialLocation: RoutePaths.login,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final workspaceStatus = ref.read(workspaceStatusProvider);
      final path = state.uri.path;
      final isAuthRoute =
          path == RoutePaths.login || path == RoutePaths.recover;
      // The plans page sits before company setup, so it follows the same
      // rules as workspace setup.
      final isWorkspaceSetupRoute =
          path == RoutePaths.workspaceSetup || path == RoutePaths.plans;
      final redirectTo = sanitizeRedirectParam(
        state.uri.queryParameters['redirect'],
      );
      final effectiveTarget =
          sanitizeRedirectParam(state.uri.toString()) ??
          sanitizeRedirectParam(state.matchedLocation) ??
          state.uri.path;

      if (!auth.isAuthenticated && !isAuthRoute && !isWorkspaceSetupRoute) {
        return withRedirect(RoutePaths.login, effectiveTarget);
      }

      if (!auth.isAuthenticated && isWorkspaceSetupRoute) {
        return withRedirect(
          RoutePaths.login,
          redirectTo ?? RoutePaths.dashboard,
        );
      }

      if (auth.isAuthenticated && isAuthRoute) {
        final hasCompany = workspaceStatus.value?.hasCompany == true;
        if (!hasCompany) {
          return redirectTo == null
              ? RoutePaths.workspaceSetup
              : withRedirect(RoutePaths.workspaceSetup, redirectTo);
        }
        return redirectTo ?? RoutePaths.dashboard;
      }

      if (auth.isAuthenticated && !isWorkspaceSetupRoute) {
        final hasCompany = workspaceStatus.value?.hasCompany == true;
        if (!hasCompany) {
          final intended =
              redirectTo ??
              sanitizeRedirectParam(state.uri.toString()) ??
              RoutePaths.dashboard;
          return withRedirect(RoutePaths.workspaceSetup, intended);
        }
      }

      if (auth.isAuthenticated && isWorkspaceSetupRoute) {
        final hasCompany = workspaceStatus.value?.hasCompany == true;
        if (hasCompany) {
          return redirectTo ?? RoutePaths.dashboard;
        }
        // First sign-in on Free: show the plans before company setup.
        final upsell = ref.read(loginUpsellProvider);
        final isPro = ref.read(subscriptionProvider).value?.isPro ?? false;
        if (path == RoutePaths.workspaceSetup && upsell && !isPro) {
          return redirectTo == null
              ? RoutePaths.plans
              : withRedirect(RoutePaths.plans, redirectTo);
        }
      }

      return null;
    },
    routes: [
      GoRoute(path: RoutePaths.login, builder: (_, __) => LoginPage()),
      GoRoute(path: RoutePaths.recover, builder: (_, __) => RecoverPage()),
      GoRoute(
        path: RoutePaths.workspaceSetup,
        builder: (_, __) => WorkspaceSetupPage(),
      ),
      GoRoute(path: RoutePaths.plans, builder: (_, __) => const PlansPage()),
      ShellRoute(
        builder: (_, state, child) => AppShell(
          location: state.uri.path,
          title: pageTitle(state.uri.path),
          child: child,
        ),
        routes: [
          GoRoute(
            path: RoutePaths.dashboard,
            builder: (_, __) => DashboardPage(),
          ),
          GoRoute(
            path: RoutePaths.customers,
            builder: (_, __) => CustomersPage(),
          ),
          GoRoute(path: RoutePaths.vendors, builder: (_, __) => VendorsPage()),
          GoRoute(
            path: RoutePaths.products,
            builder: (_, __) => ProductsPage(),
          ),
          GoRoute(
            path: RoutePaths.materials,
            builder: (_, __) => MaterialsPage(),
          ),
          GoRoute(
            path: RoutePaths.estimates,
            builder: (_, __) =>
                const DocumentsPage(kind: DocumentKind.estimate),
          ),
          GoRoute(
            path: RoutePaths.invoices,
            builder: (_, __) => const DocumentsPage(kind: DocumentKind.invoice),
          ),
          GoRoute(path: RoutePaths.incomes, builder: (_, __) => IncomesPage()),
          GoRoute(
            path: RoutePaths.expenses,
            builder: (_, __) => ExpensesPage(),
          ),
          GoRoute(
            path: RoutePaths.reminders,
            builder: (_, __) => RemindersPage(),
          ),
          GoRoute(
            path: RoutePaths.reports,
            builder: (_, __) => const ProGate(
              feature: ProFeature.reports,
              child: ReportsPage(),
            ),
          ),
          GoRoute(
            path: RoutePaths.analytics,
            builder: (_, __) =>
                ProGate(feature: ProFeature.analytics, child: AnalyticsPage()),
          ),
          GoRoute(
            path: RoutePaths.settings,
            builder: (_, __) => SettingsPage(),
          ),
          GoRoute(path: RoutePaths.users, builder: (_, __) => UsersPage()),
        ],
      ),
    ],
    errorBuilder: (_, __) =>
        Scaffold(body: Center(child: Text('Page not found'))),
  );
});

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(this._ref) {
    _authSub = _ref.listen<AuthState>(
      authControllerProvider,
      (_, __) => notifyListeners(),
    );
    _workspaceSub = _ref.listen<AsyncValue<WorkspaceStatus>>(
      workspaceStatusProvider,
      (_, __) => notifyListeners(),
    );
  }

  final Ref _ref;
  late final ProviderSubscription<AuthState> _authSub;
  late final ProviderSubscription<AsyncValue<WorkspaceStatus>> _workspaceSub;

  @override
  void dispose() {
    _authSub.close();
    _workspaceSub.close();
    super.dispose();
  }
}
