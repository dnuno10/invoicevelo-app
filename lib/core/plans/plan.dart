/// InvoiceVelo plans: Free and Pro ($9.99/month).
///
/// The subscription belongs to the company: every member of a Pro company
/// (the owner plus one invited teammate) uses Pro.
library;

enum PlanTier {
  free('free', 'Free'),
  pro('pro', 'Pro');

  const PlanTier(this.key, this.label);

  final String key;
  final String label;

  static PlanTier fromKey(Object? value) =>
      value?.toString() == 'pro' ? PlanTier.pro : PlanTier.free;
}

/// Limits and prices in one place (mirrored in supabase/schema.sql).
abstract final class PlanLimits {
  /// Estimates + invoices created per calendar month on Free.
  static const freeDocumentsPerMonth = 5;

  /// Teammates the owner can invite on Pro (Free cannot invite).
  static const proTeamInvites = 1;

  /// Sales tax rates a Free company can define.
  static const freeTaxRates = 1;

  /// Free document design: the one template and its defaults.
  static const freeTemplate = 'corporate';
  static const freeFont = 'Arimo';
  static const freePrimaryColor = '#3370FF';
  static const freeSecondaryColor = '#111832';
  static const freeBackgroundColor = '#F7F9FC';
  static const freeNeutralColor = '#1F2937';

  static const proMonthlyPrice = 9.99;
  static const trialDays = 14;
}

/// Everything that needs Pro. [title]/[pitch] feed the upgrade prompts.
enum ProFeature {
  unlimitedDocuments(
    'Unlimited estimates and invoices',
    'You\'ve created ${PlanLimits.freeDocumentsPerMonth} documents this month — the Free limit. Go Pro to keep billing without limits.',
  ),
  noWatermark(
    'Documents without watermark',
    'Remove “Made with InvoiceVelo” from every estimate and invoice you send.',
  ),
  documentDesign(
    'Every template, color and font',
    'Make your documents look like your brand with all templates, colors and fonts.',
  ),
  recurringExpenses(
    'Recurring expenses',
    'Log rent, software and other repeating costs automatically.',
  ),
  reports(
    'Reports',
    'P&L for Schedule C, A/R aging, sales tax liability, 1099 and customer statements, with CSV and PDF export.',
  ),
  analytics(
    'Analytics and projections',
    'Trends, profitability and forecasts built from your own numbers.',
  ),
  autoReminders(
    'Automatic overdue reminders',
    'InvoiceVelo tracks every overdue invoice for you, so nothing slips.',
  ),
  team(
    'Invite a teammate',
    'Bring one teammate into your company. You both get Pro.',
  ),
  multipleTaxRates(
    'Multiple sales tax rates',
    'Add a rate for every state, county and city where you collect.',
  ),
  advancedDashboard(
    'Full dashboard',
    'Top products by profit, profit by customer and income concentration.',
  );

  const ProFeature(this.title, this.pitch);

  final String title;
  final String pitch;

  static ProFeature? fromKey(String? key) {
    for (final f in values) {
      if (f.name == key) return f;
    }
    return null;
  }
}

/// Thrown by repositories (and mapped from Supabase `PLAN_LIMIT:<feature>`
/// errors) when a Free company tries to use a Pro feature or passes a limit.
class PlanLimitException implements Exception {
  PlanLimitException(this.feature, [String? message])
    : message = message ?? feature.pitch;

  final ProFeature feature;
  final String message;

  /// Parses `PLAN_LIMIT:reports` style messages coming from the database.
  static PlanLimitException? tryParse(Object error) {
    if (error is PlanLimitException) return error;
    final match = RegExp(r'PLAN_LIMIT:(\w+)').firstMatch(error.toString());
    final feature = ProFeature.fromKey(match?.group(1));
    return feature == null ? null : PlanLimitException(feature);
  }

  /// Keeps a machine-readable marker so any error toast can turn into the
  /// upgrade prompt (see ToastHelper), even after generic error formatting.
  @override
  String toString() => '$message [PLAN_LIMIT:${feature.name}]';

  /// [text] without the `[PLAN_LIMIT:...]` marker or error prefixes.
  static String cleanMessage(String text) => text
      .replaceAll(RegExp(r'\s*\[?PLAN_LIMIT:\w+\]?'), '')
      .replaceAll(RegExp(r'^(Bad state|Exception):\s*'), '')
      .trim();
}

String usagePeriodKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

class Subscription {
  const Subscription({
    this.tier = PlanTier.free,
    this.trialEndsAt,
    this.trialUsed = false,
    this.proSince,
    this.documentsCreated = const {},
  });

  final PlanTier tier;
  final DateTime? trialEndsAt;
  final bool trialUsed;
  final DateTime? proSince;

  /// Documents created per month: {"2026-12": 3}. Deleting a document does
  /// not give the slot back.
  final Map<String, int> documentsCreated;

  bool trialActiveOn(DateTime now) =>
      trialEndsAt != null && trialEndsAt!.isAfter(now);

  bool get isTrialing => tier == PlanTier.free && trialActiveOn(DateTime.now());

  /// Pro features are unlocked (paid Pro or an active trial).
  bool get isPro => tier == PlanTier.pro || trialActiveOn(DateTime.now());

  bool get canStartTrial => tier == PlanTier.free && !trialUsed;

  int trialDaysLeft([DateTime? now]) {
    final end = trialEndsAt;
    if (end == null) return 0;
    final left = end.difference(now ?? DateTime.now());
    if (left.isNegative) return 0;
    return (left.inHours / 24).ceil();
  }

  int documentsThisMonth([DateTime? now]) =>
      documentsCreated[usagePeriodKey(now ?? DateTime.now())] ?? 0;

  /// Null when unlimited.
  int? documentsLeft([DateTime? now]) {
    if (isPro) return null;
    final left = PlanLimits.freeDocumentsPerMonth - documentsThisMonth(now);
    return left < 0 ? 0 : left;
  }

  bool get canCreateDocument => isPro || documentsLeft()! > 0;

  Subscription copyWith({
    PlanTier? tier,
    DateTime? trialEndsAt,
    bool clearTrialEndsAt = false,
    bool? trialUsed,
    DateTime? proSince,
    bool clearProSince = false,
    Map<String, int>? documentsCreated,
  }) {
    return Subscription(
      tier: tier ?? this.tier,
      trialEndsAt: clearTrialEndsAt ? null : (trialEndsAt ?? this.trialEndsAt),
      trialUsed: trialUsed ?? this.trialUsed,
      proSince: clearProSince ? null : (proSince ?? this.proSince),
      documentsCreated: documentsCreated ?? this.documentsCreated,
    );
  }

  Map<String, dynamic> toJson() => {
    'plan': tier.key,
    'trial_ends_at': trialEndsAt?.toIso8601String(),
    'trial_used': trialUsed,
    'pro_since': proSince?.toIso8601String(),
    'documents_created': documentsCreated,
  };

  factory Subscription.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const Subscription();
    final usage = <String, int>{};
    final raw = j['documents_created'];
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is num) usage[k.toString()] = v.toInt();
      });
    }
    return Subscription(
      tier: PlanTier.fromKey(j['plan']),
      trialEndsAt: DateTime.tryParse('${j['trial_ends_at'] ?? ''}'),
      trialUsed: j['trial_used'] == true,
      proSince: DateTime.tryParse('${j['pro_since'] ?? ''}'),
      documentsCreated: usage,
    );
  }
}
