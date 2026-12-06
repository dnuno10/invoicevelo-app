// Starts Stripe Checkout for InvoiceVelo Pro ($9.99/month).
// First time: a 7-day trial. The card is saved now and charged when it ends.
// POST { company_id?, return_url, trial? } with the user's Supabase JWT.
//   * trial: false skips the trial and charges $9.99 today ("buy now").
//   * With company_id: the subscription belongs to that company.
//   * Without it (plans page before company setup): it is kept on the user
//     (owner_billing) and moves to the first company they create.
// Returns { url } to redirect the browser to.

import {
  adminClient,
  callerCompany,
  callerUser,
  corsHeaders,
  json,
  ownerBilling,
  requireEnv,
  safeReturnUrl,
  stripeClient,
} from "../_shared/billing.ts";

const TRIAL_DAYS = 7;
const LIVE_STATUSES = ["active", "trialing", "past_due"];

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  try {
    const body = await req.json().catch(() => ({}));
    const companyId = String(body.company_id ?? "").trim();
    const stripe = stripeClient();
    const db = adminClient();

    // Who pays, and what we already know about them.
    let userId: string;
    let email: string;
    let ownerId: string;
    let customerId: string | null;
    let subscriptionId: string | null;
    let trialUsed: boolean;
    let companyName = "";
    // Where a new Stripe customer id is saved.
    let saveCustomer: (id: string) => Promise<void>;
    // Metadata that tells the webhook who the subscription belongs to.
    let metadata: Record<string, string>;

    if (companyId) {
      const caller = await callerCompany(req, companyId);
      const company = caller.company;
      userId = caller.userId;
      email = caller.email;
      ownerId = company.owner_id;
      customerId = company.stripe_customer_id;
      subscriptionId = company.stripe_subscription_id;
      trialUsed = company.trial_used;
      companyName = company.name;
      metadata = { company_id: company.id };
      saveCustomer = async (id) => {
        const { error } = await db
          .from("companies")
          .update({ stripe_customer_id: id })
          .eq("id", company.id);
        if (error) throw error;
      };
    } else {
      const caller = await callerUser(req);
      userId = caller.userId;
      email = caller.email;
      ownerId = userId;
      const billing = await ownerBilling(userId);
      if (billing?.company_id) {
        return json({ error: "Open Settings → Plan in your company to manage Pro." }, 409);
      }
      customerId = billing?.stripe_customer_id ?? null;
      subscriptionId = billing?.stripe_subscription_id ?? null;
      trialUsed = billing?.trial_used ?? false;
      metadata = { user_id: userId };
      saveCustomer = async (id) => {
        const { error } = await db
          .from("owner_billing")
          .upsert({ user_id: userId, stripe_customer_id: id }, { onConflict: "user_id" });
        if (error) throw error;
      };
    }

    // Already subscribed: send them to the billing portal instead.
    if (subscriptionId) {
      const sub = await stripe.subscriptions.retrieve(subscriptionId).catch(() => null);
      if (sub && LIVE_STATUSES.includes(sub.status)) {
        return json({ error: "You already have Pro. Use Manage billing." }, 409);
      }
    }

    // One Stripe customer per company (or per user before setup).
    if (!customerId) {
      const customer = await stripe.customers.create({
        email: email || undefined,
        name: companyName || undefined,
        metadata: { ...metadata, user_id: userId },
      });
      customerId = customer.id;
      await saveCustomer(customerId);
    }

    // 7-day trial, card first: once per owner (across all their companies).
    const { data: pastTrial, error: trialError } = await db
      .from("plan_trials")
      .select("owner_id")
      .eq("owner_id", ownerId)
      .maybeSingle();
    if (trialError) throw trialError;
    const wantsTrial = body.trial !== false;
    const trialDays = wantsTrial && !trialUsed && !pastTrial ? TRIAL_DAYS : 0;

    const returnUrl = safeReturnUrl(body.return_url);
    const withParam = (status: string) => {
      const url = new URL(returnUrl);
      // Hash routes (/#/settings) keep the query inside the fragment.
      if (url.hash) {
        const sep = url.hash.includes("?") ? "&" : "?";
        url.hash = `${url.hash}${sep}billing=${status}`;
      } else {
        url.searchParams.set("billing", status);
      }
      return url.toString();
    };

    const automaticTax = Deno.env.get("STRIPE_AUTOMATIC_TAX") === "true";
    const session = await stripe.checkout.sessions.create({
      mode: "subscription",
      customer: customerId,
      client_reference_id: companyId || undefined,
      line_items: [{ price: requireEnv("STRIPE_PRICE_ID"), quantity: 1 }],
      // Card is always collected; Stripe charges when the trial ends and
      // cancels the subscription if there is no card to charge.
      payment_method_collection: "always",
      subscription_data: {
        metadata,
        ...(trialDays > 0
          ? {
            trial_period_days: trialDays,
            trial_settings: {
              end_behavior: { missing_payment_method: "cancel" },
            },
          }
          : {}),
      },
      metadata,
      allow_promotion_codes: true,
      // USD only: no local-currency conversion (Stripe Adaptive Pricing).
      adaptive_pricing: { enabled: false },
      automatic_tax: { enabled: automaticTax },
      customer_update: automaticTax ? { address: "auto", name: "auto" } : undefined,
      success_url: withParam("success"),
      cancel_url: withParam("cancel"),
    });

    return json({ url: session.url });
  } catch (error) {
    if (error instanceof Response) return error;
    console.error("create-checkout-session", error);
    return json({ error: "Could not start checkout. Try again." }, 500);
  }
});
