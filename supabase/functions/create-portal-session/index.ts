// Opens the Stripe customer portal (change card, invoices, cancel).
// POST { company_id?, return_url, flow? } with the user's Supabase JWT.
//   * flow: "cancel" opens the portal straight on the cancel screen.
// Returns { url }.

import {
  callerCompany,
  callerUser,
  corsHeaders,
  json,
  ownerBilling,
  safeReturnUrl,
  stripeClient,
} from "../_shared/billing.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  try {
    const body = await req.json().catch(() => ({}));
    const companyId = String(body.company_id ?? "").trim();

    // With a company: its billing. Without one: what the user bought on the
    // plans page before company setup.
    let customerId: string | null;
    let subscriptionId: string | null;
    if (companyId) {
      const { company } = await callerCompany(req, companyId);
      customerId = company.stripe_customer_id;
      subscriptionId = company.stripe_subscription_id;
    } else {
      const { userId } = await callerUser(req);
      const billing = await ownerBilling(userId);
      customerId = billing?.stripe_customer_id ?? null;
      subscriptionId = billing?.stripe_subscription_id ?? null;
    }
    if (!customerId) {
      return json({ error: "There is no billing account yet." }, 404);
    }

    const stripe = stripeClient();
    const returnUrl = safeReturnUrl(body.return_url);

    // "Cancel subscription": skip the portal home and show the cancel step,
    // as long as there is a live subscription to cancel.
    let cancelFlow = false;
    if (body.flow === "cancel" && subscriptionId) {
      const sub = await stripe.subscriptions.retrieve(subscriptionId).catch(() => null);
      cancelFlow = !!sub && ["active", "trialing", "past_due"].includes(sub.status) &&
        !sub.cancel_at_period_end;
    }

    const session = await stripe.billingPortal.sessions.create({
      customer: customerId,
      return_url: returnUrl,
      ...(cancelFlow && subscriptionId
        ? {
          flow_data: {
            type: "subscription_cancel" as const,
            subscription_cancel: { subscription: subscriptionId },
            after_completion: {
              type: "redirect" as const,
              redirect: { return_url: returnUrl },
            },
          },
        }
        : {}),
    });
    return json({ url: session.url });
  } catch (error) {
    if (error instanceof Response) return error;
    console.error("create-portal-session", error);
    return json({ error: "Could not open billing. Try again." }, 500);
  }
});
