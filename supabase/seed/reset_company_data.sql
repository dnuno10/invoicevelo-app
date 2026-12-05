-- =============================================================================
-- Deletes ALL business data of the active company of the profile below:
-- estimates, invoices, payments, income, expenses, customers, vendors,
-- products, materials, categories and reminders. The company itself, its
-- settings, logo, plan and team stay. Document numbering restarts at 0001.
--
-- Use it before loading seed/rivera_home_services.sql again.
-- This cannot be undone.
-- =============================================================================
do $reset$
declare
  v_profile constant uuid := 'a251c8f8-be38-41fd-a7c5-39620695bfb7';
  v_company uuid;
begin
  select active_company_id into v_company from public.profiles where id = v_profile;
  if v_company is null then
    raise exception 'Profile % has no active company.', v_profile;
  end if;

  -- Lets issued invoices (and their lines) be deleted.
  perform set_config('invoicevelo.bypass_lock', 'on', true);

  delete from public.reminders          where company_id = v_company;
  delete from public.incomes            where company_id = v_company;
  delete from public.expenses           where company_id = v_company;
  delete from public.recurring_expenses where company_id = v_company;
  delete from public.documents          where company_id = v_company;
  delete from public.entity_counters    where company_id = v_company;
  delete from public.products           where company_id = v_company;
  delete from public.materials          where company_id = v_company;
  delete from public.product_categories where company_id = v_company;
  delete from public.vendors            where company_id = v_company;
  delete from public.customers          where company_id = v_company;
  delete from public.income_categories  where company_id = v_company;
  delete from public.expense_categories where company_id = v_company;

  perform set_config('invoicevelo.bypass_lock', 'off', true);
  raise notice 'Company % emptied.', v_company;
end;
$reset$;
