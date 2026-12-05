-- =============================================================================
-- Checkout before company setup (2026-12-05)
--
-- A user can buy Pro (or start the card-first trial) from the plans page
-- before creating a company. The Stripe customer/subscription is kept on the
-- user (owner_billing) and moves to the first company they create.
--
--   * owner_billing: one row per user. Readable by that user; written only by
--     the billing Edge Functions (service role) and the companies trigger.
--   * set_owner_billing(): Stripe webhook keeps the row in sync.
--   * companies_attach_owner_billing: when the user creates their company,
--     it gets the plan, Stripe ids and trial from owner_billing.
-- =============================================================================

create table if not exists public.owner_billing (
  user_id                uuid primary key references auth.users (id) on delete cascade,
  plan                   text not null default 'free' check (plan in ('free', 'pro')),
  stripe_customer_id     text,
  stripe_subscription_id text,
  trial_ends_at          timestamptz,
  trial_used             boolean not null default false,
  company_id             uuid references public.companies (id) on delete set null,
  updated_at             timestamptz not null default now()
);

alter table public.owner_billing enable row level security;

drop policy if exists owner_billing_select on public.owner_billing;
create policy owner_billing_select on public.owner_billing
  for select to authenticated
  using (user_id = auth.uid());

revoke insert, update, delete on public.owner_billing from anon, authenticated;

-- Billing only (Stripe webhook): plan of a user who has no company yet.
create or replace function public.set_owner_billing(
  p_user uuid,
  p_plan text,
  p_stripe_customer_id text,
  p_stripe_subscription_id text,
  p_trial_ends_at timestamptz default null,
  p_trial_used boolean default false
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_plan not in ('free', 'pro') then
    raise exception 'Unknown plan %.', p_plan;
  end if;
  if p_trial_used then
    insert into public.plan_trials (owner_id) values (p_user)
    on conflict (owner_id) do nothing;
  end if;
  insert into public.owner_billing as b
    (user_id, plan, stripe_customer_id, stripe_subscription_id, trial_ends_at, trial_used, updated_at)
  values
    (p_user, p_plan, p_stripe_customer_id, p_stripe_subscription_id, p_trial_ends_at, p_trial_used, now())
  on conflict (user_id) do update
    set plan = excluded.plan,
        stripe_customer_id = coalesce(excluded.stripe_customer_id, b.stripe_customer_id),
        stripe_subscription_id = coalesce(excluded.stripe_subscription_id, b.stripe_subscription_id),
        trial_ends_at = excluded.trial_ends_at,
        trial_used = b.trial_used or excluded.trial_used,
        updated_at = now();
end;
$$;

revoke execute on function public.set_owner_billing(uuid, text, text, text, timestamptz, boolean) from public, anon, authenticated;
grant execute on function public.set_owner_billing(uuid, text, text, text, timestamptz, boolean) to service_role;

-- The first company a user creates inherits what they bought before setup.
create or replace function public.companies_attach_owner_billing()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_billing public.owner_billing;
begin
  select * into v_billing
    from public.owner_billing
   where user_id = new.owner_id and company_id is null
   for update;
  if not found or v_billing.stripe_customer_id is null then
    return null;
  end if;

  perform set_config('invoicevelo.plan_write', 'on', true);
  update public.companies
     set plan = v_billing.plan,
         pro_since = case when v_billing.plan = 'pro' then now() else null end,
         stripe_customer_id = v_billing.stripe_customer_id,
         stripe_subscription_id = v_billing.stripe_subscription_id,
         trial_ends_at = v_billing.trial_ends_at,
         trial_used = trial_used or v_billing.trial_used
   where id = new.id;
  perform set_config('invoicevelo.plan_write', 'off', true);

  update public.owner_billing
     set company_id = new.id, updated_at = now()
   where user_id = new.owner_id;
  return null;
end;
$$;

revoke execute on function public.companies_attach_owner_billing() from public, anon, authenticated;

drop trigger if exists companies_attach_owner_billing on public.companies;
create trigger companies_attach_owner_billing
  after insert on public.companies
  for each row execute function public.companies_attach_owner_billing();
