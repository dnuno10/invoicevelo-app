// Opens the Stripe customer portal (change card, invoices, cancel).
// POST { company_id?, return_url } with the user's Supabase JWT.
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
    if (companyId) {
      const { company } = await callerCompany(req, companyId);
      customerId = company.stripe_customer_id;
    } else {
      const { userId } = await callerUser(req);
      customerId = (await ownerBilling(userId))?.stripe_customer_id ?? null;
    }
    if (!customerId) {
      return json({ error: "There is no billing account yet." }, 404);
    }

    const session = await stripeClient().billingPortal.sessions.create({
      customer: customerId,
      return_url: safeReturnUrl(body.return_url),
    });
    return json({ url: session.url });
  } catch (error) {
    if (error instanceof Response) return error;
    console.error("create-portal-session", error);
    return json({ error: "Could not open billing. Try again." }, 500);
  }
});
