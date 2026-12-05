-- =============================================================================
-- Card-first Pro trial (2026-12-05)
--
-- The 14-day Pro trial now starts in Stripe Checkout: the card is saved first
-- and Stripe charges $9.99 when the trial ends. The old no-card trial
-- (start_pro_trial) is turned off.
--
--   * set_company_trial(): called by the Stripe webhook (service role) to
--     record that the company (and its owner) used the trial, and until when.
--   * start_pro_trial(): now refuses, so the no-card trial can't be started
--     from an old app version or the API.
-- =============================================================================

create or replace function public.set_company_trial(
  p_company uuid,
  p_trial_ends_at timestamptz
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
begin
  select owner_id into v_owner from public.companies where id = p_company;
  if v_owner is null then
    raise exception 'Company not found.';
  end if;
  -- One trial per owner, across all of their companies.
  insert into public.plan_trials (owner_id) values (v_owner)
  on conflict (owner_id) do nothing;
  perform set_config('invoicevelo.plan_write', 'on', true);
  update public.companies
     set trial_used = true,
         trial_ends_at = p_trial_ends_at
   where id = p_company;
  perform set_config('invoicevelo.plan_write', 'off', true);
end;
$$;

revoke execute on function public.set_company_trial(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.set_company_trial(uuid, timestamptz) to service_role;

create or replace function public.start_pro_trial(p_company uuid default null)
returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception 'Start your free trial from checkout: add a card and you won''t be charged for 14 days.';
end;
$$;
