// Shared helpers for the billing Edge Functions.
//
// Secrets (Supabase Dashboard → Edge Functions → Secrets):
//   STRIPE_SECRET_KEY      sk_live_… / sk_test_…  (never in the repo)
//   STRIPE_PRICE_ID        price_…  (InvoiceVelo Pro, $9.99/month)
//   STRIPE_WEBHOOK_SECRET  whsec_…  (from the webhook endpoint in Stripe)
//   STRIPE_AUTOMATIC_TAX   "true" to let Stripe Tax add sales tax (optional)
// SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY are provided
// by Supabase automatically.

import Stripe from "npm:stripe@17.7.0";
import {
  createClient,
  type SupabaseClient,
} from "npm:@supabase/supabase-js@2.49.4";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

export function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`Missing secret ${name}.`);
  return value;
}

export function stripeClient(): Stripe {
  return new Stripe(requireEnv("STRIPE_SECRET_KEY"), {
    apiVersion: "2025-02-24.acacia",
    httpClient: Stripe.createFetchHttpClient(),
  });
}

/** Service-role client: bypasses RLS, may write the plan columns. */
export function adminClient(): SupabaseClient {
  return createClient(
    requireEnv("SUPABASE_URL"),
    requireEnv("SUPABASE_SERVICE_ROLE_KEY"),
    { auth: { persistSession: false } },
  );
}

/** Client acting as the caller (their JWT), so RLS and role checks apply. */
export function userClient(req: Request): SupabaseClient {
  return createClient(
    requireEnv("SUPABASE_URL"),
    requireEnv("SUPABASE_ANON_KEY"),
    {
      auth: { persistSession: false },
      global: {
        headers: { Authorization: req.headers.get("Authorization") ?? "" },
      },
    },
  );
}

export interface CallerCompany {
  userId: string;
  email: string;
  company: {
    id: string;
    name: string;
    stripe_customer_id: string | null;
    stripe_subscription_id: string | null;
    owner_id: string;
    trial_used: boolean;
  };
}

/**
 * Resolves the signed-in user and checks they administer [companyId].
 * Throws a Response (401/403/404) when not allowed.
 */
/** The signed-in caller (no company needed). */
export async function callerUser(
  req: Request,
): Promise<{ userId: string; email: string }> {
  const { data: auth, error } = await userClient(req).auth.getUser();
  if (error || !auth.user) {
    throw json({ error: "Your session expired. Sign in again." }, 401);
  }
  return { userId: auth.user.id, email: auth.user.email ?? "" };
}

export interface OwnerBilling {
  user_id: string;
  plan: string;
  stripe_customer_id: string | null;
  stripe_subscription_id: string | null;
  trial_used: boolean;
  company_id: string | null;
}

/** Billing a user bought before creating a company (owner_billing row). */
export async function ownerBilling(userId: string): Promise<OwnerBilling | null> {
  const { data, error } = await adminClient()
    .from("owner_billing")
    .select("user_id, plan, stripe_customer_id, stripe_subscription_id, trial_used, company_id")
    .eq("user_id", userId)
    .maybeSingle();
  if (error) throw error;
  return data as OwnerBilling | null;
}

export async function callerCompany(
  req: Request,
  companyId: string,
): Promise<CallerCompany> {
  const user = userClient(req);
  const { data: auth, error: authError } = await user.auth.getUser();
  if (authError || !auth.user) {
    throw json({ error: "Your session expired. Sign in again." }, 401);
  }
  const { data: isAdmin, error: roleError } = await user.rpc(
    "is_company_admin",
    { p_company: companyId },
  );
  if (roleError || isAdmin !== true) {
    throw json({ error: "Only company admins can manage billing." }, 403);
  }
  const { data: company, error } = await adminClient()
    .from("companies")
    .select("id, name:trade_name, stripe_customer_id, stripe_subscription_id, owner_id, trial_used")
    .eq("id", companyId)
    .single();
  if (error) {
    console.error("callerCompany", error);
    throw json({ error: "Could not load the company billing details." }, 500);
  }
  if (!company) throw json({ error: "Company not found." }, 404);
  return { userId: auth.user.id, email: auth.user.email ?? "", company };
}

const APP_URL = Deno.env.get("APP_URL") ?? "https://app.invoicevelo.com";

/**
 * Stripe may only send the browser back to the app itself (production
 * domain over https, or localhost while developing). Anything else falls
 * back to the app's Settings page.
 */
export function safeReturnUrl(value: unknown): string {
  const fallback = `${APP_URL.replace(/\/+$/, "")}/#/settings`;
  if (typeof value !== "string") return fallback;
  try {
    const url = new URL(value);
    const appHost = new URL(APP_URL).hostname;
    const isApp = url.protocol === "https:" && url.hostname === appHost;
    const isLocal = url.hostname === "localhost" || url.hostname === "127.0.0.1";
    return isApp || isLocal ? url.toString() : fallback;
  } catch {
    return fallback;
  }
}
