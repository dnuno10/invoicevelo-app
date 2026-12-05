# InvoiceVelo

Estimates, invoices, US sales tax and payments for small businesses.

## Run

```bash
flutter pub get
flutter run -d chrome
```

Sign in with `demo@invoicevelo.com` and any 8-digit code to load a demo company (Austin, TX). Any other email starts an empty workspace.

Data is stored locally in the browser (`shared_preferences`) until the new backend is connected. Repositories live in `lib/core/services/app_repositories.dart`; a backend only needs new implementations of those interfaces.
