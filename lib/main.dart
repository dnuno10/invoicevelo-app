import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:invoicevelo/app.dart';
import 'package:invoicevelo/core/config/supabase_config.dart';
import 'package:invoicevelo/core/data/local_database.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([
    LocalDatabase.instance.init(),
    Supabase.initialize(
      url: SupabaseConfig.url,
      anonKey: SupabaseConfig.publishableKey,
    ),
  ]);
  runApp(ProviderScope(child: InvoiceVeloApp()));
}
