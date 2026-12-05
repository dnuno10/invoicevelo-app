import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:invoicevelo/core/data/local_database.dart';

/// Data store used by every repository. Swap for an API client when the new
/// backend is ready.
final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  return LocalDatabase.instance;
});

/// Bumped on sign-in / sign-out so every data provider reloads.
final sessionEpochProvider = NotifierProvider<SessionEpoch, int>(
  SessionEpoch.new,
);

class SessionEpoch extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Set when the user signs in; the app shows the Pro offer once (full page
/// before the first company, a modal afterwards) and then clears it.
final loginUpsellProvider = NotifierProvider<LoginUpsell, bool>(
  LoginUpsell.new,
);

class LoginUpsell extends Notifier<bool> {
  @override
  bool build() => false;

  void arm() => state = true;

  void consume() => state = false;
}
