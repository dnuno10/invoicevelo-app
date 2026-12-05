import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/widgets/searchable_dropdown.dart';

void main() {
  Future<String?> pumpPicker(WidgetTester tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(24),
              child: AppSearchableDropdown<String>(
                value: picked,
                options: [for (final s in usStates) s.code],
                labelOf: usStateName,
                subtitleOf: (c) => c,
                hint: 'Select a state',
                onChanged: (v) => setState(() => picked = v),
              ),
            ),
          ),
        ),
      ),
    );
    return picked;
  }

  testWidgets('filters states by name and code and selects one', (
    tester,
  ) async {
    await pumpPicker(tester);
    expect(find.text('Select a state'), findsOneWidget);

    await tester.tap(find.text('Select a state'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'tex');
    await tester.pumpAndSettle();
    expect(find.text('TX'), findsOneWidget);
    expect(find.text('CA'), findsNothing);

    await tester.tap(find.text('TX'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Texas'), findsOneWidget);
  });

  testWidgets('keyboard: type a code and press enter', (tester) async {
    await pumpPicker(tester);
    await tester.tap(find.text('Select a state'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ny');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('New York'), findsOneWidget);
  });

  testWidgets('shows an empty message when nothing matches', (tester) async {
    await pumpPicker(tester);
    await tester.tap(find.text('Select a state'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No matches'), findsOneWidget);
  });
}
