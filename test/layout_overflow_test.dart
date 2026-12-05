import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicevelo/app.dart';
import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/data/seed_data.dart';
import 'package:invoicevelo/core/routing/app_router.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/features/auth/data/auth_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opens every main page with the demo company at desktop, tablet and phone
/// widths and fails on any RenderFlex overflow (including loading skeletons).
void main() {
  const pages = [
    RoutePaths.dashboard,
    RoutePaths.estimates,
    RoutePaths.invoices,
    RoutePaths.incomes,
    RoutePaths.expenses,
    RoutePaths.customers,
    RoutePaths.products,
    RoutePaths.vendors,
    RoutePaths.materials,
    RoutePaths.reminders,
    RoutePaths.reports,
    RoutePaths.analytics,
    RoutePaths.settings,
    RoutePaths.users,
  ];

  for (final size in const [
    Size(1600, 1000),
    Size(1000, 900),
    Size(420, 900),
    Size(390, 844),
    Size(360, 780),
    Size(320, 640),
  ]) {
    testWidgets('no overflow at ${size.width.toInt()}px', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await LocalDatabase.instance.init();
      final repo = LocalAuthRepository(LocalDatabase.instance);
      await repo.verifyOtp(email: demoAccountEmail, token: '12345678');

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: InvoiceVeloApp(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.toString();
        final creator = RegExp(r'The relevant error-causing widget was:\s*\n\s*(.+)\n\s*(.+)')
            .firstMatch(text);
        errors.add(
          '${details.exceptionAsString()} '
          '${creator == null ? '' : '${creator.group(1)} ${creator.group(2)}'}',
        );
      };
      addTearDown(() => FlutterError.onError = previous);

      final router = container.read(appRouterProvider);
      for (final path in pages) {
        router.go(path);
        // First frames show loading skeletons, then the content.
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (errors.isNotEmpty) {
          errors.insert(errors.length - 1, '[$path]');
        }
      }
      FlutterError.onError = previous;
      expect(errors, isEmpty, reason: errors.toSet().join('\n'));
    });
  }
}
