import 'package:flutter_test/flutter_test.dart';
import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/plans/plan.dart';
import 'package:invoicevelo/core/services/app_repositories.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Free vs Pro rules enforced by the local repositories (PlanGuard), which
/// mirror supabase/schema.sql.
void main() {
  late LocalDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = LocalDatabase.instance;
    await db.init();
    db.clearAll();
    db.setMeta('subscription', null);
  });

  Future<void> goPro() =>
      LocalSubscriptionRepository(db).setTierForTesting(PlanTier.pro);

  group('documents', () {
    test('Free allows 5 created per month, then refuses', () {
      for (var i = 0; i < PlanLimits.freeDocumentsPerMonth; i++) {
        PlanGuard.assertCanCreateDocument(db);
        PlanGuard.recordDocumentCreated(db);
      }
      expect(PlanGuard.read(db).documentsLeft(), 0);
      expect(
        () => PlanGuard.assertCanCreateDocument(db),
        throwsA(
          isA<PlanLimitException>().having(
            (e) => e.feature,
            'feature',
            ProFeature.unlimitedDocuments,
          ),
        ),
      );
    });

    test('previous months do not count', () {
      final last = DateTime.now().subtract(const Duration(days: 40));
      PlanGuard.write(
        db,
        Subscription(documentsCreated: {usagePeriodKey(last): 99}),
      );
      expect(PlanGuard.read(db).documentsLeft(), 5);
      PlanGuard.assertCanCreateDocument(db);
    });

    test('Pro is unlimited', () async {
      await goPro();
      for (var i = 0; i < 20; i++) {
        PlanGuard.assertCanCreateDocument(db);
        PlanGuard.recordDocumentCreated(db);
      }
      expect(PlanGuard.read(db).documentsLeft(), isNull);
    });
  });

  group('trial', () {
    test('14 days of Pro, only once', () async {
      final repo = LocalSubscriptionRepository(db);
      final sub = await repo.startTrial();
      expect(sub.isPro, isTrue);
      expect(sub.isTrialing, isTrue);
      expect(sub.trialDaysLeft(), PlanLimits.trialDays);

      // Expired trial → back to Free, and it cannot start again.
      PlanGuard.write(
        db,
        sub.copyWith(
          trialEndsAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      expect(PlanGuard.isPro(db), isFalse);
      expect(PlanGuard.read(db).canStartTrial, isFalse);
      expect(repo.startTrial, throwsStateError);
    });
  });

  group('team', () {
    test('Free cannot invite', () {
      expect(
        () => PlanGuard.assertCanInvite(db),
        throwsA(isA<PlanLimitException>()),
      );
    });

    test('Pro invites exactly 1 teammate', () async {
      await goPro();
      final workspace = LocalWorkspaceRepository(db);
      await workspace.inviteMemberByEmail('first@example.com');
      expect(PlanGuard.teamSeatsUsed(db), 1);
      expect(
        () => workspace.inviteMemberByEmail('second@example.com'),
        throwsA(
          isA<PlanLimitException>().having(
            (e) => e.feature,
            'feature',
            ProFeature.team,
          ),
        ),
      );
    });
  });

  group('recurring and gated features', () {
    test('require() refuses on Free and passes on Pro', () async {
      for (final feature in [
        ProFeature.recurringExpenses,
        ProFeature.reports,
        ProFeature.analytics,
        ProFeature.autoReminders,
      ]) {
        expect(
          () => PlanGuard.require(db, feature),
          throwsA(isA<PlanLimitException>()),
        );
      }
      await goPro();
      PlanGuard.require(db, ProFeature.recurringExpenses);
      PlanGuard.require(db, ProFeature.reports);
    });
  });

  group('error marker', () {
    test('round-trips through toString and database messages', () {
      final e = PlanLimitException(ProFeature.team);
      expect(
        PlanLimitException.tryParse(e.toString())?.feature,
        ProFeature.team,
      );
      expect(
        PlanLimitException.tryParse(
          'PostgrestException(message: Limit reached [PLAN_LIMIT:unlimitedDocuments])',
        )?.feature,
        ProFeature.unlimitedDocuments,
      );
      expect(PlanLimitException.tryParse('Something else'), isNull);
      expect(
        PlanLimitException.cleanMessage('Bad state: Nope [PLAN_LIMIT:team]'),
        'Nope',
      );
    });
  });
}
