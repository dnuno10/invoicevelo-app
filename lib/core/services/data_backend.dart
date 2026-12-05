import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/data/seed_data.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Where the signed-in account keeps its data.
///
/// Real accounts (a Supabase session) read and write the Supabase database,
/// so the same data shows up on every device and browser. The demo account
/// ([demoAccountEmail]) and tests run on the on-device [LocalDatabase].
abstract final class DataBackend {
  /// The Supabase client, or null when Supabase is not initialized (tests).
  static SupabaseClient? get client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static bool get usesSupabase {
    final localEmail = (LocalDatabase.instance.sessionEmail ?? '')
        .toLowerCase();
    if (localEmail == demoAccountEmail) return false;
    final session = client?.auth.currentSession;
    if (session == null) return false;
    return (session.user.email ?? '').toLowerCase() != demoAccountEmail;
  }
}

/// Last plan status read from the server, for code that runs outside
/// providers (the PDF engine). Updated by the subscription repositories.
abstract final class PlanStatusCache {
  static bool? isPro;
}
