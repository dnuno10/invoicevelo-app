# InvoiceVelo

Estimates, invoices, US sales tax and payments for small businesses.

## Run

```bash
flutter pub get
flutter run -d chrome
```

Sign in with `demo@invoicevelo.com` and any 8-digit code to load a demo company (Austin, TX). Any other email starts an empty workspace.

Real accounts are stored in Supabase (`lib/core/services/supabase_repositories.dart`); the demo company stays in the browser (`shared_preferences`, `lib/core/services/app_repositories.dart`). Pro billing runs through Stripe Checkout with a 14-day card-first trial (`supabase/functions/`).
