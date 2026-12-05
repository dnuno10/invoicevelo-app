import 'package:invoicevelo/core/localization/tr_core.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:intl/intl.dart';

export 'package:invoicevelo/core/localization/tr_core.dart' show tr;

class AppPresentationSettings {
  const AppPresentationSettings({
    required this.locale,
    required this.currencyCode,
    required this.themeMode,
  });

  final Locale locale;
  final String currencyCode;
  final ThemeMode themeMode;

  String get intlLocale =>
      locale.countryCode == null || locale.countryCode!.isEmpty
      ? locale.languageCode
      : '${locale.languageCode}_${locale.countryCode}';

  bool get isEnglish => locale.languageCode.toLowerCase().startsWith('en');

  static const fallback = AppPresentationSettings(
    locale: Locale('en', 'US'),
    currencyCode: 'USD',
    themeMode: ThemeMode.light,
  );
}

final appPresentationSettingsProvider = Provider<AppPresentationSettings>((
  ref,
) {
  final auth = ref.watch(authControllerProvider);
  final themeModeOverride = ref.watch(themeModeOverrideProvider);
  if (!auth.isAuthenticated) {
    return AppPresentationSettings.fallback;
  }

  final company = ref.watch(companyProfileControllerProvider).value;
  final user = ref.watch(currentUserControllerProvider).value;
  final persistedThemeMode = (user?.darkMode ?? false)
      ? ThemeMode.dark
      : ThemeMode.light;
  if (company == null) {
    return AppPresentationSettings(
      locale: AppPresentationSettings.fallback.locale,
      currencyCode: AppPresentationSettings.fallback.currencyCode,
      themeMode: themeModeOverride ?? persistedThemeMode,
    );
  }

  return AppPresentationSettings(
    locale: localeFromLanguageTag(company.localization.language),
    currencyCode: normalizeCurrencyCode(company.localization.currency),
    themeMode: themeModeOverride ?? persistedThemeMode,
  );
});

final themeModeOverrideProvider = StateProvider<ThemeMode?>((ref) => null);
final themeChangeInProgressProvider = StateProvider<bool>((ref) => false);
final themeOverlayVisibleProvider = Provider<bool>((ref) {
  if (ref.watch(themeChangeInProgressProvider)) {
    return true;
  }

  final auth = ref.watch(authControllerProvider);
  if (!auth.isAuthenticated) {
    return false;
  }

  if (ref.watch(themeModeOverrideProvider) != null) {
    return false;
  }

  final currentUser = ref.watch(currentUserControllerProvider);
  return currentUser.isLoading && currentUser.value == null;
});

AppPresentationSettings _currentSettings = AppPresentationSettings.fallback;

void syncAppPresentationSettings(AppPresentationSettings settings) {
  _currentSettings = settings;
  // InvoiceVelo ships in US English only.
  setTrEnglish(true);
}

Locale currentAppLocale() => _currentSettings.locale;

String currentCurrencyCode() => _currentSettings.currencyCode;

String currentIntlLocale() => _currentSettings.intlLocale;

/// InvoiceVelo is US English only; every tag normalizes to en-US.
String normalizeSupportedLanguageTag(String raw) => 'en-US';

Locale localeFromLanguageTag(String raw) {
  final normalized = normalizeSupportedLanguageTag(raw);
  if (normalized.isEmpty) return AppPresentationSettings.fallback.locale;
  final parts = normalized.split(RegExp(r'[-_]'));
  if (parts.length >= 2) {
    return Locale(parts[0], parts[1].toUpperCase());
  }
  return Locale(parts.first);
}

String normalizeCurrencyCode(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return AppPresentationSettings.fallback.currencyCode;
  final match = RegExp(r'^[A-Z]{3}').firstMatch(trimmed.toUpperCase());
  return match?.group(0) ?? AppPresentationSettings.fallback.currencyCode;
}

/// UI copy is written in US English. Kept as a single hook in case the
/// product is localized again later.
String trText(String text) => text;

/// Formats money the US way: `\$1,234.56` (`-\$5.00` for negatives).
/// Pass [includeCurrencyCode] false to drop the symbol (e.g. inputs).
String formatMoney(
  num value, {
  int decimalDigits = 2,
  bool includeCurrencyCode = true,
}) {
  final code = _currentSettings.currencyCode;
  final formatter = includeCurrencyCode
      ? NumberFormat.simpleCurrency(
          locale: _currentSettings.intlLocale,
          name: code,
          decimalDigits: decimalDigits,
        )
      : NumberFormat.currency(
          locale: _currentSettings.intlLocale,
          symbol: '',
          decimalDigits: decimalDigits,
        );
  return formatter.format(value);
}

/// Short money for chart axes: \$950, \$2.5K, \$1.2M.
String formatMoneyAxis(num value) {
  return NumberFormat.compactSimpleCurrency(
    locale: _currentSettings.intlLocale,
    name: _currentSettings.currencyCode,
  ).format(value);
}

/// US short date: MM/DD/YYYY.
String formatAppDate(DateTime? value) {
  if (value == null) return '';
  return DateFormat('MM/dd/yyyy', 'en_US').format(value);
}

/// Parses MM/DD/YYYY (also accepts M/D/YYYY). Returns null when invalid.
DateTime? parseAppDate(String raw) {
  final match = RegExp(r'^\s*(\d{1,2})/(\d{1,2})/(\d{4})\s*$').firstMatch(raw);
  if (match == null) return null;
  final month = int.parse(match.group(1)!);
  final day = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  if (date.month != month) return null;
  return date;
}
