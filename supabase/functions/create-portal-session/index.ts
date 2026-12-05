// Opens the Stripe customer portal (change card, invoices, cancel).
// POST { company_id, return_url } with the user's Supabase JWT.
// Returns { url }.

import {
  callerCompany,
  corsHeaders,
  json,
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

    const { company } = await callerCompany(req, companyId);
    if (!company.stripe_customer_id) {
      return json({ error: "There is no billing account for this company yet." }, 404);
    }

    const session = await stripeClient().billingPortal.sessions.create({
      customer: company.stripe_customer_id,
      return_url: safeReturnUrl(body.return_url),
    });
    return json({ url: session.url });
  } catch (error) {
    if (error instanceof Response) return error;
    console.error("create-portal-session", error);
    return json({ error: "Could not open billing. Try again." }, 500);
  }
});
