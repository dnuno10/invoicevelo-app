// Starts Stripe Checkout for InvoiceVelo Pro ($9.99/month).
// POST { company_id, return_url } with the user's Supabase JWT.
// Returns { url } to redirect the browser to.

import {
  adminClient,
  callerCompany,
  corsHeaders,
  json,
  requireEnv,
  safeReturnUrl,
  stripeClient,
} from "../_shared/billing.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  try {
    const body = await req.json().catch(() => ({}));
    const companyId = String(body.company_id ?? "");
    if (!companyId) return json({ error: "company_id is required." }, 400);

    const { email, userId, company } = await callerCompany(req, companyId);
    const stripe = stripeClient();

    // Already subscribed: send them to the billing portal instead.
    if (company.stripe_subscription_id) {
      const sub = await stripe.subscriptions
        .retrieve(company.stripe_subscription_id)
        .catch(() => null);
      if (sub && ["active", "trialing", "past_due"].includes(sub.status)) {
        return json({ error: "This company already has Pro. Use Manage billing." }, 409);
      }
    }

    // One Stripe customer per company.
    let customerId = company.stripe_customer_id;
    if (!customerId) {
      const customer = await stripe.customers.create({
        email: email || undefined,
        name: company.name || undefined,
        metadata: { company_id: company.id, user_id: userId },
      });
      customerId = customer.id;
      const { error } = await adminClient()
        .from("companies")
        .update({ stripe_customer_id: customerId })
        .eq("id", company.id);
      if (error) throw error;
    }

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

    const session = await stripe.checkout.sessions.create({
      mode: "subscription",
      customer: customerId,
      client_reference_id: company.id,
      line_items: [{ price: requireEnv("STRIPE_PRICE_ID"), quantity: 1 }],
      subscription_data: { metadata: { company_id: company.id } },
      metadata: { company_id: company.id },
      allow_promotion_codes: true,
      automatic_tax: {
        enabled: Deno.env.get("STRIPE_AUTOMATIC_TAX") === "true",
      },
      customer_update: Deno.env.get("STRIPE_AUTOMATIC_TAX") === "true"
        ? { address: "auto", name: "auto" }
        : undefined,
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
