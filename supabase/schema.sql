-- =============================================================================
-- InvoiceVelo — full database schema for Supabase (PostgreSQL 15+)
--
-- Run once on an empty project: Supabase Dashboard → SQL Editor → New query →
-- paste this file → Run. It is written to be re-runnable (IF NOT EXISTS /
-- CREATE OR REPLACE / DROP ... IF EXISTS), but it is meant for a fresh database.
--
-- Contents
--   1. Extensions and generic helpers
--   2. Users, companies, membership and invitations
--   2b. Plans: Free / Pro limits (PLAN_LIMIT errors, usage, trial)
--   3. Customers, vendors, catalog (categories, materials, products)
--   4. Estimates & invoices (documents, lines, numbering, audit trail)
--   5. Money: income (payments), expenses, recurring expenses
--   6. Reminders
--   7. Business rules (triggers): totals, sales tax, locking, payments, status
--   8. RPC functions called by the app
--   9. Reporting views
--  10. Row Level Security (multi-company isolation)
--  11. Storage buckets (logos, product images)
--  12. Grants
--
-- Conventions
--   * Column names match the app's JSON (snake_case) so repositories can map
--     models 1:1. Exceptions: line/component order is `sort_order` (ORDER is a
--     reserved word in SQL and in PostgREST), and empty ids must be sent as
--     NULL, not '' (uuid columns).
--   * Enum-like values are stored as text with CHECK constraints, using the
--     exact keys the app uses (e.g. 'partiallyPaid', 'net30', 'soleProprietor').
--   * Money: numeric(14,2). Unit prices, costs and quantities: numeric(14,4).
--     Percentages: numeric(7,4).
--   * Every business table carries company_id. It defaults to the user's
--     active company, so the app may omit it on insert.
--   * Never store a full SSN: vendors keep only the last 4 digits of the TIN.
-- =============================================================================


-- =============================================================================
-- 1. Extensions and generic helpers
-- =============================================================================

create extension if not exists pgcrypto with schema extensions;

-- Keeps updated_at current on every UPDATE.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- Returns NULL instead of raising when the text is not a uuid.
create or replace function public.try_uuid(p_value text)
returns uuid
language plpgsql
immutable
as $$
begin
  return p_value::uuid;
exception when others then
  return null;
end;
$$;

-- Days for each payment-terms key (custom → NULL, the user picks the date).
create or replace function public.payment_terms_days(p_terms text)
returns integer
language sql
immutable
as $$
  select case p_terms
    when 'dueOnReceipt' then 0
    when 'net7' then 7
    when 'net10' then 10
    when 'net15' then 15
    when 'net30' then 30
    when 'twoTenNet30' then 30
    when 'net45' then 45
    when 'net60' then 60
    when 'net90' then 90
    else null
  end;
$$;

-- IRS 1099-NEC reporting threshold: $600 through tax year 2025,
-- $2,000 for payments made from 2026 on.
create or replace function public.form_1099_threshold(p_year integer)
returns numeric
language sql
immutable
as $$
  select case when p_year >= 2026 then 2000::numeric else 600::numeric end;
$$;

-- Next occurrence for the app's RecurrenceFrequency keys.
create or replace function public.next_recurrence_date(p_date date, p_frequency text)
returns date
language plpgsql
immutable
as $$
declare
  d date := p_date;
begin
  case p_frequency
    when 'everyDay' then return d + 1;
    when 'weekdays' then
      d := d + 1;
      while extract(isodow from d) in (6, 7) loop d := d + 1; end loop;
      return d;
    when 'weekend' then
      d := d + 1;
      while extract(isodow from d) not in (6, 7) loop d := d + 1; end loop;
      return d;
    when 'everyWeek' then return d + 7;
    when 'everyTwoWeeks' then return d + 14;
    when 'everyFourWeeks' then return d + 28;
    when 'everyMonth' then return (d + interval '1 month')::date;
    when 'everyTwoMonths' then return (d + interval '2 months')::date;
    when 'everyThreeMonths' then return (d + interval '3 months')::date;
    when 'everyFourMonths' then return (d + interval '4 months')::date;
    when 'everySixMonths' then return (d + interval '6 months')::date;
    when 'everyYear' then return (d + interval '1 year')::date;
    else return null;
  end case;
end;
$$;

-- Shared value lists (used in CHECK constraints below).
--   payment terms : dueOnReceipt net7 net10 net15 net30 net45 net60 net90 twoTenNet30 custom
--   payment method: ach wire check card cash zelle venmo paypal other
--   recurrence    : none everyDay weekdays weekend everyWeek everyTwoWeeks everyFourWeeks
--                   everyMonth everyTwoMonths everyThreeMonths everyFourMonths
--                   everySixMonths everyYear


-- =============================================================================
-- 2. Users, companies, membership and invitations
-- =============================================================================

-- One row per auth user (created automatically on sign-up).
create table if not exists public.profiles (
  id                uuid primary key references auth.users (id) on delete cascade,
  name              text not null default '',
  phone             text not null default '',
  email             text not null default '',
  dark_mode         boolean not null default false,
  active            boolean not null default true,
  active_company_id uuid,                      -- FK added after companies
  last_access_at    timestamptz not null default now(),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create index if not exists profiles_email_idx on public.profiles (lower(email));

-- Company the signed-in user is working in. Used as the default company_id.
create or replace function public.current_company_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select active_company_id from public.profiles where id = auth.uid();
$$;

create table if not exists public.companies (
  id                      uuid primary key default gen_random_uuid(),
  owner_id                uuid not null default auth.uid() references auth.users (id),
  logo_url                text not null default '',
  legal_name              text not null default '',
  trade_name              text not null check (length(trim(trade_name)) > 0),
  ein                     text not null default ''
                          check (ein = '' or ein ~ '^\d{2}-?\d{7}$'),
  address                 text not null default '',
  -- {street, apartment_suite, city, state, postal_code, country}
  postal_address          jsonb not null default
    '{"street":"","apartment_suite":"","city":"","state":"","postal_code":"","country":"United States"}'::jsonb
                          check (jsonb_typeof(postal_address) = 'object'),
  phone                   text not null default '',
  email                   text not null default '',
  website                 text not null default '',
  sales_tax_permit        text not null default '',
  fiscal_year_start_month smallint not null default 1
                          check (fiscal_year_start_month between 1 and 12),
  accounting_basis        text not null default 'cash'
                          check (accounting_basis in ('cash', 'accrual')),
  default_payment_terms   text not null default 'net30'
                          check (default_payment_terms in ('dueOnReceipt','net7','net10','net15','net30','net45','net60','net90','twoTenNet30','custom')),
  payment_instructions    text not null default '',
  estimate_prefix         text not null default 'EST-',
  invoice_prefix          text not null default 'INV-',
  late_fee_percent        numeric(5,2) not null default 0
                          check (late_fee_percent between 0 and 25),
  estimate_valid_days     integer not null default 30
                          check (estimate_valid_days between 1 and 365),
  primary_color           text not null default '#3370FF' check (primary_color ~ '^#[0-9A-Fa-f]{6}$'),
  secondary_color         text not null default '#111832' check (secondary_color ~ '^#[0-9A-Fa-f]{6}$'),
  background_color        text not null default '#F7F9FC' check (background_color ~ '^#[0-9A-Fa-f]{6}$'),
  neutral_color           text not null default '#1F2937' check (neutral_color ~ '^#[0-9A-Fa-f]{6}$'),
  selected_theme          text not null default 'corporate',
  notes_default           text not null default 'Thank you for your business!',
  private_notes_default   text not null default '',
  terms_default           text not null default 'Payment is due by the due date shown above. Please include the invoice number with your payment.',
  footer_default          text not null default '',
  -- {currency, language, time_zone, date_format, currency_format}
  localization            jsonb not null default
    '{"currency":"USD","language":"en-US","time_zone":"America/New_York","date_format":"MM/dd/yyyy","currency_format":"symbol_before"}'::jsonb
                          check (jsonb_typeof(localization) = 'object'),
  -- {rates:[{id,name,percent,state,components:[{name,percent}]}],
  --  default_rate, shipping_taxable, nexus_states:[..]}
  taxes                   jsonb not null default
    '{"rates":[],"default_rate":"","shipping_taxable":false,"nexus_states":[]}'::jsonb
                          check (jsonb_typeof(taxes) = 'object'
                                 and jsonb_typeof(taxes -> 'rates') = 'array'),
  -- {page_orientation, page_size, font_size, logo_size_mode, logo_size_value,
  --  primary_font, secondary_font, empty_columns_mode, show_paid_stamp,
  --  show_shipping_address, embed_attachments, show_page_number}
  document_design         jsonb not null default
    '{"page_orientation":"portrait","page_size":"Letter","font_size":18,"logo_size_mode":"percent","logo_size_value":24,"primary_font":"Arimo","secondary_font":"Arimo","empty_columns_mode":"show","show_paid_stamp":true,"show_shipping_address":false,"embed_attachments":false,"show_page_number":false}'::jsonb
                          check (jsonb_typeof(document_design) = 'object'),
  -- Code other users type to join this company.
  invitation_code         text not null unique
                          default upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)),
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now()
);

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'profiles_active_company_fk'
  ) then
    alter table public.profiles
      add constraint profiles_active_company_fk
      foreign key (active_company_id) references public.companies (id)
      on delete set null;
  end if;
end $$;

create table if not exists public.company_members (
  company_id uuid not null references public.companies (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  role       text not null default 'user' check (role in ('admin', 'user')),
  is_primary boolean not null default false,   -- owner; cannot be removed/demoted
  created_at timestamptz not null default now(),
  primary key (company_id, user_id)
);

create index if not exists company_members_user_idx on public.company_members (user_id);

create table if not exists public.team_invites (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references public.companies (id) on delete cascade,
  invited_by    uuid references public.profiles (id) on delete set null,
  invited_email text not null check (invited_email = lower(trim(invited_email))
                                     and invited_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  status        text not null default 'pending'
                check (status in ('pending', 'accepted', 'declined', 'revoked')),
  created_at    timestamptz not null default now(),
  responded_at  timestamptz
);

create unique index if not exists team_invites_one_pending_idx
  on public.team_invites (company_id, invited_email) where status = 'pending';
create index if not exists team_invites_email_idx on public.team_invites (invited_email);

-- Per-company sequential counters (document numbers).
create table if not exists public.entity_counters (
  company_id uuid not null references public.companies (id) on delete cascade,
  entity     text not null,           -- 'estimate' | 'invoice'
  last_value integer not null default 0,
  primary key (company_id, entity)
);

create or replace function public.is_company_member(p_company uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.company_members
    where company_id = p_company and user_id = auth.uid()
  );
$$;

create or replace function public.is_company_admin(p_company uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.company_members
    where company_id = p_company and user_id = auth.uid() and role = 'admin'
  );
$$;

-- Creates the profile when a user signs up (email OTP).
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, name)
  values (
    new.id,
    lower(coalesce(new.email, '')),
    coalesce(
      nullif(new.raw_user_meta_data ->> 'name', ''),
      split_part(coalesce(new.email, ''), '@', 1)
    )
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- =============================================================================
-- 2b. Plans: Free and Pro ($9.99/month)
--     Mirrors lib/core/plans/plan.dart. The plan belongs to the company: every
--     member of a Pro company (owner + 1 teammate) uses Pro.
--     Errors carry "[PLAN_LIMIT:<feature>]" so the app opens the upgrade prompt.
--     Billing (Stripe) will call set_company_plan() with the service role.
-- =============================================================================

alter table public.companies
  add column if not exists plan text not null default 'free'
    check (plan in ('free', 'pro')),
  add column if not exists trial_ends_at timestamptz,
  add column if not exists trial_used boolean not null default false,
  add column if not exists pro_since timestamptz,
  add column if not exists stripe_customer_id text,
  add column if not exists stripe_subscription_id text;

-- Documents (estimates + invoices) created on Free per company owner and
-- month. Kept per owner, not per company, so deleting and recreating the
-- company does not reset the limit; deleting a document does not give the
-- slot back either.
create table if not exists public.plan_usage (
  owner_id          uuid not null references auth.users (id) on delete cascade,
  period            text not null check (period ~ '^\d{4}-\d{2}$'),   -- 'YYYY-MM'
  documents_created integer not null default 0 check (documents_created >= 0),
  primary key (owner_id, period)
);

-- The 7-day trial is once per owner (survives deleting the company).
create table if not exists public.plan_trials (
  owner_id   uuid primary key references auth.users (id) on delete cascade,
  started_at timestamptz not null default now()
);

-- Plan limits in one place.
create or replace function public.plan_limit(p_key text)
returns integer
language sql
immutable
as $$
  select case p_key
    when 'free_documents_per_month' then 5
    when 'pro_team_invites'         then 1
    when 'free_tax_rates'           then 1
    when 'trial_days'               then 7
  end;
$$;

-- Pro features are unlocked: paid Pro or an active trial.
create or replace function public.company_is_pro(p_company uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select c.plan = 'pro' or coalesce(c.trial_ends_at > now(), false)
       from public.companies c where c.id = p_company),
    false
  );
$$;

-- True while a plan RPC (trial, billing) writes the plan columns.
create or replace function public.plan_write_allowed()
returns boolean
language sql
stable
as $$
  select coalesce(current_setting('invoicevelo.plan_write', true), '') = 'on'
      or coalesce(auth.role(), '') = 'service_role';
$$;

create or replace function public.raise_plan_limit(p_feature text, p_message text)
returns void
language plpgsql
as $$
begin
  raise exception '% [PLAN_LIMIT:%]', p_message, p_feature
    using errcode = 'P0001', hint = 'Upgrade to InvoiceVelo Pro.';
end;
$$;

-- Usage month in the company's time zone (falls back to UTC).
create or replace function public.plan_usage_period(p_company uuid)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tz text;
begin
  select nullif(c.localization ->> 'time_zone', '') into v_tz
    from public.companies c where c.id = p_company;
  if v_tz is null or not exists (select 1 from pg_timezone_names where name = v_tz) then
    v_tz := 'UTC';
  end if;
  return to_char(now() at time zone v_tz, 'YYYY-MM');
end;
$$;

-- Counts a new document on Free; refuses past the monthly limit.
create or replace function public.consume_document_slot(p_company uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner uuid;
  v_period text;
  v_used integer;
begin
  if public.company_is_pro(p_company) then
    return;
  end if;
  select owner_id into v_owner from public.companies where id = p_company;
  v_period := public.plan_usage_period(p_company);

  insert into public.plan_usage (owner_id, period)
  values (v_owner, v_period)
  on conflict (owner_id, period) do nothing;

  select documents_created into v_used
    from public.plan_usage
   where owner_id = v_owner and period = v_period
   for update;

  if v_used >= public.plan_limit('free_documents_per_month') then
    perform public.raise_plan_limit(
      'unlimitedDocuments',
      format('You''ve created %s documents this month — the Free limit. Go Pro to keep billing without limits.',
             public.plan_limit('free_documents_per_month'))
    );
  end if;

  update public.plan_usage
     set documents_created = documents_created + 1
   where owner_id = v_owner and period = v_period;
end;
$$;

-- Teammates besides the owner plus pending invitations.
create or replace function public.team_seats_used(p_company uuid, p_except_email text default '')
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select (select count(*) from public.company_members m
           where m.company_id = p_company and not m.is_primary)::integer
       + (select count(*) from public.team_invites i
           where i.company_id = p_company and i.status = 'pending'
             and i.invited_email <> lower(coalesce(p_except_email, '')))::integer;
$$;

-- Pro only, and at most one teammate. p_except_email: the person joining
-- (their own pending invitation already holds the seat).
create or replace function public.assert_team_seat_available(p_company uuid, p_except_email text default '')
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.company_is_pro(p_company) then
    perform public.raise_plan_limit(
      'team', 'Bring one teammate into your company with Pro. You both get Pro.');
  end if;
  if public.team_seats_used(p_company, p_except_email) >= public.plan_limit('pro_team_invites') then
    perform public.raise_plan_limit(
      'team',
      format('Pro includes %s teammate. Remove the current teammate or invitation to invite someone else.',
             public.plan_limit('pro_team_invites')));
  end if;
end;
$$;

-- Companies: plan columns only change through plan RPCs / billing; Free keeps
-- the default document design and one sales tax rate (values stored before a
-- downgrade stay valid).
create or replace function public.companies_plan_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (new.plan, new.trial_ends_at, new.trial_used, new.pro_since,
      new.stripe_customer_id, new.stripe_subscription_id)
     is distinct from
     (old.plan, old.trial_ends_at, old.trial_used, old.pro_since,
      old.stripe_customer_id, old.stripe_subscription_id)
     and not public.plan_write_allowed() then
    raise exception 'The plan is managed by billing.' using errcode = '42501';
  end if;

  if public.company_is_pro(new.id) or public.plan_write_allowed() then
    return new;
  end if;

  if new.selected_theme is distinct from old.selected_theme
     or new.primary_color is distinct from old.primary_color
     or new.secondary_color is distinct from old.secondary_color
     or new.background_color is distinct from old.background_color
     or new.neutral_color is distinct from old.neutral_color
     or (new.document_design ->> 'primary_font') is distinct from (old.document_design ->> 'primary_font')
     or (new.document_design ->> 'secondary_font') is distinct from (old.document_design ->> 'secondary_font')
  then
    perform public.raise_plan_limit(
      'documentDesign',
      'Make your documents look like your brand with all templates, colors and fonts.');
  end if;

  if jsonb_array_length(coalesce(new.taxes -> 'rates', '[]'::jsonb))
     > greatest(jsonb_array_length(coalesce(old.taxes -> 'rates', '[]'::jsonb)),
                public.plan_limit('free_tax_rates')) then
    perform public.raise_plan_limit(
      'multipleTaxRates',
      'Add a rate for every state, county and city where you collect.');
  end if;
  return new;
end;
$$;

drop trigger if exists companies_plan_guard on public.companies;
create trigger companies_plan_guard
  before update on public.companies
  for each row execute function public.companies_plan_guard();


-- =============================================================================
-- 3. Customers, vendors, catalog
-- =============================================================================

create table if not exists public.customers (
  id                       uuid primary key default gen_random_uuid(),
  company_id               uuid not null default public.current_company_id()
                           references public.companies (id) on delete cascade,
  number                   text not null default '',
  id_number                text not null default '',
  name                     text not null check (length(trim(name)) > 0),
  company                  text not null default '',
  -- Business customers only (EIN). Never store an individual's SSN.
  tax_id                   text not null default ''
                           check (tax_id = '' or tax_id ~ '^\d{2}-?\d{7}$'),
  contact                  text not null default '',
  phone                    text not null default '',
  email                    text not null default ''
                           check (email = '' or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  address                  text not null default '',
  billing_address          jsonb not null default
    '{"street":"","apartment_suite":"","city":"","state":"","postal_code":"","country":"United States"}'::jsonb,
  shipping_address         jsonb not null default
    '{"street":"","apartment_suite":"","city":"","state":"","postal_code":"","country":"United States"}'::jsonb,
  shipping_same_as_billing boolean not null default true,
  tax_exempt               boolean not null default false,
  exemption_reason         text not null default 'none'
                           check (exemption_reason in ('none','resale','nonprofit','government','manufacturing','agriculture','other')),
  exemption_certificate    text not null default '',
  exemption_expires_on     date,
  payment_terms            text not null default 'net30'
                           check (payment_terms in ('dueOnReceipt','net7','net10','net15','net30','net45','net60','net90','twoTenNet30','custom')),
  notes                    text not null default '',
  active                   boolean not null default true,
  created_by               uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at               timestamptz not null default now(),
  updated_at               timestamptz not null default now(),
  -- An exempt customer must have a certificate on file.
  constraint customers_exemption_certificate_chk
    check (not tax_exempt or length(trim(exemption_certificate)) > 0)
);

create index if not exists customers_company_idx on public.customers (company_id, active);
create index if not exists customers_name_idx on public.customers (company_id, lower(name));

create table if not exists public.vendors (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null default public.current_company_id()
                  references public.companies (id) on delete cascade,
  number          text not null default '',
  id_number       text not null default '',
  name            text not null check (length(trim(name)) > 0),
  company         text not null default '',
  -- Last 4 digits of the TIN (SSN/EIN) only. The full TIN stays on the W-9.
  tin_last4       text not null default '' check (tin_last4 ~ '^(\d{4})?$'),
  contact         text not null default '',
  phone           text not null default '',
  email           text not null default ''
                  check (email = '' or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  address         text not null default '',
  mailing_address jsonb not null default
    '{"street":"","apartment_suite":"","city":"","state":"","postal_code":"","country":"United States"}'::jsonb,
  -- Federal tax classification (Form W-9).
  entity_type     text not null default 'soleProprietor'
                  check (entity_type in ('individual','soleProprietor','singleMemberLlc','llcPartnership','llcCCorp','llcSCorp','cCorporation','sCorporation','partnership','trustEstate','other')),
  is_1099_eligible boolean not null default true,
  w9_on_file      boolean not null default false,
  notes           text not null default '',
  active          boolean not null default true,
  created_by      uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists vendors_company_idx on public.vendors (company_id, active);

create table if not exists public.product_categories (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null default public.current_company_id()
              references public.companies (id) on delete cascade,
  name        text not null check (length(trim(name)) > 0),
  description text not null default '',
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create unique index if not exists product_categories_name_idx
  on public.product_categories (company_id, lower(name));

create table if not exists public.materials (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null default public.current_company_id()
                  references public.companies (id) on delete cascade,
  name            text not null check (length(trim(name)) > 0),
  description     text not null default '',
  type            text not null default '',
  unit            text not null default '',
  unit_cost       numeric(14,4) not null default 0 check (unit_cost >= 0),
  available_stock numeric(14,4) not null default 0,
  vendor_id       uuid references public.vendors (id) on delete set null,
  vendor          text not null default '',   -- vendor name snapshot / free text
  sku             text not null default '',
  active          boolean not null default true,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists materials_company_idx on public.materials (company_id, active);

create table if not exists public.products (
  id                       uuid primary key default gen_random_uuid(),
  company_id               uuid not null default public.current_company_id()
                           references public.companies (id) on delete cascade,
  type                     text not null default 'product' check (type in ('product', 'service')),
  name                     text not null check (length(trim(name)) > 0),
  description              text not null default '',
  base_price               numeric(14,4) not null default 0 check (base_price >= 0),
  cost                     numeric(14,4) not null default 0 check (cost >= 0),
  category_id              uuid references public.product_categories (id) on delete set null,
  category_name            text not null default '',
  unit                     text not null default '',
  sku                      text not null default '',
  image_url                text not null default '',
  -- Most goods are taxable; many services are not (varies by state).
  taxable                  boolean not null default true,
  pricing_mode             text not null default 'fixed' check (pricing_mode in ('fixed', 'tiered')),
  auto_calculate_base_cost boolean not null default false,
  default_quantity         numeric(14,4) not null default 1 check (default_quantity >= 0),
  max_quantity             numeric(14,4) not null default 0 check (max_quantity >= 0),
  active                   boolean not null default true,
  created_at               timestamptz not null default now(),
  updated_at               timestamptz not null default now()
);

create index if not exists products_company_idx on public.products (company_id, active);
create unique index if not exists products_sku_idx
  on public.products (company_id, lower(sku)) where sku <> '';

-- Bill of materials of a product (cost calculation).
create table if not exists public.product_components (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid not null default public.current_company_id()
                   references public.companies (id) on delete cascade,
  product_id       uuid not null references public.products (id) on delete cascade,
  type             text not null default 'material',   -- 'material' | 'custom'
  material_id      uuid references public.materials (id) on delete set null,
  custom_name      text,
  quantity         numeric(14,4) not null default 1 check (quantity >= 0),
  consumption_unit text not null default '',
  unit_cost        numeric(14,4) not null default 0 check (unit_cost >= 0),
  sort_order       integer not null default 0,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index if not exists product_components_product_idx on public.product_components (product_id, sort_order);
create index if not exists product_components_material_idx on public.product_components (material_id);

-- Tiered (quantity-break) prices.
create table if not exists public.product_price_ranges (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null default public.current_company_id()
                references public.companies (id) on delete cascade,
  product_id    uuid not null references public.products (id) on delete cascade,
  quantity_from numeric(14,4) not null default 0 check (quantity_from >= 0),
  quantity_to   numeric(14,4) check (quantity_to is null or quantity_to >= quantity_from),
  price         numeric(14,4) not null default 0 check (price >= 0),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create index if not exists product_price_ranges_product_idx
  on public.product_price_ranges (product_id, quantity_from);


-- =============================================================================
-- 4. Estimates & invoices
-- =============================================================================

create table if not exists public.documents (
  id                    uuid primary key default gen_random_uuid(),
  company_id            uuid not null default public.current_company_id()
                        references public.companies (id) on delete cascade,
  kind                  text not null default 'estimate' check (kind in ('estimate', 'invoice')),
  -- EST-0001 / INV-0001. Assigned automatically when empty; immutable once issued.
  number                text not null default '',
  customer_id           uuid not null references public.customers (id),
  issue_date            date not null default current_date,
  -- Due date (invoices) or "valid until" (estimates).
  due_date              date,
  payment_terms         text not null default 'net30'
                        check (payment_terms in ('dueOnReceipt','net7','net10','net15','net30','net45','net60','net90','twoTenNet30','custom')),
  po_number             text not null default '',
  discount_type         text not null default 'amount' check (discount_type in ('amount', 'percent')),
  discount_value        numeric(14,2) not null default 0 check (discount_value >= 0),
  partial_deposit       numeric(14,2) not null default 0 check (partial_deposit >= 0),
  -- Snapshot of the sales tax rate applied (id inside companies.taxes.rates).
  tax_rate_id           text not null default '',
  tax_rate_name         text not null default '',
  tax_percent           numeric(7,4) not null default 0 check (tax_percent between 0 and 100),
  shipping_amount       numeric(14,2) not null default 0 check (shipping_amount >= 0),
  shipping_taxable      boolean not null default false,
  -- Customer was exempt (certificate on file) when the document was issued.
  tax_exempt            boolean not null default false,
  -- Totals: recalculated by the database from the lines (see trigger).
  subtotal              numeric(14,2) not null default 0,
  discount_total        numeric(14,2) not null default 0,
  taxable_subtotal      numeric(14,2) not null default 0,
  tax_total             numeric(14,2) not null default 0,
  total                 numeric(14,2) not null default 0,
  -- Maintained from payments (incomes) by trigger.
  paid_total            numeric(14,2) not null default 0,
  balance_due           numeric(14,2) not null default 0,
  notes                 text not null default '',
  private_notes         text not null default '',
  terms                 text not null default '',
  footer                text not null default '',
  status                text not null default 'draft',
  user_id               uuid default auth.uid() references public.profiles (id) on delete set null,
  source_document_id    uuid references public.documents (id) on delete set null,   -- estimate → invoice
  converted_document_id uuid references public.documents (id) on delete set null,   -- invoice created from this estimate
  sent_at               timestamptz,
  voided_at             timestamptz,
  void_reason           text not null default '',
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  constraint documents_status_chk check (
    (kind = 'estimate' and status in ('draft','sent','viewed','accepted','declined','expired','converted'))
    or
    (kind = 'invoice' and status in ('draft','sent','viewed','partiallyPaid','paid','voided'))
  ),
  constraint documents_dates_chk check (due_date is null or due_date >= issue_date),
  constraint documents_void_chk check (status <> 'voided' or voided_at is not null)
);

create unique index if not exists documents_number_idx
  on public.documents (company_id, kind, number) where number <> '';
create index if not exists documents_company_kind_idx on public.documents (company_id, kind, status);
create index if not exists documents_customer_idx on public.documents (customer_id);
create index if not exists documents_issue_date_idx on public.documents (company_id, issue_date);
create index if not exists documents_due_date_idx on public.documents (company_id, due_date)
  where kind = 'invoice' and status in ('sent', 'viewed', 'partiallyPaid');

create table if not exists public.document_lines (
  id                uuid primary key default gen_random_uuid(),
  company_id        uuid not null default public.current_company_id()
                    references public.companies (id) on delete cascade,
  document_id       uuid not null references public.documents (id) on delete cascade,
  product_id        uuid references public.products (id) on delete set null,
  concept           text not null default '',
  description       text not null default '',
  unit_price        numeric(14,4) not null default 0 check (unit_price >= 0),
  unit              text not null default '',
  discount          numeric(7,4) not null default 0 check (discount between 0 and 100),  -- percent
  quantity          numeric(14,4) not null default 1 check (quantity >= 0),
  taxable           boolean not null default true,
  amount            numeric(14,2) not null default 0,   -- qty × price − discount (trigger)
  sort_order        integer not null default 0,
  product_image_url text not null default '',
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create index if not exists document_lines_document_idx on public.document_lines (document_id, sort_order);
create index if not exists document_lines_product_idx on public.document_lines (product_id);

-- Audit trail: status changes, payments, voids (read-only for users).
create table if not exists public.document_events (
  id          bigint generated always as identity primary key,
  company_id  uuid not null references public.companies (id) on delete cascade,
  document_id uuid not null references public.documents (id) on delete cascade,
  event       text not null,   -- created | status_changed | payment_recorded | payment_removed | voided
  from_status text,
  to_status   text,
  amount      numeric(14,2),
  details     jsonb not null default '{}'::jsonb,
  actor_id    uuid default auth.uid(),
  created_at  timestamptz not null default now()
);

create index if not exists document_events_document_idx on public.document_events (document_id, created_at);


-- =============================================================================
-- 5. Money: income (payments), expenses, recurring expenses
-- =============================================================================

create table if not exists public.income_categories (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null default public.current_company_id()
              references public.companies (id) on delete cascade,
  name        text not null check (length(trim(name)) > 0),
  description text not null default '',
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create unique index if not exists income_categories_name_idx
  on public.income_categories (company_id, lower(name));

create table if not exists public.expense_categories (
  id             uuid primary key default gen_random_uuid(),
  company_id     uuid not null default public.current_company_id()
                 references public.companies (id) on delete cascade,
  name           text not null check (length(trim(name)) > 0),
  description    text not null default '',
  -- IRS Schedule C line this category rolls up to (e.g. '18', '24b').
  schedule_c_line text not null default '',
  active         boolean not null default true,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create unique index if not exists expense_categories_name_idx
  on public.expense_categories (company_id, lower(name));

create table if not exists public.expenses (
  id                    uuid primary key default gen_random_uuid(),
  company_id            uuid not null default public.current_company_id()
                        references public.companies (id) on delete cascade,
  title                 text not null default '',
  expense_category_id   uuid references public.expense_categories (id) on delete set null,
  amount                numeric(14,2) not null check (amount > 0),
  date                  date not null default current_date,
  description           text not null default '',
  vendor_id             uuid references public.vendors (id) on delete set null,
  vendor                text not null default '',   -- vendor name snapshot / free text
  reference             text not null default '',   -- receipt, check #, bill number
  notes                 text not null default '',
  -- Card / PayPal payments are reported on 1099-K and excluded from 1099-NEC.
  payment_method        text not null default 'ach'
                        check (payment_method in ('ach','wire','check','card','cash','zelle','venmo','paypal','other')),
  recurring             boolean not null default false,
  recurrence            text not null default 'none'
                        check (recurrence in ('none','everyDay','weekdays','weekend','everyWeek','everyTwoWeeks','everyFourWeeks','everyMonth','everyTwoMonths','everyThreeMonths','everyFourMonths','everySixMonths','everyYear')),
  days_week             smallint[] not null default '{}'
                        check (days_week <@ array[1,2,3,4,5,6,7]::smallint[]),
  recurrence_start_date date,
  recurring_expense_id  uuid,   -- FK added below (generated from a recurring template)
  icon_key              text not null default 'shopping_cart',
  created_by            uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

create index if not exists expenses_company_date_idx on public.expenses (company_id, date);
create index if not exists expenses_vendor_idx on public.expenses (vendor_id, date);
create index if not exists expenses_category_idx on public.expenses (expense_category_id);

-- Money received. A row with document_id is a payment against that invoice
-- (partial payments are several rows).
create table if not exists public.incomes (
  id                    uuid primary key default gen_random_uuid(),
  company_id            uuid not null default public.current_company_id()
                        references public.companies (id) on delete cascade,
  title                 text not null default '',
  income_category_id    uuid references public.income_categories (id) on delete set null,
  customer_id           uuid references public.customers (id) on delete set null,
  document_id           uuid references public.documents (id) on delete cascade,
  amount                numeric(14,2) not null check (amount > 0),
  -- Card numbers are never stored: card payments are recorded after the fact.
  payment_method        text not null default 'ach'
                        check (payment_method in ('ach','wire','check','card','cash','zelle','venmo','paypal','other')),
  date                  date not null default current_date,
  reference             text not null default '',   -- check #, transaction id
  notes                 text not null default '',
  recurring             boolean not null default false,
  recurrence            text not null default 'none'
                        check (recurrence in ('none','everyDay','weekdays','weekend','everyWeek','everyTwoWeeks','everyFourWeeks','everyMonth','everyTwoMonths','everyThreeMonths','everyFourMonths','everySixMonths','everyYear')),
  days_week             smallint[] not null default '{}'
                        check (days_week <@ array[1,2,3,4,5,6,7]::smallint[]),
  recurrence_start_date date,
  icon_key              text not null default '',
  source_expense_id     uuid references public.expenses (id) on delete set null,
  source_expense_name   text not null default '',
  created_by            uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

create index if not exists incomes_company_date_idx on public.incomes (company_id, date);
create index if not exists incomes_document_idx on public.incomes (document_id);
create index if not exists incomes_customer_idx on public.incomes (customer_id);

-- Templates that generate expenses on a schedule (rent, software, etc.).
create table if not exists public.recurring_expenses (
  id                  uuid primary key default gen_random_uuid(),
  company_id          uuid not null default public.current_company_id()
                      references public.companies (id) on delete cascade,
  expense_category_id uuid references public.expense_categories (id) on delete set null,
  vendor_id           uuid references public.vendors (id) on delete set null,
  name                text not null check (length(trim(name)) > 0),
  amount              numeric(14,2) not null check (amount > 0),
  payment_method      text not null default 'ach'
                      check (payment_method in ('ach','wire','check','card','cash','zelle','venmo','paypal','other')),
  frequency           text not null default 'everyMonth'
                      check (frequency in ('everyDay','weekdays','weekend','everyWeek','everyTwoWeeks','everyFourWeeks','everyMonth','everyTwoMonths','everyThreeMonths','everyFourMonths','everySixMonths','everyYear')),
  days_week           smallint[] not null default '{}'
                      check (days_week <@ array[1,2,3,4,5,6,7]::smallint[]),
  start_date          date not null default current_date,
  end_date            date check (end_date is null or end_date >= start_date),
  next_date           date not null default current_date,
  active              boolean not null default true,
  notes               text not null default '',
  icon_key            text not null default 'shopping_cart',
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);

create index if not exists recurring_expenses_due_idx
  on public.recurring_expenses (company_id, next_date) where active;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'expenses_recurring_expense_fk'
  ) then
    alter table public.expenses
      add constraint expenses_recurring_expense_fk
      foreign key (recurring_expense_id) references public.recurring_expenses (id)
      on delete set null;
  end if;
end $$;


-- =============================================================================
-- 6. Reminders
-- =============================================================================

create table if not exists public.reminders (
  id                    uuid primary key default gen_random_uuid(),
  company_id            uuid not null default public.current_company_id()
                        references public.companies (id) on delete cascade,
  name                  text not null check (length(trim(name)) > 0),
  description           text not null default '',
  date                  timestamptz not null default now(),
  recurrence_start_date timestamptz,
  end_date              timestamptz,
  active                boolean not null default true,
  recurring             boolean not null default false,
  recurrence            text not null default 'none'
                        check (recurrence in ('none','everyDay','weekdays','weekend','everyWeek','everyTwoWeeks','everyFourWeeks','everyMonth','everyTwoMonths','everyThreeMonths','everyFourMonths','everySixMonths','everyYear')),
  days_week             smallint[] not null default '{}'
                        check (days_week <@ array[1,2,3,4,5,6,7]::smallint[]),
  icon_key              text not null default '',
  customer_id           uuid references public.customers (id) on delete set null,
  customer_name         text not null default '',
  document_id           uuid references public.documents (id) on delete set null,
  created_by            uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

create index if not exists reminders_company_date_idx on public.reminders (company_id, date) where active;


-- =============================================================================
-- 7. Business rules (triggers)
-- =============================================================================

-- updated_at on every table that has it.
do $$
declare
  t text;
begin
  foreach t in array array[
    'profiles','companies','customers','vendors','product_categories',
    'materials','products','product_components','product_price_ranges',
    'documents','document_lines','income_categories','expense_categories',
    'expenses','incomes','recurring_expenses','reminders'
  ] loop
    execute format('drop trigger if exists set_updated_at on public.%I', t);
    execute format(
      'create trigger set_updated_at before update on public.%I
         for each row execute function public.set_updated_at()', t);
  end loop;
end $$;

-- Raises when a referenced row belongs to another company (prevents linking
-- records across tenants through a guessed uuid).
create or replace function public.ensure_same_company(
  p_table regclass,
  p_id uuid,
  p_company uuid
)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_company uuid;
begin
  if p_id is null then
    return;
  end if;
  execute format('select company_id from %s where id = $1', p_table)
    into v_company using p_id;
  if v_company is null or v_company <> p_company then
    raise exception 'Record % in % does not belong to this company.', p_id, p_table
      using errcode = '42501';
  end if;
end;
$$;

-- True while delete_company() runs (lets cascades remove issued invoices).
create or replace function public.lock_bypassed()
returns boolean
language sql
stable
as $$
  select coalesce(current_setting('invoicevelo.bypass_lock', true), '') = 'on';
$$;

-- Next sequential number for an estimate or invoice: PREFIX + 4 digits,
-- skipping numbers already used (e.g. typed by hand).
create or replace function public.next_document_number(p_company uuid, p_kind text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prefix text;
  v_n integer;
  v_candidate text;
begin
  if not public.is_company_member(p_company) and auth.uid() is not null then
    raise exception 'Not a member of this company.' using errcode = '42501';
  end if;
  select case when p_kind = 'estimate' then estimate_prefix else invoice_prefix end
    into v_prefix from public.companies where id = p_company;
  if v_prefix is null then
    raise exception 'Company not found.';
  end if;
  loop
    insert into public.entity_counters as c (company_id, entity, last_value)
    values (p_company, p_kind, 1)
    on conflict (company_id, entity)
      do update set last_value = c.last_value + 1
    returning last_value into v_n;
    v_candidate := v_prefix || lpad(v_n::text, 4, '0');
    exit when not exists (
      select 1 from public.documents
      where company_id = p_company and kind = p_kind and number = v_candidate
    );
  end loop;
  return v_candidate;
end;
$$;

-- Applies the US sales tax math (same rules as the app's DocumentTotals):
--  * tax only on the taxable subtotal (taxable lines + shipping if taxable);
--  * a document discount is prorated across taxable and non-taxable lines;
--  * exempt customers pay no tax;
--  * tax is computed once per document, rounded half-up to the cent.
create or replace function public.compute_document_totals(p_doc public.documents)
returns public.documents
language plpgsql
stable
as $$
declare
  v_sub numeric := 0;
  v_taxable_lines numeric := 0;
  v_discount numeric := 0;
  v_share numeric := 0;
  v_taxable numeric := 0;
  v_rate numeric := 0;
  v_shipping numeric := greatest(coalesce(p_doc.shipping_amount, 0), 0);
begin
  select coalesce(sum(amount), 0),
         coalesce(sum(amount) filter (where taxable), 0)
    into v_sub, v_taxable_lines
    from public.document_lines
   where document_id = p_doc.id;

  v_sub := round(v_sub, 2);

  if v_sub <= 0 and v_shipping <= 0 then
    p_doc.subtotal := 0;
    p_doc.discount_total := 0;
    p_doc.taxable_subtotal := 0;
    p_doc.tax_total := 0;
    p_doc.total := 0;
    return p_doc;
  end if;

  if p_doc.discount_value > 0 and v_sub > 0 then
    v_discount := case
      when p_doc.discount_type = 'percent'
        then v_sub * least(greatest(p_doc.discount_value, 0), 100) / 100
      else p_doc.discount_value
    end;
    v_discount := round(least(greatest(v_discount, 0), v_sub), 2);
  end if;

  if v_sub > 0 then
    v_share := v_discount * v_taxable_lines / v_sub;
  end if;

  v_taxable := v_taxable_lines - v_share;
  if p_doc.shipping_taxable then
    v_taxable := v_taxable + v_shipping;
  end if;
  v_taxable := round(greatest(v_taxable, 0), 2);

  v_rate := case when p_doc.tax_exempt then 0
                 else least(greatest(p_doc.tax_percent, 0), 100) end;

  p_doc.subtotal := v_sub;
  p_doc.discount_total := v_discount;
  p_doc.tax_total := round(v_taxable * v_rate / 100, 2);
  p_doc.taxable_subtotal := case when p_doc.tax_exempt then 0 else v_taxable end;
  p_doc.total := round(v_sub - v_discount + v_shipping + p_doc.tax_total, 2);
  return p_doc;
end;
$$;

-- Documents: numbering, due date, totals, tenant checks and locking.
create or replace function public.documents_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_issued boolean;
begin
  perform public.ensure_same_company('public.customers', new.customer_id, new.company_id);
  perform public.ensure_same_company('public.documents', new.source_document_id, new.company_id);

  if tg_op = 'INSERT' then
    -- Free: 5 estimates + invoices created per month (conversions count too).
    perform public.consume_document_slot(new.company_id);
    if coalesce(trim(new.number), '') = '' then
      new.number := public.next_document_number(new.company_id, new.kind);
    end if;
    if new.status <> 'draft' and new.sent_at is null then
      new.sent_at := now();
    end if;
  else
    -- Immutable fields.
    if new.company_id <> old.company_id or new.kind <> old.kind then
      raise exception 'company_id and kind cannot change.';
    end if;

    v_issued := old.status <> 'draft';

    if v_issued and new.number <> old.number and not public.lock_bypassed() then
      raise exception 'The number of an issued document cannot change.'
        using errcode = '42501';
    end if;

    if old.status = 'voided' and new.status <> 'voided' and not public.lock_bypassed() then
      raise exception 'A void invoice cannot be reopened.' using errcode = '42501';
    end if;

    -- Issued invoices are locked: only status/notes/void fields may change.
    if old.kind = 'invoice' and v_issued and not public.lock_bypassed() then
      if new.customer_id <> old.customer_id
         or new.issue_date <> old.issue_date
         or new.due_date is distinct from old.due_date
         or new.payment_terms <> old.payment_terms
         or new.po_number <> old.po_number
         or new.discount_type <> old.discount_type
         or new.discount_value <> old.discount_value
         or new.tax_rate_id <> old.tax_rate_id
         or new.tax_percent <> old.tax_percent
         or new.shipping_amount <> old.shipping_amount
         or new.shipping_taxable <> old.shipping_taxable
         or new.tax_exempt <> old.tax_exempt
      then
        raise exception 'Issued invoices cannot be edited. Void it and create a new one.'
          using errcode = '42501';
      end if;
    end if;

    if old.status = 'draft' and new.status <> 'draft' and new.sent_at is null then
      new.sent_at := now();
    end if;
    if new.status = 'voided' and new.voided_at is null then
      new.voided_at := now();
    end if;
  end if;

  if new.due_date is null then
    new.due_date := new.issue_date + coalesce(public.payment_terms_days(new.payment_terms), 30);
  end if;

  new := public.compute_document_totals(new);
  new.balance_due := case
    when new.kind = 'invoice' and new.status <> 'voided'
      then greatest(new.total - new.paid_total, 0)
    else 0
  end;
  return new;
end;
$$;

drop trigger if exists documents_before_write on public.documents;
create trigger documents_before_write
  before insert or update on public.documents
  for each row execute function public.documents_before_write();

-- Issued invoices are deleted only through delete_document(), which also
-- removes their payments.
create or replace function public.documents_before_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.kind = 'invoice' and old.status <> 'draft' and not public.lock_bypassed() then
    raise exception 'Issued invoices can only be deleted from the app.'
      using errcode = '42501';
  end if;
  -- An invoice created from an estimate puts the estimate back to "accepted".
  -- (Skipped while the lock is bypassed: delete_company() removes every
  -- document in one statement, and delete_document() does this itself.)
  if not public.lock_bypassed() then
    update public.documents
       set status = 'accepted', converted_document_id = null
     where converted_document_id = old.id and status = 'converted';
  end if;
  return old;
end;
$$;

drop trigger if exists documents_before_delete on public.documents;
create trigger documents_before_delete
  before delete on public.documents
  for each row execute function public.documents_before_delete();

-- Audit trail of document status changes.
create or replace function public.documents_log_event()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.document_events (company_id, document_id, event, to_status, amount)
    values (new.company_id, new.id, 'created', new.status, new.total);
  elsif new.status is distinct from old.status then
    insert into public.document_events
      (company_id, document_id, event, from_status, to_status, amount, details)
    values (
      new.company_id, new.id,
      case when new.status = 'voided' then 'voided' else 'status_changed' end,
      old.status, new.status, new.total,
      case when new.status = 'voided'
           then jsonb_build_object('reason', new.void_reason)
           else '{}'::jsonb end
    );
  end if;
  return null;
end;
$$;

drop trigger if exists documents_log_event on public.documents;
create trigger documents_log_event
  after insert or update of status on public.documents
  for each row execute function public.documents_log_event();

-- Lines: company, amount, tenant checks and locking.
create or replace function public.document_lines_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_doc public.documents;
begin
  if tg_op = 'DELETE' then
    select * into v_doc from public.documents where id = old.document_id;
  else
    select * into v_doc from public.documents where id = new.document_id;
  end if;

  if v_doc.id is not null
     and v_doc.kind = 'invoice' and v_doc.status <> 'draft'
     and not public.lock_bypassed() then
    raise exception 'Lines of an issued invoice cannot change. Void it and create a new one.'
      using errcode = '42501';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;

  if v_doc.id is null then
    raise exception 'Document % not found.', new.document_id;
  end if;
  new.company_id := v_doc.company_id;
  perform public.ensure_same_company('public.products', new.product_id, new.company_id);
  new.amount := round(
    new.quantity * new.unit_price * (1 - least(greatest(new.discount, 0), 100) / 100),
    2
  );
  return new;
end;
$$;

drop trigger if exists document_lines_before_write on public.document_lines;
create trigger document_lines_before_write
  before insert or update or delete on public.document_lines
  for each row execute function public.document_lines_before_write();

-- After lines change, touch the document so its totals are recalculated.
create or replace function public.document_lines_after_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    update public.documents set updated_at = now() where id = old.document_id;
  end if;
  if tg_op in ('INSERT', 'UPDATE')
     and (tg_op = 'INSERT' or new.document_id <> old.document_id) then
    update public.documents set updated_at = now() where id = new.document_id;
  end if;
  return null;
end;
$$;

drop trigger if exists document_lines_after_write on public.document_lines;
create trigger document_lines_after_write
  after insert or update or delete on public.document_lines
  for each row execute function public.document_lines_after_write();

-- Recomputes paid_total, balance_due and the invoice status from payments.
create or replace function public.sync_invoice_payments(p_document uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_doc public.documents;
  v_paid numeric;
  v_status text;
begin
  select * into v_doc from public.documents where id = p_document for update;
  if v_doc.id is null or v_doc.kind <> 'invoice' then
    return;
  end if;

  select coalesce(round(sum(amount), 2), 0) into v_paid
    from public.incomes where document_id = p_document;

  v_status := v_doc.status;
  if v_doc.status <> 'voided' then
    if v_paid <= 0.005 then
      if v_doc.status in ('partiallyPaid', 'paid') then
        v_status := 'sent';
      end if;
    elsif v_paid >= v_doc.total - 0.005 then
      v_status := 'paid';
    else
      v_status := 'partiallyPaid';
    end if;
  end if;

  update public.documents
     set paid_total = v_paid,
         status = v_status
   where id = p_document
     and (paid_total is distinct from v_paid or status is distinct from v_status);
end;
$$;

-- Payments: tenant checks, no payments on void invoices, no overpayment.
create or replace function public.incomes_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_doc public.documents;
  v_other numeric;
begin
  perform public.ensure_same_company('public.customers', new.customer_id, new.company_id);
  perform public.ensure_same_company('public.income_categories', new.income_category_id, new.company_id);
  perform public.ensure_same_company('public.expenses', new.source_expense_id, new.company_id);

  if new.document_id is not null then
    select * into v_doc from public.documents where id = new.document_id for update;
    if v_doc.id is null or v_doc.company_id <> new.company_id then
      raise exception 'Invoice not found in this company.' using errcode = '42501';
    end if;
    if v_doc.kind <> 'invoice' then
      raise exception 'Payments can only be recorded against invoices.';
    end if;
    if v_doc.status = 'voided' then
      raise exception 'This invoice is void. Payments cannot be recorded.';
    end if;
    select coalesce(sum(amount), 0) into v_other
      from public.incomes
     where document_id = new.document_id
       and id <> new.id;
    if v_other + new.amount > v_doc.total + 0.005 then
      raise exception 'Payment exceeds the balance due ($%).',
        to_char(greatest(v_doc.total - v_other, 0), 'FM999,999,990.00');
    end if;
    if new.customer_id is null then
      new.customer_id := v_doc.customer_id;
    end if;
    -- Recording a payment issues a draft invoice.
    if v_doc.status = 'draft' then
      update public.documents set status = 'sent' where id = v_doc.id;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists incomes_before_write on public.incomes;
create trigger incomes_before_write
  before insert or update on public.incomes
  for each row execute function public.incomes_before_write();

create or replace function public.incomes_after_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') and old.document_id is not null then
    perform public.sync_invoice_payments(old.document_id);
    if tg_op = 'DELETE' and not public.lock_bypassed() then
      insert into public.document_events (company_id, document_id, event, amount, details)
      select old.company_id, old.document_id, 'payment_removed', old.amount,
             jsonb_build_object('method', old.payment_method, 'reference', old.reference)
      where exists (select 1 from public.documents where id = old.document_id);
    end if;
  end if;
  if tg_op in ('INSERT', 'UPDATE') and new.document_id is not null then
    perform public.sync_invoice_payments(new.document_id);
    if tg_op = 'INSERT' then
      insert into public.document_events (company_id, document_id, event, amount, details)
      values (new.company_id, new.document_id, 'payment_recorded', new.amount,
              jsonb_build_object('method', new.payment_method,
                                 'reference', new.reference,
                                 'date', new.date));
    end if;
  end if;
  return null;
end;
$$;

drop trigger if exists incomes_after_write on public.incomes;
create trigger incomes_after_write
  after insert or update or delete on public.incomes
  for each row execute function public.incomes_after_write();

-- Tenant checks for the remaining references.
create or replace function public.expenses_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.ensure_same_company('public.vendors', new.vendor_id, new.company_id);
  perform public.ensure_same_company('public.expense_categories', new.expense_category_id, new.company_id);
  if new.recurring
     and (tg_op = 'INSERT' or not old.recurring)
     and not public.company_is_pro(new.company_id) then
    perform public.raise_plan_limit(
      'recurringExpenses', 'Log rent, software and other repeating costs automatically.');
  end if;
  if new.vendor_id is not null and coalesce(trim(new.vendor), '') = '' then
    select coalesce(nullif(company, ''), name) into new.vendor
      from public.vendors where id = new.vendor_id;
  end if;
  return new;
end;
$$;

drop trigger if exists expenses_before_write on public.expenses;
create trigger expenses_before_write
  before insert or update on public.expenses
  for each row execute function public.expenses_before_write();

create or replace function public.materials_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.ensure_same_company('public.vendors', new.vendor_id, new.company_id);
  return new;
end;
$$;

drop trigger if exists materials_before_write on public.materials;
create trigger materials_before_write
  before insert or update on public.materials
  for each row execute function public.materials_before_write();

create or replace function public.products_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.ensure_same_company('public.product_categories', new.category_id, new.company_id);
  if new.category_id is not null then
    select name into new.category_name from public.product_categories where id = new.category_id;
  end if;
  return new;
end;
$$;

drop trigger if exists products_before_write on public.products;
create trigger products_before_write
  before insert or update on public.products
  for each row execute function public.products_before_write();

-- Child rows of a product inherit its company.
create or replace function public.product_children_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  select company_id into new.company_id from public.products where id = new.product_id;
  if new.company_id is null then
    raise exception 'Product % not found.', new.product_id;
  end if;
  if tg_table_name = 'product_components' then
    perform public.ensure_same_company('public.materials', new.material_id, new.company_id);
  end if;
  return new;
end;
$$;

drop trigger if exists product_components_before_write on public.product_components;
create trigger product_components_before_write
  before insert or update on public.product_components
  for each row execute function public.product_children_before_write();

drop trigger if exists product_price_ranges_before_write on public.product_price_ranges;
create trigger product_price_ranges_before_write
  before insert or update on public.product_price_ranges
  for each row execute function public.product_children_before_write();

create or replace function public.reminders_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.ensure_same_company('public.customers', new.customer_id, new.company_id);
  perform public.ensure_same_company('public.documents', new.document_id, new.company_id);
  return new;
end;
$$;

drop trigger if exists reminders_before_write on public.reminders;
create trigger reminders_before_write
  before insert or update on public.reminders
  for each row execute function public.reminders_before_write();

create or replace function public.recurring_expenses_before_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.ensure_same_company('public.vendors', new.vendor_id, new.company_id);
  perform public.ensure_same_company('public.expense_categories', new.expense_category_id, new.company_id);
  if new.active
     and (tg_op = 'INSERT' or not old.active)
     and not public.company_is_pro(new.company_id) then
    perform public.raise_plan_limit(
      'recurringExpenses', 'Log rent, software and other repeating costs automatically.');
  end if;
  if tg_op = 'INSERT' and new.next_date < new.start_date then
    new.next_date := new.start_date;
  end if;
  return new;
end;
$$;

drop trigger if exists recurring_expenses_before_write on public.recurring_expenses;
create trigger recurring_expenses_before_write
  before insert or update on public.recurring_expenses
  for each row execute function public.recurring_expenses_before_write();


-- =============================================================================
-- 8. RPC functions (call with supabase.rpc('name', {...}))
-- =============================================================================

-- Onboarding: creates the company, makes the caller its admin/owner, seeds
-- Schedule C expense categories and income categories, and activates it.
create or replace function public.create_company(
  p_trade_name text,
  p_state text default '',
  p_logo_url text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_company uuid;
  v_state text := upper(trim(coalesce(p_state, '')));
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_trade_name, ''))) = 0 then
    raise exception 'Company name is required.';
  end if;
  if v_state <> '' and v_state !~ '^[A-Z]{2}$' then
    raise exception 'Use a two-letter state code.';
  end if;

  select email into v_email from public.profiles where id = v_uid;
  if v_email is null then
    insert into public.profiles (id, email, name)
    select id, lower(coalesce(email, '')), split_part(coalesce(email, ''), '@', 1)
      from auth.users where id = v_uid
    on conflict (id) do nothing;
    select email into v_email from public.profiles where id = v_uid;
  end if;

  insert into public.companies (owner_id, trade_name, legal_name, logo_url, email,
                                postal_address, taxes)
  values (
    v_uid, trim(p_trade_name), trim(p_trade_name), coalesce(p_logo_url, ''),
    coalesce(v_email, ''),
    jsonb_build_object('street', '', 'apartment_suite', '', 'city', '',
                       'state', v_state, 'postal_code', '', 'country', 'United States'),
    jsonb_build_object('rates', '[]'::jsonb, 'default_rate', '',
                       'shipping_taxable', false,
                       'nexus_states', case when v_state = '' then '[]'::jsonb
                                            else jsonb_build_array(v_state) end)
  )
  returning id into v_company;

  insert into public.company_members (company_id, user_id, role, is_primary)
  values (v_company, v_uid, 'admin', true);

  insert into public.expense_categories (company_id, name, description, schedule_c_line)
  select v_company, c.name, 'Schedule C, line ' || c.line, c.line
  from (values
    ('Advertising', '8'),
    ('Car & truck expenses', '9'),
    ('Commissions & fees', '10'),
    ('Contract labor', '11'),
    ('Depreciation', '13'),
    ('Employee benefit programs', '14'),
    ('Insurance (other than health)', '15'),
    ('Interest', '16'),
    ('Legal & professional services', '17'),
    ('Office expense', '18'),
    ('Pension & profit-sharing plans', '19'),
    ('Rent or lease', '20'),
    ('Repairs & maintenance', '21'),
    ('Supplies', '22'),
    ('Taxes & licenses', '23'),
    ('Travel', '24a'),
    ('Meals (50% deductible)', '24b'),
    ('Utilities', '25'),
    ('Wages', '26'),
    ('Other expenses', '27a')
  ) as c(name, line);

  insert into public.income_categories (company_id, name)
  select v_company, n
  from unnest(array['Invoice payments', 'Product sales', 'Service revenue', 'Other income']) as n;

  update public.profiles set active_company_id = v_company where id = v_uid;
  return v_company;
end;
$$;

-- Companies the user belongs to (company switcher).
create or replace function public.list_my_companies()
returns table (id uuid, trade_name text, role text, is_active boolean)
language sql
stable
security definer
set search_path = public
as $$
  select c.id,
         coalesce(nullif(c.trade_name, ''), c.legal_name),
         m.role,
         c.id = p.active_company_id
    from public.company_members m
    join public.companies c on c.id = m.company_id
    join public.profiles p on p.id = m.user_id
   where m.user_id = auth.uid()
   order by 2;
$$;

create or replace function public.set_active_company(p_company uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_company_member(p_company) then
    raise exception 'Not a member of this company.' using errcode = '42501';
  end if;
  update public.profiles set active_company_id = p_company where id = auth.uid();
end;
$$;

-- Workspace status for the router: does the user have a company?
create or replace function public.get_workspace_status()
returns table (has_company boolean, company_id uuid)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid;
begin
  select active_company_id into v_company from public.profiles where id = auth.uid();
  if v_company is null or not public.is_company_member(v_company) then
    select m.company_id into v_company
      from public.company_members m
     where m.user_id = auth.uid()
     order by m.is_primary desc, m.created_at
     limit 1;
    update public.profiles set active_company_id = v_company where id = auth.uid();
  end if;
  return query select v_company is not null, v_company;
end;
$$;

create or replace function public.touch_last_access()
returns void
language sql
security definer
set search_path = public
as $$
  update public.profiles set last_access_at = now() where id = auth.uid();
$$;

-- Join with the 8-character code shown in Settings → Users.
create or replace function public.join_company_by_code(p_code text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  select id into v_company from public.companies
   where invitation_code = upper(trim(coalesce(p_code, '')));
  if v_company is null then
    raise exception 'Invalid invitation code.';
  end if;
  if not public.is_company_member(v_company) then
    perform public.assert_team_seat_available(
      v_company, lower(coalesce(auth.jwt() ->> 'email', '')));
  end if;
  insert into public.company_members (company_id, user_id, role)
  values (v_company, auth.uid(), 'user')
  on conflict (company_id, user_id) do nothing;
  update public.profiles set active_company_id = v_company where id = auth.uid();
  return v_company;
end;
$$;

create or replace function public.get_invitation_code(p_company uuid default null)
returns table (company_id uuid, code text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid := coalesce(p_company, public.current_company_id());
begin
  if not public.is_company_admin(v_company) then
    raise exception 'Only admins can see the invitation code.' using errcode = '42501';
  end if;
  return query select c.id, c.invitation_code from public.companies c where c.id = v_company;
end;
$$;

create or replace function public.regenerate_invitation_code(p_company uuid default null)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid := coalesce(p_company, public.current_company_id());
  v_code text;
begin
  if not public.is_company_admin(v_company) then
    raise exception 'Only admins can change the invitation code.' using errcode = '42501';
  end if;
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  update public.companies set invitation_code = v_code where id = v_company;
  return v_code;
end;
$$;

-- Looks up a registered user by exact email (admins only, for team invites).
create or replace function public.find_user_for_invite(p_email text)
returns table (id uuid, name text, email text)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_company_admin(public.current_company_id()) then
    raise exception 'Only admins can invite members.' using errcode = '42501';
  end if;
  return query
    select p.id, p.name, p.email from public.profiles p
     where p.email = lower(trim(p_email))
     limit 1;
end;
$$;

create or replace function public.invite_member(p_email text, p_company uuid default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid := coalesce(p_company, public.current_company_id());
  v_email text := lower(trim(coalesce(p_email, '')));
  v_id uuid;
begin
  if not public.is_company_admin(v_company) then
    raise exception 'Only admins can invite members.' using errcode = '42501';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Enter a valid email.';
  end if;
  if exists (
    select 1 from public.company_members m
    join public.profiles p on p.id = m.user_id
    where m.company_id = v_company and p.email = v_email
  ) then
    raise exception 'This person is already a member.';
  end if;
  select id into v_id from public.team_invites
   where company_id = v_company and invited_email = v_email and status = 'pending';
  if v_id is not null then
    return v_id;
  end if;
  perform public.assert_team_seat_available(v_company);
  insert into public.team_invites (company_id, invited_by, invited_email)
  values (v_company, auth.uid(), v_email)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.list_my_pending_invites()
returns table (
  id uuid,
  company_id uuid,
  company_name text,
  invited_by_id uuid,
  invited_by_name text,
  invited_email text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = public
as $$
  select i.id, i.company_id,
         coalesce(nullif(c.trade_name, ''), c.legal_name),
         i.invited_by, coalesce(p.name, ''), i.invited_email, i.created_at
    from public.team_invites i
    join public.companies c on c.id = i.company_id
    left join public.profiles p on p.id = i.invited_by
   where i.status = 'pending'
     and i.invited_email = lower(coalesce(auth.jwt() ->> 'email', ''))
   order by i.created_at desc;
$$;

create or replace function public.respond_to_invite(p_invite uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_invite public.team_invites;
begin
  select * into v_invite from public.team_invites
   where id = p_invite and status = 'pending'
     and invited_email = lower(coalesce(auth.jwt() ->> 'email', ''))
   for update;
  if v_invite.id is null then
    raise exception 'Invitation not found.';
  end if;
  if p_accept and not public.is_company_member(v_invite.company_id) then
    perform public.assert_team_seat_available(v_invite.company_id, v_invite.invited_email);
  end if;
  update public.team_invites
     set status = case when p_accept then 'accepted' else 'declined' end,
         responded_at = now()
   where id = p_invite;
  if p_accept then
    insert into public.company_members (company_id, user_id, role)
    values (v_invite.company_id, auth.uid(), 'user')
    on conflict (company_id, user_id) do nothing;
    update public.profiles set active_company_id = v_invite.company_id where id = auth.uid();
  end if;
end;
$$;

create or replace function public.revoke_invite(p_invite uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid;
begin
  select company_id into v_company from public.team_invites where id = p_invite;
  if not public.is_company_admin(v_company) then
    raise exception 'Only admins can revoke invitations.' using errcode = '42501';
  end if;
  update public.team_invites set status = 'revoked', responded_at = now()
   where id = p_invite and status = 'pending';
end;
$$;

create or replace function public.update_member_role(
  p_user uuid,
  p_role text,
  p_company uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid := coalesce(p_company, public.current_company_id());
begin
  if not public.is_company_admin(v_company) then
    raise exception 'Only admins can change roles.' using errcode = '42501';
  end if;
  if p_role not in ('admin', 'user') then
    raise exception 'Invalid role.';
  end if;
  if exists (select 1 from public.company_members
             where company_id = v_company and user_id = p_user and is_primary) then
    raise exception 'The owner''s role cannot change.';
  end if;
  update public.company_members set role = p_role
   where company_id = v_company and user_id = p_user;
end;
$$;

create or replace function public.remove_member(p_user uuid, p_company uuid default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid := coalesce(p_company, public.current_company_id());
begin
  if not (public.is_company_admin(v_company) or p_user = auth.uid()) then
    raise exception 'Only admins can remove members.' using errcode = '42501';
  end if;
  if exists (select 1 from public.company_members
             where company_id = v_company and user_id = p_user and is_primary) then
    raise exception 'The owner cannot be removed.';
  end if;
  delete from public.company_members where company_id = v_company and user_id = p_user;
  update public.profiles set active_company_id = null
   where id = p_user and active_company_id = v_company;
end;
$$;

-- Danger zone: erases the company and all its data. Owner only.
create or replace function public.delete_company(p_company uuid default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_company uuid := coalesce(p_company, public.current_company_id());
begin
  if not exists (
    select 1 from public.company_members
     where company_id = v_company and user_id = auth.uid() and is_primary
  ) then
    raise exception 'Only the owner can delete the company.' using errcode = '42501';
  end if;
  perform set_config('invoicevelo.bypass_lock', 'on', true);
  -- Documents first: invoices reference customers.
  delete from public.incomes where company_id = v_company;
  delete from public.documents where company_id = v_company;
  delete from public.companies where id = v_company;
  perform set_config('invoicevelo.bypass_lock', 'off', true);
  update public.profiles set active_company_id = null where active_company_id = v_company;
end;
$$;

-- Creates or edits an estimate/invoice with its lines in one transaction.
--   p_id:    the document id (null or unknown id → new document)
--   p_doc:   header fields, same keys as the table (dates as 'YYYY-MM-DD')
--   p_lines: [{product_id, concept, description, unit_price, unit, discount,
--              quantity, taxable, sort_order, product_image_url}]
-- Lines are written while the document is still a draft and the requested
-- status is applied last, so an invoice can be created and issued in one
-- save. Issued invoices only accept notes/terms/footer changes (their amounts
-- are locked: void and re-issue instead). Totals are computed by triggers.
create or replace function public.save_document(
  p_id uuid,
  p_doc jsonb,
  p_lines jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_old public.documents;
  v_id uuid;
  v_status text := coalesce(nullif(p_doc ->> 'status', ''), 'draft');
  v_locked boolean := false;
  v_current text;
begin
  if p_id is not null then
    select * into v_old from public.documents where id = p_id for update;
  end if;

  if v_old.id is null then
    insert into public.documents (
      id, kind, number, customer_id, issue_date, due_date, payment_terms,
      po_number, discount_type, discount_value, partial_deposit, tax_rate_id,
      tax_rate_name, tax_percent, shipping_amount, shipping_taxable, tax_exempt,
      notes, private_notes, terms, footer, status, source_document_id
    )
    values (
      coalesce(p_id, gen_random_uuid()),
      coalesce(nullif(p_doc ->> 'kind', ''), 'estimate'),
      coalesce(trim(p_doc ->> 'number'), ''),
      (p_doc ->> 'customer_id')::uuid,
      coalesce(nullif(p_doc ->> 'issue_date', '')::date, current_date),
      nullif(p_doc ->> 'due_date', '')::date,
      coalesce(nullif(p_doc ->> 'payment_terms', ''), 'net30'),
      coalesce(p_doc ->> 'po_number', ''),
      coalesce(nullif(p_doc ->> 'discount_type', ''), 'amount'),
      coalesce((p_doc ->> 'discount_value')::numeric, 0),
      coalesce((p_doc ->> 'partial_deposit')::numeric, 0),
      coalesce(p_doc ->> 'tax_rate_id', ''),
      coalesce(p_doc ->> 'tax_rate_name', ''),
      coalesce((p_doc ->> 'tax_percent')::numeric, 0),
      coalesce((p_doc ->> 'shipping_amount')::numeric, 0),
      coalesce((p_doc ->> 'shipping_taxable')::boolean, false),
      coalesce((p_doc ->> 'tax_exempt')::boolean, false),
      coalesce(p_doc ->> 'notes', ''),
      coalesce(p_doc ->> 'private_notes', ''),
      coalesce(p_doc ->> 'terms', ''),
      coalesce(p_doc ->> 'footer', ''),
      'draft',
      nullif(p_doc ->> 'source_document_id', '')::uuid
    )
    returning id into v_id;
  else
    v_id := v_old.id;
    if v_old.status = 'voided' then
      raise exception 'A void invoice cannot be edited.';
    end if;
    v_locked := v_old.kind = 'invoice' and v_old.status <> 'draft';
    if v_locked then
      update public.documents
         set notes = coalesce(p_doc ->> 'notes', notes),
             private_notes = coalesce(p_doc ->> 'private_notes', private_notes),
             terms = coalesce(p_doc ->> 'terms', terms),
             footer = coalesce(p_doc ->> 'footer', footer)
       where id = v_id;
    else
      update public.documents
         set number = coalesce(nullif(trim(p_doc ->> 'number'), ''), number),
             customer_id = coalesce((p_doc ->> 'customer_id')::uuid, customer_id),
             issue_date = coalesce(nullif(p_doc ->> 'issue_date', '')::date, issue_date),
             due_date = nullif(p_doc ->> 'due_date', '')::date,
             payment_terms = coalesce(nullif(p_doc ->> 'payment_terms', ''), payment_terms),
             po_number = coalesce(p_doc ->> 'po_number', ''),
             discount_type = coalesce(nullif(p_doc ->> 'discount_type', ''), 'amount'),
             discount_value = coalesce((p_doc ->> 'discount_value')::numeric, 0),
             partial_deposit = coalesce((p_doc ->> 'partial_deposit')::numeric, 0),
             tax_rate_id = coalesce(p_doc ->> 'tax_rate_id', ''),
             tax_rate_name = coalesce(p_doc ->> 'tax_rate_name', ''),
             tax_percent = coalesce((p_doc ->> 'tax_percent')::numeric, 0),
             shipping_amount = coalesce((p_doc ->> 'shipping_amount')::numeric, 0),
             shipping_taxable = coalesce((p_doc ->> 'shipping_taxable')::boolean, false),
             tax_exempt = coalesce((p_doc ->> 'tax_exempt')::boolean, false),
             notes = coalesce(p_doc ->> 'notes', ''),
             private_notes = coalesce(p_doc ->> 'private_notes', ''),
             terms = coalesce(p_doc ->> 'terms', ''),
             footer = coalesce(p_doc ->> 'footer', '')
       where id = v_id;
    end if;
  end if;

  if not v_locked then
    delete from public.document_lines where document_id = v_id;
    insert into public.document_lines (
      document_id, product_id, concept, description, unit_price, unit,
      discount, quantity, taxable, sort_order, product_image_url
    )
    select v_id,
           nullif(l ->> 'product_id', '')::uuid,
           coalesce(l ->> 'concept', ''),
           coalesce(l ->> 'description', ''),
           coalesce((l ->> 'unit_price')::numeric, 0),
           coalesce(l ->> 'unit', ''),
           coalesce((l ->> 'discount')::numeric, 0),
           coalesce((l ->> 'quantity')::numeric, 1),
           coalesce((l ->> 'taxable')::boolean, true),
           coalesce((l ->> 'sort_order')::integer, (ord - 1)::integer),
           coalesce(l ->> 'product_image_url', '')
      from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) with ordinality as t(l, ord);
  end if;

  select status into v_current from public.documents where id = v_id;
  if v_status is distinct from v_current
     and not (v_locked and v_status = 'draft') then
    update public.documents set status = v_status where id = v_id;
  end if;

  return v_id;
end;
$$;

-- Estimate → invoice. Copies lines, uses the customer's payment terms and
-- marks the estimate as converted. Returns the invoice id (idempotent).
create or replace function public.convert_estimate_to_invoice(p_estimate uuid)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_est public.documents;
  v_terms text;
  v_invoice uuid;
  v_today date := current_date;
begin
  select * into v_est from public.documents where id = p_estimate for update;
  if v_est.id is null then
    raise exception 'Estimate not found.';
  end if;
  if v_est.kind <> 'estimate' then
    raise exception 'Only estimates can be converted.';
  end if;
  if v_est.converted_document_id is not null
     and exists (select 1 from public.documents where id = v_est.converted_document_id) then
    return v_est.converted_document_id;
  end if;

  select coalesce(cu.payment_terms, co.default_payment_terms, 'net30')
    into v_terms
    from public.companies co
    left join public.customers cu on cu.id = v_est.customer_id
   where co.id = v_est.company_id;

  insert into public.documents (
    company_id, kind, customer_id, issue_date, due_date, payment_terms,
    po_number, discount_type, discount_value, partial_deposit, tax_rate_id,
    tax_rate_name, tax_percent, shipping_amount, shipping_taxable, tax_exempt,
    notes, private_notes, terms, footer, status, source_document_id
  )
  values (
    v_est.company_id, 'invoice', v_est.customer_id, v_today,
    v_today + coalesce(public.payment_terms_days(v_terms), 30), v_terms,
    v_est.po_number, v_est.discount_type, v_est.discount_value,
    v_est.partial_deposit, v_est.tax_rate_id, v_est.tax_rate_name,
    v_est.tax_percent, v_est.shipping_amount, v_est.shipping_taxable,
    -- Re-check the exemption on the invoice date.
    coalesce((select tax_exempt
                     and (exemption_expires_on is null or exemption_expires_on >= v_today)
                from public.customers where id = v_est.customer_id), false),
    v_est.notes, v_est.private_notes, v_est.terms, v_est.footer, 'draft', v_est.id
  )
  returning id into v_invoice;

  insert into public.document_lines (
    document_id, product_id, concept, description, unit_price, unit,
    discount, quantity, taxable, sort_order, product_image_url
  )
  select v_invoice, product_id, concept, description, unit_price, unit,
         discount, quantity, taxable, sort_order, product_image_url
    from public.document_lines
   where document_id = v_est.id
   order by sort_order;

  update public.documents
     set status = 'converted', converted_document_id = v_invoice
   where id = v_est.id;

  return v_invoice;
end;
$$;

-- Voids an issued invoice. It stays on record (audit trail).
create or replace function public.void_invoice(p_document uuid, p_reason text default '')
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_doc public.documents;
begin
  select * into v_doc from public.documents where id = p_document for update;
  if v_doc.id is null or v_doc.kind <> 'invoice' then
    raise exception 'Invoice not found.';
  end if;
  if v_doc.status = 'draft' then
    raise exception 'Drafts are not issued: delete the draft instead.';
  end if;
  if v_doc.status = 'voided' then
    return;
  end if;
  if exists (select 1 from public.incomes where document_id = p_document) then
    raise exception 'This invoice has payments. Remove or refund the payments before voiding it.';
  end if;
  update public.documents
     set status = 'voided', voided_at = now(), void_reason = coalesce(p_reason, '')
   where id = p_document;
end;
$$;

-- Deletes an estimate or invoice (issued or not) with its lines and payments.
-- security invoker: row-level security decides who may see and delete it.
create or replace function public.delete_document(p_document uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_doc public.documents;
begin
  select * into v_doc from public.documents where id = p_document for update;
  if v_doc.id is null then
    return;
  end if;
  update public.documents
     set status = 'accepted', converted_document_id = null
   where converted_document_id = p_document and status = 'converted';
  perform set_config('invoicevelo.bypass_lock', 'on', true);
  delete from public.incomes where document_id = p_document;
  delete from public.documents where id = p_document;
  perform set_config('invoicevelo.bypass_lock', 'off', true);
end;
$$;

grant execute on function public.delete_document(uuid) to authenticated;

-- Records a (partial) payment against an invoice. Returns the income id.
create or replace function public.record_payment(
  p_document uuid,
  p_amount numeric,
  p_date date default current_date,
  p_method text default 'ach',
  p_reference text default '',
  p_notes text default ''
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_doc public.documents;
  v_category uuid;
  v_id uuid;
begin
  select * into v_doc from public.documents where id = p_document;
  if v_doc.id is null then
    raise exception 'Invoice not found.';
  end if;
  select id into v_category from public.income_categories
   where company_id = v_doc.company_id and lower(name) = 'invoice payments'
   limit 1;
  insert into public.incomes (
    company_id, title, income_category_id, customer_id, document_id, amount,
    payment_method, date, reference, notes, icon_key
  )
  values (
    v_doc.company_id, 'Payment for ' || v_doc.number, v_category,
    v_doc.customer_id, v_doc.id, round(p_amount, 2), p_method,
    coalesce(p_date, current_date), coalesce(p_reference, ''),
    coalesce(p_notes, ''), 'payments'
  )
  returning id into v_id;
  return v_id;
end;
$$;

-- Pays the remaining balance in one payment.
create or replace function public.mark_invoice_paid(
  p_document uuid,
  p_method text default 'ach',
  p_reference text default ''
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_balance numeric;
begin
  select balance_due into v_balance from public.documents where id = p_document;
  if v_balance is null then
    raise exception 'Invoice not found.';
  end if;
  if v_balance <= 0.005 then
    return null;
  end if;
  return public.record_payment(p_document, v_balance, current_date, p_method, p_reference, '');
end;
$$;

-- Removes every payment recorded against the invoice.
create or replace function public.mark_invoice_unpaid(p_document uuid)
returns void
language sql
security invoker
set search_path = public
as $$
  delete from public.incomes where document_id = p_document;
$$;

-- Marks sent estimates past their "valid until" date as expired.
create or replace function public.expire_estimates()
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_count integer;
begin
  update public.documents
     set status = 'expired'
   where company_id = public.current_company_id()
     and kind = 'estimate'
     and status in ('sent', 'viewed')
     and due_date < current_date;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- Generates the expenses due from recurring templates up to p_until.
create or replace function public.process_recurring_expenses(p_until date default current_date)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  r public.recurring_expenses;
  v_next date;
  v_count integer := 0;
  v_guard integer;
begin
  if not public.company_is_pro(public.current_company_id()) then
    perform public.raise_plan_limit(
      'recurringExpenses', 'Log rent, software and other repeating costs automatically.');
  end if;
  for r in
    select * from public.recurring_expenses
     where company_id = public.current_company_id()
       and active and next_date <= p_until
     for update
  loop
    v_next := r.next_date;
    v_guard := 0;
    while v_next <= p_until
          and (r.end_date is null or v_next <= r.end_date)
          and v_guard < 1000 loop
      insert into public.expenses (
        company_id, title, expense_category_id, amount, date, vendor_id,
        notes, payment_method, icon_key, recurring_expense_id
      )
      values (
        r.company_id, r.name, r.expense_category_id, r.amount, v_next,
        r.vendor_id, r.notes, r.payment_method, r.icon_key, r.id
      );
      v_count := v_count + 1;
      v_guard := v_guard + 1;
      v_next := public.next_recurrence_date(v_next, r.frequency);
    end loop;
    update public.recurring_expenses
       set next_date = v_next,
           active = case when r.end_date is not null and v_next > r.end_date
                         then false else active end
     where id = r.id;
  end loop;
  return v_count;
end;
$$;


-- Plan status for the active company (Settings → Plan, upgrade prompts).
create or replace function public.get_plan_status(p_company uuid default null)
returns table (
  company_id uuid,
  plan text,
  is_pro boolean,
  is_trialing boolean,
  trial_ends_at timestamptz,
  trial_used boolean,
  pro_since timestamptz,
  period text,
  documents_created integer,
  documents_limit integer,
  documents_left integer,
  team_seats_used integer,
  team_seats_limit integer
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_company uuid := coalesce(p_company, public.current_company_id());
  v_period text;
begin
  if not public.is_company_member(v_company) then
    raise exception 'Company not found.' using errcode = '42501';
  end if;
  v_period := public.plan_usage_period(v_company);
  return query
    select c.id,
           c.plan,
           public.company_is_pro(c.id),
           c.plan = 'free' and coalesce(c.trial_ends_at > now(), false),
           c.trial_ends_at,
           c.trial_used or exists (select 1 from public.plan_trials t where t.owner_id = c.owner_id),
           c.pro_since,
           v_period,
           coalesce(u.documents_created, 0),
           case when public.company_is_pro(c.id) then null
                else public.plan_limit('free_documents_per_month') end,
           case when public.company_is_pro(c.id) then null
                else greatest(public.plan_limit('free_documents_per_month')
                              - coalesce(u.documents_created, 0), 0) end,
           public.team_seats_used(c.id),
           case when public.company_is_pro(c.id)
                then public.plan_limit('pro_team_invites') else 0 end
      from public.companies c
      left join public.plan_usage u on u.owner_id = c.owner_id and u.period = v_period
     where c.id = v_company;
end;
$$;

-- Old no-card trial (now started in Stripe Checkout instead).
-- The Pro trial starts in Stripe Checkout (card first); this no-card path is off.
create or replace function public.start_pro_trial(p_company uuid default null)
returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception 'Start your free trial from checkout: add a card and you won''t be charged for 7 days.';
end;
$$;

-- Billing only (Stripe webhook): records the card-first trial.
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

-- Billing only (service role, e.g. the Stripe webhook): set Free or Pro.
create or replace function public.set_company_plan(
  p_company uuid,
  p_plan text,
  p_stripe_customer_id text default null,
  p_stripe_subscription_id text default null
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
  if not exists (select 1 from public.companies where id = p_company) then
    raise exception 'Company not found.';
  end if;
  perform set_config('invoicevelo.plan_write', 'on', true);
  update public.companies
     set plan = p_plan,
         pro_since = case when p_plan = 'pro' then coalesce(pro_since, now()) else null end,
         stripe_customer_id = coalesce(p_stripe_customer_id, stripe_customer_id),
         stripe_subscription_id = coalesce(p_stripe_subscription_id, stripe_subscription_id)
   where id = p_company;
  perform set_config('invoicevelo.plan_write', 'off', true);
end;
$$;


-- =============================================================================
-- 9. Reporting views (respect RLS: security_invoker)
-- =============================================================================

-- Team list with names/emails.
create or replace view public.v_company_members
with (security_invoker = true) as
select m.company_id,
       p.id,
       p.name,
       p.email,
       m.role,
       m.is_primary,
       m.created_at
  from public.company_members m
  join public.profiles p on p.id = m.user_id;

-- Materials with the products that use them (app field product_ids).
create or replace view public.v_materials
with (security_invoker = true) as
select mt.*,
       coalesce(
         (select array_agg(distinct pc.product_id)
            from public.product_components pc
           where pc.material_id = mt.id),
         '{}'::uuid[]
       ) as product_ids
  from public.materials mt;

-- Open invoices with aging bucket as of today.
create or replace view public.v_ar_aging
with (security_invoker = true) as
select d.company_id,
       d.id as document_id,
       d.number,
       d.customer_id,
       coalesce(nullif(c.company, ''), c.name) as customer_name,
       d.issue_date,
       d.due_date,
       d.total,
       d.paid_total,
       d.balance_due,
       greatest(current_date - d.due_date, 0) as days_past_due,
       case
         when current_date - d.due_date <= 0 then 'current'
         when current_date - d.due_date <= 30 then '1-30'
         when current_date - d.due_date <= 60 then '31-60'
         when current_date - d.due_date <= 90 then '61-90'
         else '90+'
       end as bucket
  from public.documents d
  join public.customers c on c.id = d.customer_id
 where d.kind = 'invoice'
   and d.status not in ('draft', 'voided')
   and d.balance_due > 0.005
   and public.company_is_pro(d.company_id);

-- Sales tax per invoice, ready to group by jurisdiction and period.
create or replace view public.v_sales_tax_detail
with (security_invoker = true) as
select d.company_id,
       d.id as document_id,
       d.number,
       d.issue_date,
       d.tax_exempt,
       d.tax_rate_id,
       d.tax_rate_name,
       d.tax_percent,
       d.total - d.tax_total as gross_sales,
       case when d.tax_exempt then d.total - d.tax_total else 0 end as exempt_sales,
       d.taxable_subtotal as taxable_sales,
       case when d.tax_exempt then 0
            else d.total - d.tax_total - d.taxable_subtotal end as non_taxable_sales,
       d.tax_total,
       d.paid_total
  from public.documents d
 where d.kind = 'invoice'
   and d.status not in ('draft', 'voided')
   and public.company_is_pro(d.company_id);

-- 1099-NEC totals per vendor and calendar year.
create or replace view public.v_vendor_1099
with (security_invoker = true) as
select v.company_id,
       v.id as vendor_id,
       coalesce(nullif(v.company, ''), v.name) as vendor_name,
       v.entity_type,
       v.tin_last4,
       v.w9_on_file,
       v.is_1099_eligible,
       extract(year from e.date)::integer as tax_year,
       coalesce(sum(e.amount) filter (where e.payment_method not in ('card', 'paypal')), 0)
         as reportable_total,
       coalesce(sum(e.amount) filter (where e.payment_method in ('card', 'paypal')), 0)
         as excluded_total,
       public.form_1099_threshold(extract(year from e.date)::integer) as threshold,
       (v.is_1099_eligible
        and v.entity_type not in ('cCorporation', 'sCorporation', 'llcCCorp', 'llcSCorp')
        and coalesce(sum(e.amount) filter (where e.payment_method not in ('card', 'paypal')), 0)
            >= public.form_1099_threshold(extract(year from e.date)::integer))
         as form_required
  from public.vendors v
  join public.expenses e on e.vendor_id = v.id
 where public.company_is_pro(v.company_id)
 group by v.company_id, v.id, extract(year from e.date);

-- Profit & loss lines by Schedule C category (cash basis, by month).
create or replace view public.v_expenses_by_schedule_c
with (security_invoker = true) as
select e.company_id,
       date_trunc('month', e.date)::date as month,
       coalesce(c.name, 'Uncategorized') as category,
       coalesce(c.schedule_c_line, '') as schedule_c_line,
       sum(e.amount) as amount
  from public.expenses e
  left join public.expense_categories c on c.id = e.expense_category_id
 where public.company_is_pro(e.company_id)
 group by e.company_id, date_trunc('month', e.date), c.name, c.schedule_c_line;


-- =============================================================================
-- 10. Row Level Security
-- =============================================================================

alter table public.profiles          enable row level security;
alter table public.companies         enable row level security;
alter table public.company_members   enable row level security;
alter table public.team_invites      enable row level security;
alter table public.entity_counters   enable row level security;
alter table public.plan_usage        enable row level security;
alter table public.plan_trials       enable row level security;

-- Plan usage: the owner and members of the owner's companies read it.
-- Written only by consume_document_slot() / set_company_trial().
drop policy if exists plan_usage_select on public.plan_usage;
create policy plan_usage_select on public.plan_usage
  for select to authenticated
  using (
    owner_id = auth.uid()
    or exists (select 1 from public.companies c
                where c.owner_id = plan_usage.owner_id
                  and public.is_company_member(c.id))
  );
-- plan_trials: no policies → only through security definer functions.

-- Profiles: yourself, plus people in your companies (to show names).
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    id = auth.uid()
    or exists (
      select 1 from public.company_members mine
      join public.company_members theirs on theirs.company_id = mine.company_id
      where mine.user_id = auth.uid() and theirs.user_id = profiles.id
    )
  );

drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (
    id = auth.uid()
    and (active_company_id is null or public.is_company_member(active_company_id))
  );

-- Companies: members read; admins update. Create/delete through RPCs only.
drop policy if exists companies_select on public.companies;
create policy companies_select on public.companies
  for select to authenticated
  using (public.is_company_member(id));

drop policy if exists companies_update on public.companies;
create policy companies_update on public.companies
  for update to authenticated
  using (public.is_company_admin(id))
  with check (public.is_company_admin(id));

-- Members: visible to co-members. Changes through RPCs only.
drop policy if exists company_members_select on public.company_members;
create policy company_members_select on public.company_members
  for select to authenticated
  using (public.is_company_member(company_id));

-- Invites: admins of the company and the invited person can read.
drop policy if exists team_invites_select on public.team_invites;
create policy team_invites_select on public.team_invites
  for select to authenticated
  using (
    public.is_company_admin(company_id)
    or invited_email = lower(coalesce(auth.jwt() ->> 'email', ''))
  );

-- entity_counters: no policies → only reachable through security definer functions.

-- Business tables: full access for members of the row's company.
do $$
declare
  t text;
begin
  foreach t in array array[
    'customers','vendors','product_categories','materials','products',
    'product_components','product_price_ranges','documents','document_lines',
    'income_categories','incomes','expense_categories','expenses',
    'recurring_expenses','reminders'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_select', t);
    execute format('drop policy if exists %I on public.%I', t || '_insert', t);
    execute format('drop policy if exists %I on public.%I', t || '_update', t);
    execute format('drop policy if exists %I on public.%I', t || '_delete', t);
    execute format(
      'create policy %I on public.%I for select to authenticated
         using (public.is_company_member(company_id))', t || '_select', t);
    execute format(
      'create policy %I on public.%I for insert to authenticated
         with check (public.is_company_member(company_id))', t || '_insert', t);
    execute format(
      'create policy %I on public.%I for update to authenticated
         using (public.is_company_member(company_id))
         with check (public.is_company_member(company_id))', t || '_update', t);
    execute format(
      'create policy %I on public.%I for delete to authenticated
         using (public.is_company_member(company_id))', t || '_delete', t);
  end loop;
end $$;

-- Audit trail: read-only.
alter table public.document_events enable row level security;
drop policy if exists document_events_select on public.document_events;
create policy document_events_select on public.document_events
  for select to authenticated
  using (public.is_company_member(company_id));


-- =============================================================================
-- 11. Storage (company logos, product images)
--     Upload path: <company_id>/<file name>, e.g. 7f3c…/logo.png
-- =============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('company-logos', 'company-logos', true, 2097152,
   array['image/png', 'image/jpeg', 'image/webp', 'image/svg+xml']),
  ('product-images', 'product-images', true, 5242880,
   array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists invoicevelo_storage_read on storage.objects;
create policy invoicevelo_storage_read on storage.objects
  for select to public
  using (bucket_id in ('company-logos', 'product-images'));

drop policy if exists invoicevelo_storage_insert on storage.objects;
create policy invoicevelo_storage_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id in ('company-logos', 'product-images')
    and public.is_company_member(public.try_uuid((storage.foldername(name))[1]))
  );

drop policy if exists invoicevelo_storage_update on storage.objects;
create policy invoicevelo_storage_update on storage.objects
  for update to authenticated
  using (
    bucket_id in ('company-logos', 'product-images')
    and public.is_company_member(public.try_uuid((storage.foldername(name))[1]))
  );

drop policy if exists invoicevelo_storage_delete on storage.objects;
create policy invoicevelo_storage_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id in ('company-logos', 'product-images')
    and public.is_company_member(public.try_uuid((storage.foldername(name))[1]))
  );


-- =============================================================================
-- 12. Grants
-- =============================================================================

-- Nothing is readable without signing in.
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;

grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- System-maintained tables: read-only (or not at all) for users.
revoke insert, update, delete on public.document_events from authenticated;
revoke all on public.entity_counters from authenticated;
revoke insert, delete on public.companies from authenticated;
revoke insert, update, delete on public.company_members from authenticated;
revoke insert, update, delete on public.team_invites from authenticated;
revoke insert, delete on public.profiles from authenticated;
revoke insert, update, delete on public.plan_usage from authenticated;
revoke all on public.plan_trials from authenticated;

-- Functions: signed-in users only.
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;

-- Internal helpers are not meant to be called directly from the app.
revoke execute on function public.ensure_same_company(regclass, uuid, uuid) from authenticated;
revoke execute on function public.sync_invoice_payments(uuid) from authenticated;
revoke execute on function public.handle_new_user() from authenticated;
revoke execute on function public.consume_document_slot(uuid) from authenticated;
revoke execute on function public.raise_plan_limit(text, text) from authenticated;
revoke execute on function public.assert_team_seat_available(uuid, text) from authenticated;
revoke execute on function public.companies_plan_guard() from authenticated;

-- Billing webhooks (service role) set the plan.
revoke execute on function public.set_company_plan(uuid, text, text, text) from authenticated;
grant execute on function public.set_company_plan(uuid, text, text, text) to service_role;
revoke execute on function public.set_company_trial(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.set_company_trial(uuid, timestamptz) to service_role;

-- =============================================================================
-- Checkout before company setup: billing kept on the user until their first
-- company exists.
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

-- =============================================================================
-- Done. Quick check (run as a signed-in user from the app):
--   select public.create_company('Acme Plumbing', 'TX');
-- =============================================================================
