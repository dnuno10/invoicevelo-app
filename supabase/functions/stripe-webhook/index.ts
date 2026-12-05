// Stripe → Supabase: keeps companies.plan in sync with the subscription.
// Deploy WITHOUT JWT verification (Stripe signs the request instead):
//   supabase functions deploy stripe-webhook --no-verify-jwt
// Stripe endpoint events: checkout.session.completed,
// customer.subscription.created, customer.subscription.updated,
// customer.subscription.deleted.

import Stripe from "npm:stripe@17.7.0";
import { adminClient, json, requireEnv, stripeClient } from "../_shared/billing.ts";

const cryptoProvider = Stripe.createSubtleCryptoProvider();

// Statuses that keep Pro on. past_due keeps access while Stripe retries the
// card; it drops to Free when the subscription ends up canceled/unpaid.
const PRO_STATUSES = new Set(["active", "trialing", "past_due"]);

async function syncSubscription(
  stripe: Stripe,
  subscriptionId: string,
  fallbackCompanyId?: string | null,
) {
  const sub = await stripe.subscriptions.retrieve(subscriptionId);
  const customerId = typeof sub.customer === "string" ? sub.customer : sub.customer.id;
  const db = adminClient();

  let companyId = sub.metadata?.company_id || fallbackCompanyId || null;
  if (!companyId) {
    const { data } = await db
      .from("companies")
      .select("id")
      .eq("stripe_customer_id", customerId)
      .maybeSingle();
    companyId = data?.id ?? null;
  }
  if (!companyId) {
    // Bought on the plans page before company setup: keep it on the user.
    // It moves to their company when they create it.
    const userId = sub.metadata?.user_id;
    if (!userId) {
      console.warn("stripe-webhook: no company or user for subscription", subscriptionId);
      return;
    }
    const { data: billing } = await db
      .from("owner_billing")
      .select("stripe_subscription_id")
      .eq("user_id", userId)
      .maybeSingle();
    const isProNow = PRO_STATUSES.has(sub.status);
    const currentSub = billing?.stripe_subscription_id;
    if (currentSub && currentSub !== sub.id && !isProNow) return;
    const { error } = await db.rpc("set_owner_billing", {
      p_user: userId,
      p_plan: isProNow ? "pro" : "free",
      p_stripe_customer_id: customerId,
      p_stripe_subscription_id: sub.id,
      p_trial_ends_at: isProNow && sub.status === "trialing" && sub.trial_end
        ? new Date(sub.trial_end * 1000).toISOString()
        : null,
      p_trial_used: Boolean(sub.trial_end),
    });
    if (error) throw error;
    return;
  }

  // A newer subscription may already be active: ignore events of an old one.
  const { data: company } = await db
    .from("companies")
    .select("stripe_subscription_id")
    .eq("id", companyId)
    .maybeSingle();
  const current = company?.stripe_subscription_id;
  const isPro = PRO_STATUSES.has(sub.status);
  if (current && current !== sub.id && !isPro) return;

  const { error } = await db.rpc("set_company_plan", {
    p_company: companyId,
    p_plan: isPro ? "pro" : "free",
    p_stripe_customer_id: customerId,
    p_stripe_subscription_id: sub.id,
  });
  if (error) throw error;

  // Card-first trial: remember it was used (once per owner) and until when.
  // When the subscription stops being Pro during the trial, clear the date so
  // the trial doesn't keep Pro on by itself.
  if (sub.trial_end) {
    const ends = isPro && sub.status === "trialing"
      ? new Date(sub.trial_end * 1000).toISOString()
      : null;
    const { error: trialError } = await db.rpc("set_company_trial", {
      p_company: companyId,
      p_trial_ends_at: ends,
    });
    if (trialError) throw trialError;
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  const signature = req.headers.get("Stripe-Signature");
  if (!signature) return json({ error: "Missing signature." }, 400);

  const stripe = stripeClient();
  let event: Stripe.Event;
  try {
    event = await stripe.webhooks.constructEventAsync(
      await req.text(),
      signature,
      requireEnv("STRIPE_WEBHOOK_SECRET"),
      undefined,
      cryptoProvider,
    );
  } catch (error) {
    console.error("stripe-webhook: bad signature", error);
    return json({ error: "Invalid signature." }, 400);
  }

  try {
    switch (event.type) {
      case "checkout.session.completed": {
        const session = event.data.object as Stripe.Checkout.Session;
        if (session.mode === "subscription" && session.subscription) {
          const id = typeof session.subscription === "string"
            ? session.subscription
            : session.subscription.id;
          await syncSubscription(stripe, id, session.client_reference_id);
        }
        break;
      }
      case "customer.subscription.created":
      case "customer.subscription.updated":
      case "customer.subscription.deleted": {
        const sub = event.data.object as Stripe.Subscription;
        await syncSubscription(stripe, sub.id);
        break;
      }
      default:
        break;
    }
    return json({ received: true });
  } catch (error) {
    // 500 makes Stripe retry later.
    console.error("stripe-webhook", event.type, error);
    return json({ error: "Processing failed." }, 500);
  }
});
