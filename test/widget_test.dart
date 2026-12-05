import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicevelo/app.dart';
import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/features/auth/data/auth_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('InvoiceVelo sign-in screen renders in English', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await LocalDatabase.instance.init();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Supabase is not initialised in tests: use the local repository.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            LocalAuthRepository(LocalDatabase.instance),
          ),
        ],
        child: InvoiceVeloApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('Send code'), findsOneWidget);
    expect(find.text('Get paid faster.'), findsOneWidget);
  });
}
