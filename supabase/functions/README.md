# Billing (Stripe) Edge Functions

| Function | Called by | What it does |
|---|---|---|
| `create-checkout-session` | the app ("Upgrade to Pro", "Subscribe") | Creates the Stripe customer for the company (once) and a Checkout session for Pro. |
| `create-portal-session` | the app ("Manage billing") | Opens the Stripe customer portal (card, invoices, cancel). |
| `stripe-webhook` | Stripe | Keeps `companies.plan` in sync through `set_company_plan`. |

## Secrets

Supabase Dashboard → Edge Functions → Secrets:

| Name | Value |
|---|---|
| `STRIPE_SECRET_KEY` | `sk_live_…` (or `sk_test_…` while testing). Never commit it. |
| `STRIPE_PRICE_ID` | `price_…` of InvoiceVelo Pro ($9.99/month). |
| `STRIPE_WEBHOOK_SECRET` | `whsec_…` from the webhook endpoint below. |
| `STRIPE_AUTOMATIC_TAX` | Optional. `true` only after Stripe Tax is set up. |
| `APP_URL` | `https://app.invoicevelo.com`. Stripe may only return to this host (or localhost). |

## Deploy

```sh
supabase login                      # with the account that owns the project
supabase link --project-ref pptqhnvrreesqswrlxza
supabase functions deploy create-checkout-session
supabase functions deploy create-portal-session
supabase functions deploy stripe-webhook --no-verify-jwt
```

## Stripe setup

1. Developers → Webhooks → Add endpoint:
   `https://pptqhnvrreesqswrlxza.supabase.co/functions/v1/stripe-webhook`
   Events: `checkout.session.completed`, `customer.subscription.created`,
   `customer.subscription.updated`, `customer.subscription.deleted`.
   Copy its signing secret into `STRIPE_WEBHOOK_SECRET`.
2. Settings → Billing → Customer portal: activate it (update payment method,
   view invoices, cancel subscription).

Test mode and live mode have separate keys, prices and webhooks: switching
means changing the three secrets.
