/// Supabase project used by InvoiceVelo.
///
/// The publishable key is meant to ship in client apps: every table is
/// protected by Row Level Security (see supabase/schema.sql). Override both
/// values at build time with --dart-define for other environments.
class SupabaseConfig {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://pptqhnvrreesqswrlxza.supabase.co',
  );

  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_uJxbvNJ01gcL9BWbTLcStA_PJrSeKE7',
  );
}
