-- =============================================================================
-- InvoiceVelo demo data: Rivera Home Services (home repair, Austin, TX)
-- December 1, 2025 → December 2026 (nothing is dated after today).
--
-- Run once in Supabase → SQL Editor. It loads into the active company of the
-- profile below and renames it "Rivera Home Services" (the logo is kept).
-- To load it again, run seed/reset_company_data.sql first.
--
-- What it creates:
--   company profile + Austin, TX sales tax (8.25%)
--   9 vendors, 15 materials, 22 products/services (with bills of materials)
--   16 customers (homeowners, businesses, 2 tax-exempt)
--   ~130 estimates and ~150 invoices (paid, partially paid, overdue, void,
--   drafts), their payments, other income, ~13 months of expenses, reminders.
-- =============================================================================

-- ----------------------------------------------------------------- spec tables
drop table if exists pg_temp.seed_vendors, pg_temp.seed_materials,
  pg_temp.seed_products, pg_temp.seed_components, pg_temp.seed_customers,
  pg_temp.seed_jobs, pg_temp.seed_job_lines, pg_temp.seed_plan;

create temp table seed_vendors (
  key text primary key, name text, company text, contact text, phone text,
  email text, street text, city text, zip text, entity text,
  is_1099 boolean, w9 boolean, notes text, id uuid
);
insert into seed_vendors values
  ('hd',      'The Home Depot Pro',        'The Home Depot',        'Pro Desk',        '(512) 555-0110', 'prodesk.austin@example.com',  '6929 Airport Blvd',     'Austin',     '78752', 'cCorporation',    false, false, 'Pro Xtra account #4471',          null),
  ('lowes',   'Lowe''s Pro Supply',        'Lowe''s',               'Pro Services',    '(512) 555-0111', 'pro.austin@example.com',      '5900 S Pleasant Valley', 'Austin',    '78741', 'cCorporation',    false, false, '',                                null),
  ('ferg',    'Ferguson Plumbing Supply',  'Ferguson',              'Dana Whitfield',  '(512) 555-0112', 'dana.whitfield@example.com',  '2100 Kramer Ln',        'Austin',     '78758', 'cCorporation',    false, false, 'Net 30 trade account',            null),
  ('graybar', 'Graybar Electric',          'Graybar',               'Counter sales',   '(512) 555-0113', 'austin.counter@example.com',  '8200 Cameron Rd',       'Austin',     '78754', 'cCorporation',    false, false, '',                                null),
  ('sw',      'Sherwin-Williams',          'Sherwin-Williams',      'Store #1882',     '(512) 555-0114', 'store1882@example.com',       '4001 N Lamar Blvd',     'Austin',     '78756', 'cCorporation',    false, false, 'Contractor pricing on file',      null),
  ('sunbelt', 'Sunbelt Rentals',           'Sunbelt Rentals',       'Rental desk',     '(512) 555-0115', 'rentals.austin@example.com',  '10300 N IH-35',         'Austin',     '78753', 'cCorporation',    false, false, '',                                null),
  ('marcus',  'Marcus Lopez',              'Lopez Electric LLC',    'Marcus Lopez',    '(512) 555-0116', 'marcus.lopez@example.com',    '1408 Ferguson Dr',      'Pflugerville','78660','singleMemberLlc', true,  true,  'Licensed electrician (subcontractor). W-9 on file.', null),
  ('sf',      'State Farm — Tom Becker',   'State Farm Insurance',  'Tom Becker',      '(512) 555-0117', 'tom.becker@example.com',      '3300 Bee Caves Rd',     'Austin',     '78746', 'cCorporation',    false, false, 'General liability + commercial auto', null),
  ('att',     'AT&T Business',             'AT&T',                  'Business care',   '(800) 555-0118', 'business@example.com',        '',                      '',           '',      'cCorporation',    false, false, '2 lines + hotspot',               null);

create temp table seed_materials (
  sku text primary key, name text, type text, unit text, cost numeric,
  stock numeric, vendor_key text, description text, id uuid
);
insert into seed_materials values
  ('M-PEX12',   'PEX pipe 1/2"',                 'Plumbing',   'ft',     0.65,  240, 'ferg',    'Red/blue PEX-A, 100 ft coils', null),
  ('M-CUFIT',   'Copper fittings assortment',    'Plumbing',   'pack',   18.00, 12,  'ferg',    'Elbows, tees and couplings',   null),
  ('M-WH50',    '50-gal gas water heater',       'Plumbing',   'each',   720.00, 2,  'ferg',    'Rheem Performance 40k BTU',    null),
  ('M-FAUCET',  'Kitchen faucet (pull-down)',    'Plumbing',   'each',   140.00, 3,  'hd',      'Moen single-handle, stainless', null),
  ('M-CAULK',   'Silicone caulk',                'Supplies',   'tube',   8.50,  24,  'hd',      '100% silicone, white',         null),
  ('M-DRYWALL', 'Drywall sheet 4x8 1/2"',        'Drywall',    'sheet',  14.00, 18,  'lowes',   'Standard gypsum board',        null),
  ('M-MUD',     'Joint compound',                'Drywall',    'bucket', 17.00, 6,   'lowes',   'All-purpose, 4.5 gal',         null),
  ('M-PAINT',   'Interior paint (eggshell)',     'Paint',      'gal',    38.00, 20,  'sw',      'SuperPaint, contractor price', null),
  ('M-TAPE',    'Painter''s tape',               'Paint',      'roll',   6.50,  30,  'sw',      '1.88 in x 60 yd',              null),
  ('M-GFCI',    'GFCI outlet 15A',               'Electrical', 'each',   18.00, 16,  'graybar', 'Tamper-resistant, white',      null),
  ('M-ROMEX',   'Romex 12/2 wire',               'Electrical', 'ft',     0.95,  250, 'graybar', 'NM-B with ground',             null),
  ('M-FAN52',   'Ceiling fan 52"',               'Electrical', 'each',   110.00, 4,  'hd',      'With LED light kit',           null),
  ('M-FILTER',  'HVAC filter 16x25x1',           'HVAC',       'each',   9.00,  36,  'hd',      'MERV 11',                      null),
  ('M-SCREWS',  'Wood screws & fasteners',       'Supplies',   'box',    15.00, 10,  'lowes',   'Assorted, exterior grade',     null),
  ('M-DOOR',    'Pre-hung interior door',        'Carpentry',  'each',   165.00, 2,  'lowes',   '30" six-panel, primed',        null);

create temp table seed_products (
  sku text primary key, name text, type text, price numeric, cost numeric,
  unit text, taxable boolean, category text, description text
);
-- Services are labor (not taxed here); parts and materials are taxed.
insert into seed_products values
  ('LAB-HR',     'General handyman labor',        'service', 85,    0,   'hr',    false, 'General Repairs',   'Per hour, 1-hour minimum'),
  ('LAB-PLB',    'Licensed plumber labor',        'service', 115,   0,   'hr',    false, 'Plumbing',          'Per hour'),
  ('LAB-ELC',    'Licensed electrician labor',    'service', 125,   0,   'hr',    false, 'Electrical',        'Per hour (subcontracted)'),
  ('SVC-DIAG',   'Diagnostic service call',       'service', 89,    0,   'visit', false, 'General Repairs',   'Includes first 30 minutes on site'),
  ('SVC-WH',     'Water heater installation',     'service', 650,   0,   'job',   false, 'Plumbing',          'Remove old unit, install, test and haul away'),
  ('SVC-FAUC',   'Faucet replacement',            'service', 175,   0,   'each',  false, 'Plumbing',          'Install customer- or company-supplied faucet'),
  ('SVC-PAINT',  'Interior painting',             'service', 3.25,  0,   'sq ft', false, 'Painting & Drywall','Walls, two coats, includes prep'),
  ('SVC-DRYW',   'Drywall patch & texture',       'service', 225,   0,   'patch', false, 'Painting & Drywall','Up to 4x4 ft, texture matched'),
  ('SVC-HVAC',   'HVAC tune-up',                  'service', 149,   0,   'system',false, 'HVAC',              'Inspection, coil cleaning, refrigerant check'),
  ('SVC-FAN',    'Ceiling fan installation',      'service', 165,   0,   'each',  false, 'Electrical',        'Existing box, includes balancing'),
  ('SVC-DOOR',   'Interior door installation',    'service', 210,   0,   'each',  false, 'Carpentry',         'Hang, shim and install hardware'),
  ('SVC-CAULK',  'Re-caulk tub or shower',        'service', 140,   0,   'each',  false, 'Plumbing',          'Remove old caulk, mildew treatment'),
  ('SVC-GUTTER', 'Gutter cleaning',               'service', 189,   0,   'home',  false, 'General Repairs',   'Single story, includes downspout flush'),
  ('WH-50G',     '50-gal gas water heater',       'product', 1150,  0,   'each',  true,  'Plumbing',          'Rheem Performance, 6-year warranty'),
  ('FAUC-KIT',   'Kitchen faucet (pull-down)',    'product', 245,   0,   'each',  true,  'Plumbing',          'Moen single-handle, stainless'),
  ('FAN-52',     'Ceiling fan 52" with light',    'product', 189,   0,   'each',  true,  'Electrical',        'LED light kit, remote'),
  ('PAINT-GAL',  'Interior paint',                'product', 58,    0,   'gal',   true,  'Painting & Drywall','Sherwin-Williams SuperPaint'),
  ('DRYWALL-SHT','Drywall sheet 1/2"',            'product', 24,    0,   'sheet', true,  'Painting & Drywall','4x8 ft'),
  ('GFCI',       'GFCI outlet',                   'product', 38,    0,   'each',  true,  'Electrical',        '15A tamper-resistant'),
  ('FILTER',     'HVAC filter 16x25',             'product', 22,    0,   'each',  true,  'HVAC',              'MERV 11'),
  ('DOOR-SLAB',  'Pre-hung interior door',        'product', 260,   0,   'each',  true,  'Carpentry',         '30" six-panel, primed'),
  ('SUPPLY',     'Job supplies & fasteners',      'product', 35,    0,   'job',   true,  'General Repairs',   'Caulk, tape, screws, anchors');

-- Bill of materials (product cost = sum of these).
create temp table seed_components (product_sku text, material_sku text, qty numeric, ord int);
insert into seed_components values
  ('WH-50G', 'M-WH50', 1, 0), ('WH-50G', 'M-CUFIT', 1, 1), ('WH-50G', 'M-PEX12', 10, 2),
  ('FAUC-KIT', 'M-FAUCET', 1, 0), ('FAUC-KIT', 'M-CAULK', 1, 1),
  ('FAN-52', 'M-FAN52', 1, 0),
  ('PAINT-GAL', 'M-PAINT', 1, 0),
  ('DRYWALL-SHT', 'M-DRYWALL', 1, 0),
  ('GFCI', 'M-GFCI', 1, 0),
  ('FILTER', 'M-FILTER', 1, 0),
  ('DOOR-SLAB', 'M-DOOR', 1, 0), ('DOOR-SLAB', 'M-SCREWS', 0.25, 1),
  ('SUPPLY', 'M-CAULK', 1, 0), ('SUPPLY', 'M-TAPE', 1, 1), ('SUPPLY', 'M-SCREWS', 0.5, 2),
  ('SVC-DRYW', 'M-MUD', 0.25, 0), ('SVC-DRYW', 'M-TAPE', 0.5, 1),
  ('SVC-PAINT', 'M-TAPE', 0.01, 0);

create temp table seed_customers (
  key int primary key, name text, company text, contact text, phone text,
  email text, street text, city text, zip text, terms text,
  exempt boolean, reason text, cert text, biz boolean, notes text, id uuid
);
insert into seed_customers values
  (1,  'Jennifer Walsh',           '',                               '',               '(512) 555-0201', 'jennifer.walsh@example.com',  '1804 S 5th St',        'Austin',      '78704', 'dueOnReceipt', false, 'none', '', false, 'Gate code 4417. Two dogs.', null),
  (2,  'Marcus & Tanya Brooks',    '',                               'Tanya Brooks',   '(512) 555-0202', 'tanya.brooks@example.com',    '2211 Red Bud Ln',      'Round Rock',  '78664', 'net15',        false, 'none', '', false, '', null),
  (3,  'David Nguyen',             '',                               '',               '(512) 555-0203', 'david.nguyen@example.com',    '709 Kelly Ln',         'Pflugerville','78660', 'dueOnReceipt', false, 'none', '', false, 'Prefers text messages.', null),
  (4,  'Sarah Kim',                '',                               '',               '(512) 555-0204', 'sarah.kim@example.com',       '1302 Brushy Creek Rd', 'Cedar Park',  '78613', 'net15',        false, 'none', '', false, '', null),
  (5,  'Robert Hernandez',         '',                               '',               '(512) 555-0205', 'robert.hernandez@example.com','6512 Slaughter Ln',    'Austin',      '78745', 'dueOnReceipt', false, 'none', '', false, '', null),
  (6,  'Emily Carter',             '',                               '',               '(512) 555-0206', 'emily.carter@example.com',    '402 E University Ave', 'Georgetown',  '78626', 'net15',        false, 'none', '', false, 'Historic home: lead-safe practices.', null),
  (7,  'Luis & Ana Morales',       '',                               'Ana Morales',    '(512) 555-0207', 'ana.morales@example.com',     '5108 Onion Creek Pkwy','Austin',      '78744', 'dueOnReceipt', false, 'none', '', false, '', null),
  (8,  'Karen Mitchell',           '',                               '',               '(512) 555-0208', 'karen.mitchell@example.com',  '1907 Hero Way',        'Leander',     '78641', 'net15',        false, 'none', '', false, '', null),
  (9,  'Amanda Price',             'Oakridge Property Management',   'Amanda Price',   '(512) 555-0209', 'amanda@example.com',          '100 Congress Ave Ste 400','Austin',   '78701', 'net30',        false, 'none', '', true,  '38 rental units across Austin. Send invoices to AP.', null),
  (10, 'Kevin Ortiz',              'Lone Star Rentals LLC',          'Kevin Ortiz',    '(512) 555-0210', 'kevin.ortiz@example.com',     '8800 Research Blvd',   'Austin',      '78758', 'net30',        false, 'none', '', true,  'Make-ready work between tenants.', null),
  (11, 'Dr. Priya Shah',           'Bluebonnet Dental Studio',       'Office manager', '(512) 555-0211', 'office@example.com',          '3601 Far West Blvd',   'Austin',      '78731', 'net15',        false, 'none', '', true,  'Work after 5 pm only.', null),
  (12, 'Miguel Santos',            'Hill Country Taqueria',          'Miguel Santos',  '(512) 555-0212', 'miguel.santos@example.com',   '1520 E Cesar Chavez St','Austin',     '78702', 'net15',        false, 'none', '', true,  '', null),
  (13, 'Pastor James Holloway',    'Riverside Community Church',     'Church office',  '(512) 555-0213', 'church.office@example.com',   '2400 Riverside Dr',    'Austin',      '78741', 'net30',        true,  'nonprofit',  'Texas Form 01-339 on file (exp. 2027)', true, 'Sales tax exempt.', null),
  (14, 'Facilities Department',    'Cedar Valley Municipal Utility District', 'Rachel Gomez', '(512) 555-0214', 'facilities@example.com', '900 Utility Way', 'Cedar Park', '78613', 'net45', true, 'government', 'Government entity — Form 01-339', true, 'PO required on every invoice.', null),
  (15, 'Thomas Reed',              '',                               '',               '(512) 555-0215', 'thomas.reed@example.com',     '3110 Windsor Rd',      'Austin',      '78703', 'dueOnReceipt', false, 'none', '', false, '', null),
  (16, 'Grace Lee',                '',                               '',               '(512) 555-0216', 'grace.lee@example.com',       '4705 Balcones Dr',     'Austin',      '78731', 'net15',        false, 'none', '', false, 'Referred by Sarah Kim.', null);

-- Job templates: what a typical estimate/invoice for each kind of job holds.
create temp table seed_jobs (
  id int primary key, name text, peak int[], nmax int, direct boolean, biz_only boolean
);
insert into seed_jobs values
  (1,  'Water heater replacement',      '{11,12,1,2}', 1, false, false),
  (2,  'Kitchen faucet replacement',    '{}',          1, true,  false),
  (3,  'Interior painting',             '{3,4,5,9}',   1, false, false),
  (4,  'Drywall repair & texture',      '{}',          3, false, false),
  (5,  'Ceiling fan installation',      '{5,6,7,8}',   3, false, false),
  (6,  'Outlet & GFCI upgrade',         '{}',          1, false, false),
  (7,  'HVAC tune-up',                  '{4,5,6,10}',  2, true,  false),
  (8,  'Interior door replacement',     '{}',          3, false, false),
  (9,  'Bathroom refresh',              '{1,2,3}',     1, false, false),
  (10, 'Service call & minor repairs',  '{}',          1, true,  false),
  (11, 'Plumbing leak repair',          '{12,1,2}',    1, true,  false),
  (12, 'Gutter cleaning',               '{10,11}',     1, true,  false),
  (13, 'Rental make-ready',             '{5,6,7,8}',   1, false, true);

-- qty = n (the job's count) when scaled, else qmin..qmax by step.
create temp table seed_job_lines (
  job int, ord int, sku text, qmin numeric, qmax numeric, step numeric, scaled boolean
);
insert into seed_job_lines values
  (1, 0, 'WH-50G', 1, 1, 1, false), (1, 1, 'SVC-WH', 1, 1, 1, false), (1, 2, 'SUPPLY', 1, 1, 1, false),
  (2, 0, 'FAUC-KIT', 1, 1, 1, false), (2, 1, 'SVC-FAUC', 1, 1, 1, false),
  (3, 0, 'SVC-PAINT', 300, 1600, 50, false), (3, 1, 'PAINT-GAL', 3, 12, 1, false), (3, 2, 'SUPPLY', 1, 2, 1, false),
  (4, 0, 'SVC-DRYW', 1, 1, 1, true), (4, 1, 'DRYWALL-SHT', 1, 3, 1, false), (4, 2, 'PAINT-GAL', 1, 2, 1, false),
  (5, 0, 'FAN-52', 1, 1, 1, true), (5, 1, 'SVC-FAN', 1, 1, 1, true),
  (6, 0, 'GFCI', 2, 8, 1, false), (6, 1, 'LAB-ELC', 2, 5, 1, false),
  (7, 0, 'SVC-HVAC', 1, 1, 1, true), (7, 1, 'FILTER', 2, 4, 1, false),
  (8, 0, 'DOOR-SLAB', 1, 1, 1, true), (8, 1, 'SVC-DOOR', 1, 1, 1, true), (8, 2, 'SUPPLY', 1, 1, 1, false),
  (9, 0, 'SVC-CAULK', 1, 1, 1, false), (9, 1, 'LAB-HR', 4, 10, 1, false), (9, 2, 'PAINT-GAL', 1, 3, 1, false), (9, 3, 'SUPPLY', 1, 1, 1, false),
  (10, 0, 'SVC-DIAG', 1, 1, 1, false), (10, 1, 'LAB-HR', 1, 3, 1, false),
  (11, 0, 'SVC-DIAG', 1, 1, 1, false), (11, 1, 'LAB-PLB', 1, 3, 1, false), (11, 2, 'SUPPLY', 1, 2, 1, false),
  (12, 0, 'SVC-GUTTER', 1, 1, 1, false),
  (13, 0, 'LAB-HR', 8, 24, 2, false), (13, 1, 'PAINT-GAL', 4, 10, 1, false), (13, 2, 'DRYWALL-SHT', 2, 6, 1, false), (13, 3, 'SUPPLY', 2, 3, 1, false);

-- The documents to create, in date order (filled by the main block).
create temp table seed_plan (
  seq serial primary key, kind text, issue date, customer_key int, job int,
  n int, outcome text, est_seq int, doc_id uuid
);

-- ---------------------------------------------------------------- helpers
create or replace function pg_temp.seed_add_lines(p_company uuid, p_doc uuid, p_job int, p_n int)
returns void
language plpgsql
as $$
declare
  l record;
  v_qty numeric;
begin
  for l in
    select jl.*, p.id as pid, p.name as pname, p.description as pdesc,
           p.base_price, p.unit, p.taxable
      from pg_temp.seed_job_lines jl
      join public.products p on p.company_id = p_company and p.sku = jl.sku
     where jl.job = p_job
     order by jl.ord
  loop
    v_qty := case when l.scaled then p_n
                  else l.qmin + floor(random() * ((l.qmax - l.qmin) / l.step + 1)) * l.step end;
    insert into public.document_lines
      (company_id, document_id, product_id, concept, description, unit_price, unit, quantity, taxable, sort_order)
    values
      (p_company, p_doc, l.pid, l.pname, l.pdesc, l.base_price, l.unit, v_qty, l.taxable, l.ord);
  end loop;
end;
$$;

create or replace function pg_temp.seed_pay(p_company uuid, p_doc uuid, p_amount numeric, p_date date, p_category uuid)
returns void
language plpgsql
as $$
declare
  v_r double precision := random();
  v_method text;
  v_ref text;
  v_number text;
  v_customer uuid;
begin
  if p_amount <= 0 then
    return;
  end if;
  select number, customer_id into v_number, v_customer from public.documents where id = p_doc;
  if v_r < 0.30 then
    v_method := 'zelle'; v_ref := 'Zelle ' || upper(substr(md5(random()::text), 1, 8));
  elsif v_r < 0.55 then
    v_method := 'check'; v_ref := 'Check #' || (1000 + floor(random() * 8999))::int;
  elsif v_r < 0.80 then
    v_method := 'card';  v_ref := 'Visa •••• ' || lpad((floor(random() * 9999))::int::text, 4, '0');
  elsif v_r < 0.95 then
    v_method := 'ach';   v_ref := 'ACH ' || (100000 + floor(random() * 899999))::int;
  else
    v_method := 'cash';  v_ref := '';
  end if;
  insert into public.incomes
    (company_id, title, income_category_id, customer_id, document_id, amount,
     payment_method, date, reference, icon_key, created_at)
  values
    (p_company, 'Payment for ' || v_number, p_category, v_customer, p_doc,
     round(p_amount, 2), v_method, p_date, v_ref, 'payments', p_date + time '16:00');
end;
$$;

create or replace function pg_temp.seed_expense(
  p_company uuid, p_today date, p_date date, p_title text, p_category text,
  p_vendor_key text, p_vendor_text text, p_amount double precision, p_method text,
  p_icon text, p_reference text, p_description text
)
returns void
language plpgsql
as $$
begin
  if p_date > p_today then
    return;
  end if;
  insert into public.expenses
    (company_id, title, expense_category_id, amount, date, description,
     vendor_id, vendor, reference, payment_method, icon_key, created_at)
  values
    (p_company, p_title,
     (select id from public.expense_categories
       where company_id = p_company and lower(name) = lower(p_category)),
     round(p_amount::numeric, 2), p_date, coalesce(p_description, ''),
     (select id from pg_temp.seed_vendors where key = p_vendor_key),
     coalesce(p_vendor_text, ''), coalesce(p_reference, ''), p_method, p_icon,
     p_date + time '18:00');
end;
$$;

-- ------------------------------------------------------------------ main
do $seed$
declare
  v_profile constant uuid := 'a251c8f8-be38-41fd-a7c5-39620695bfb7';
  v_start   constant date := date '2025-12-01';
  v_today   date := least(current_date, date '2026-12-31');
  v_company uuid;
  v_owner uuid;
  v_period text;
  v_usage_before integer;
  v_base integer;
  v_month date;
  v_month_end date;
  v_count integer;
  v_day date;
  v_age integer;
  v_r double precision;
  v_outcome text;
  v_seq integer;
  v_cust record;
  v_job record;
  r record;
  v_doc uuid;
  v_est uuid;
  v_total numeric;
  v_due date;
  v_pay date;
  v_first numeric;
  v_cat_pay uuid;
  v_cat_other uuid;
  v_vendor text;
  v_i integer;
  v_check integer := 1041;
  v_discount_type text;
  v_discount numeric;
begin
  -- Company -------------------------------------------------------------
  select active_company_id into v_company from public.profiles where id = v_profile;
  if v_company is null then
    select id into v_company from public.companies
     where owner_id = v_profile order by created_at limit 1;
  end if;
  if v_company is null then
    raise exception 'No company found for profile %.', v_profile;
  end if;
  select owner_id into v_owner from public.companies where id = v_company;

  if exists (select 1 from public.customers
              where company_id = v_company and email = 'jennifer.walsh@example.com') then
    raise exception 'The demo data is already in this company. Run seed/reset_company_data.sql first.';
  end if;

  perform setseed(0.2025);

  -- Name, address, terms and Austin sales tax. Logo, colors and fonts stay.
  update public.companies set
    trade_name            = 'Rivera Home Services',
    legal_name            = 'Rivera Home Services LLC',
    ein                   = '82-4417390',
    address               = '4512 Burnet Rd, Suite 110, Austin, TX 78756',
    postal_address        = jsonb_build_object(
                              'street', '4512 Burnet Rd', 'apartment_suite', 'Suite 110',
                              'city', 'Austin', 'state', 'TX', 'postal_code', '78756',
                              'country', 'United States'),
    phone                 = '(512) 555-0148',
    email                 = 'office@riverahomeservices.example',
    sales_tax_permit      = '3-20847-6153-9',
    default_payment_terms = 'net15',
    payment_instructions  = 'Zelle: (512) 555-0148 · Checks payable to Rivera Home Services LLC · Cards accepted on site.',
    late_fee_percent      = 1.5,
    estimate_valid_days   = 30,
    notes_default         = 'Thank you for choosing Rivera Home Services!',
    terms_default         = 'Payment is due by the due date shown above. All labor is guaranteed for 12 months.',
    localization          = localization || jsonb_build_object('time_zone', 'America/Chicago'),
    taxes                 = jsonb_build_object(
      'rates', jsonb_build_array(jsonb_build_object(
        'id', 'tx-austin', 'name', 'Austin, TX', 'percent', 8.25, 'state', 'TX',
        'components', jsonb_build_array(
          jsonb_build_object('name', 'Texas state', 'percent', 6.25),
          jsonb_build_object('name', 'City of Austin', 'percent', 1.00),
          jsonb_build_object('name', 'Capital Metro (transit)', 'percent', 1.00)))),
      'default_rate', 'tx-austin',
      'shipping_taxable', false,
      'nexus_states', jsonb_build_array('TX'))
  where id = v_company;

  -- Free plan: 5 documents a month. The counter is reset before each
  -- document and restored at the end, so the demo does not use your quota.
  v_period := public.plan_usage_period(v_company);
  select documents_created into v_usage_before
    from public.plan_usage where owner_id = v_owner and period = v_period;

  -- Categories ----------------------------------------------------------
  insert into public.product_categories (company_id, name, description) values
    (v_company, 'Plumbing',           'Water heaters, faucets and leaks'),
    (v_company, 'Electrical',         'Outlets, fans and fixtures'),
    (v_company, 'Painting & Drywall', 'Interior paint, patches and texture'),
    (v_company, 'Carpentry',          'Doors, trim and framing'),
    (v_company, 'HVAC',               'Tune-ups and filters'),
    (v_company, 'General Repairs',    'Service calls and handyman work')
  on conflict do nothing;

  insert into public.income_categories (company_id, name, description) values
    (v_company, 'Invoice payments', 'Payments received for invoices'),
    (v_company, 'Other income',     'Rebates, scrap metal and referrals')
  on conflict do nothing;
  select id into v_cat_pay from public.income_categories
   where company_id = v_company and lower(name) = 'invoice payments';
  select id into v_cat_other from public.income_categories
   where company_id = v_company and lower(name) = 'other income';

  insert into public.expense_categories (company_id, name, description, schedule_c_line) values
    (v_company, 'Advertising',              'Online ads and yard signs',        '8'),
    (v_company, 'Car and truck expenses',   'Fuel, service and tires',          '9'),
    (v_company, 'Contract labor',           'Subcontractors (1099-NEC)',        '11'),
    (v_company, 'Insurance',                'General liability and auto',       '15'),
    (v_company, 'Equipment rental',         'Tools and equipment rented by day','20a'),
    (v_company, 'Office & software',        'Software and subscriptions',       '18'),
    (v_company, 'Materials & supplies',     'Materials bought for jobs',        '22'),
    (v_company, 'Taxes & licenses',         'Registrations and permits',        '23'),
    (v_company, 'Meals',                    'Business meals (50%)',             '24b'),
    (v_company, 'Utilities & phone',        'Phone and internet',               '25')
  on conflict do nothing;

  -- Vendors -------------------------------------------------------------
  select coalesce(max(substring(number from '^V-(\d+)$')::int), 0) into v_base
    from public.vendors where company_id = v_company;
  insert into public.vendors
    (company_id, number, name, company, contact, phone, email, address,
     mailing_address, entity_type, is_1099_eligible, w9_on_file, notes, created_at)
  select v_company,
         'V-' || lpad((v_base + row_number() over (order by key))::text, 4, '0'),
         name, company, contact, phone, email,
         concat_ws(', ', nullif(street, ''), nullif(city, ''), nullif('TX ' || zip, 'TX ')),
         jsonb_build_object('street', street, 'apartment_suite', '', 'city', city,
                            'state', case when city = '' then '' else 'TX' end,
                            'postal_code', zip, 'country', 'United States'),
         entity, is_1099, w9, notes, timestamptz '2025-11-20 15:00+00'
    from pg_temp.seed_vendors;
  update pg_temp.seed_vendors s set id = v.id
    from public.vendors v
   where v.company_id = v_company and v.name = s.name;

  -- Materials -----------------------------------------------------------
  insert into public.materials
    (company_id, name, description, type, unit, unit_cost, available_stock, vendor_id, vendor, sku, created_at)
  select v_company, m.name, m.description, m.type, m.unit, m.cost, m.stock,
         v.id, v.company, m.sku, timestamptz '2025-11-21 15:00+00'
    from pg_temp.seed_materials m
    join pg_temp.seed_vendors v on v.key = m.vendor_key;
  update pg_temp.seed_materials s set id = m.id
    from public.materials m
   where m.company_id = v_company and m.sku = s.sku;

  -- Products and their bills of materials -------------------------------
  insert into public.products
    (company_id, type, name, description, base_price, cost, category_id, unit, sku, taxable, created_at)
  select v_company, p.type, p.name, p.description, p.price,
         coalesce((select round(sum(c.qty * m.cost), 2)
                     from pg_temp.seed_components c
                     join pg_temp.seed_materials m on m.sku = c.material_sku
                    where c.product_sku = p.sku), 0),
         (select id from public.product_categories pc
           where pc.company_id = v_company and lower(pc.name) = lower(p.category)),
         p.unit, p.sku, p.taxable, timestamptz '2025-11-22 15:00+00'
    from pg_temp.seed_products p
  on conflict do nothing;

  insert into public.product_components
    (company_id, product_id, type, material_id, quantity, consumption_unit, unit_cost, sort_order)
  select v_company, p.id, 'material', m.id, c.qty, m.unit, m.cost, c.ord
    from pg_temp.seed_components c
    join pg_temp.seed_materials m on m.sku = c.material_sku
    join public.products p on p.company_id = v_company and p.sku = c.product_sku;

  -- Customers -----------------------------------------------------------
  select coalesce(max(substring(number from '^C-(\d+)$')::int), 0) into v_base
    from public.customers where company_id = v_company;
  insert into public.customers
    (company_id, number, name, company, contact, phone, email, address,
     billing_address, shipping_address, payment_terms, tax_exempt,
     exemption_reason, exemption_certificate, notes, created_at)
  select v_company,
         'C-' || lpad((v_base + key)::text, 4, '0'),
         name, company, contact, phone, email,
         street || ', ' || city || ', TX ' || zip,
         jsonb_build_object('street', street, 'apartment_suite', '', 'city', city,
                            'state', 'TX', 'postal_code', zip, 'country', 'United States'),
         jsonb_build_object('street', street, 'apartment_suite', '', 'city', city,
                            'state', 'TX', 'postal_code', zip, 'country', 'United States'),
         terms, exempt, reason, cert, notes,
         timestamptz '2025-11-25 15:00+00' + (key || ' days')::interval
    from pg_temp.seed_customers;
  update pg_temp.seed_customers s set id = c.id
    from public.customers c
   where c.company_id = v_company and c.email = s.email;

  -- Plan the documents month by month -----------------------------------
  v_month := v_start;
  while v_month <= v_today loop
    v_month_end := least((v_month + interval '1 month')::date - 1, v_today);

    -- Estimates: busier in spring and summer.
    v_count := (array[6, 7, 9, 10, 11, 12, 13, 12, 11, 12, 11, 7])[extract(month from v_month)::int];
    if v_month_end < (v_month + interval '1 month')::date - 1 then
      v_count := greatest(2, ceil(v_count * (v_month_end - v_month + 1) / 30.0)::int + 1);
    end if;

    for v_i in 1..v_count loop
      v_day := v_month + floor(random() * (v_month_end - v_month + 1))::int;
      select * into v_cust from pg_temp.seed_customers order by random() limit 1;
      select * into v_job from pg_temp.seed_jobs
       where not biz_only or v_cust.biz
       order by random() * case when extract(month from v_day)::int = any(peak) then 3 else 1 end desc
       limit 1;

      v_age := v_today - v_day;
      v_r := random();
      if v_age > 21 then
        v_outcome := case when v_r < 0.62 then 'converted'
                          when v_r < 0.80 then 'declined'
                          when v_r < 0.92 then 'expired'
                          when v_age < 60 then 'accepted'
                          else 'expired' end;
      elsif v_age >= 7 then
        v_outcome := case when v_r < 0.45 then 'converted'
                          when v_r < 0.60 then 'accepted'
                          when v_r < 0.70 then 'declined'
                          when v_r < 0.85 then 'viewed'
                          else 'sent' end;
      else
        v_outcome := case when v_r < 0.25 then 'draft'
                          when v_r < 0.55 then 'sent'
                          when v_r < 0.75 then 'viewed'
                          when v_r < 0.90 then 'accepted'
                          else 'converted' end;
      end if;

      insert into pg_temp.seed_plan (kind, issue, customer_key, job, n, outcome)
      values ('estimate', v_day, v_cust.key, v_job.id,
              1 + floor(random() * v_job.nmax)::int, v_outcome)
      returning seq into v_seq;

      if v_outcome = 'converted' then
        insert into pg_temp.seed_plan (kind, issue, customer_key, job, est_seq)
        values ('invoice', least(v_day + 2 + floor(random() * 9)::int, v_today),
                v_cust.key, v_job.id, v_seq);
      end if;
    end loop;

    -- Quick jobs billed directly (no estimate).
    v_count := 3 + floor(random() * 3)::int;
    if v_month_end < (v_month + interval '1 month')::date - 1 then
      v_count := 2;
    end if;
    for v_i in 1..v_count loop
      v_day := v_month + floor(random() * (v_month_end - v_month + 1))::int;
      select * into v_cust from pg_temp.seed_customers where not biz or random() < 0.5
       order by random() limit 1;
      select * into v_job from pg_temp.seed_jobs where direct
       order by random() * case when extract(month from v_day)::int = any(peak) then 3 else 1 end desc
       limit 1;
      insert into pg_temp.seed_plan (kind, issue, customer_key, job, n)
      values ('invoice', v_day, v_cust.key, v_job.id, 1 + floor(random() * v_job.nmax)::int);
    end loop;

    v_month := (v_month + interval '1 month')::date;
  end loop;

  -- Create the documents in date order (so numbers follow the dates) ------
  for r in
    select p.*, c.id as customer_id, c.terms, c.exempt, c.biz, j.name as job_name
      from pg_temp.seed_plan p
      join pg_temp.seed_customers c on c.key = p.customer_key
      join pg_temp.seed_jobs j on j.id = p.job
     order by p.issue, p.seq
  loop
    update public.plan_usage set documents_created = 0
     where owner_id = v_owner and period = v_period;

    v_discount_type := 'amount';
    v_discount := 0;
    if random() < 0.12 then
      if random() < 0.5 then
        v_discount_type := 'percent'; v_discount := 10;
      else
        v_discount := 50;
      end if;
    end if;

    if r.kind = 'estimate' then
      insert into public.documents
        (company_id, kind, customer_id, issue_date, due_date, payment_terms, po_number,
         discount_type, discount_value, tax_rate_id, tax_rate_name, tax_percent, tax_exempt,
         notes, terms, private_notes, created_at)
      values
        (v_company, 'estimate', r.customer_id, r.issue, r.issue + 30, r.terms,
         case when r.biz and random() < 0.5 then 'PO-' || (4000 + floor(random() * 5000))::int else '' end,
         v_discount_type, v_discount, 'tx-austin', 'Austin, TX', 8.25, r.exempt,
         'Thank you for choosing Rivera Home Services! This estimate is valid for 30 days.',
         'A 50% deposit may be requested for jobs over $1,500. All labor is guaranteed for 12 months.',
         r.job_name, r.issue + time '14:00')
      returning id into v_doc;
      perform pg_temp.seed_add_lines(v_company, v_doc, r.job, r.n);

      if r.outcome <> 'draft' then
        update public.documents
           set status = case r.outcome when 'converted' then 'accepted' else r.outcome end,
               sent_at = r.issue + time '15:00'
         where id = v_doc;
      end if;
      update pg_temp.seed_plan set doc_id = v_doc where seq = r.seq;
      continue;
    end if;

    -- Invoice ---------------------------------------------------------------
    if r.est_seq is not null then
      select doc_id into v_est from pg_temp.seed_plan where seq = r.est_seq;
      insert into public.documents
        (company_id, kind, customer_id, issue_date, payment_terms, po_number,
         discount_type, discount_value, tax_rate_id, tax_rate_name, tax_percent, tax_exempt,
         notes, terms, private_notes, source_document_id, created_at)
      select company_id, 'invoice', customer_id, r.issue, r.terms, po_number,
             discount_type, discount_value, tax_rate_id, tax_rate_name, tax_percent, tax_exempt,
             'Thank you for choosing Rivera Home Services!',
             'Payment is due by the due date shown above. All labor is guaranteed for 12 months.',
             private_notes, v_est, r.issue + time '14:30'
        from public.documents where id = v_est
      returning id into v_doc;
      insert into public.document_lines
        (company_id, document_id, product_id, concept, description, unit_price, unit,
         discount, quantity, taxable, sort_order)
      select company_id, v_doc, product_id, concept, description, unit_price, unit,
             discount, quantity, taxable, sort_order
        from public.document_lines where document_id = v_est;
      update public.documents
         set status = 'converted', converted_document_id = v_doc
       where id = v_est;
    else
      insert into public.documents
        (company_id, kind, customer_id, issue_date, payment_terms, po_number,
         discount_type, discount_value, tax_rate_id, tax_rate_name, tax_percent, tax_exempt,
         notes, terms, private_notes, created_at)
      values
        (v_company, 'invoice', r.customer_id, r.issue, r.terms,
         case when r.biz and random() < 0.5 then 'PO-' || (4000 + floor(random() * 5000))::int else '' end,
         v_discount_type, v_discount, 'tx-austin', 'Austin, TX', 8.25, r.exempt,
         'Thank you for choosing Rivera Home Services!',
         'Payment is due by the due date shown above. All labor is guaranteed for 12 months.',
         r.job_name, r.issue + time '17:00')
      returning id into v_doc;
      perform pg_temp.seed_add_lines(v_company, v_doc, r.job, r.n);
    end if;
    update pg_temp.seed_plan set doc_id = v_doc where seq = r.seq;

    -- A few recent invoices stay as drafts.
    if v_today - r.issue <= 3 and random() < 0.35 then
      continue;
    end if;

    update public.documents
       set status = case when random() < 0.5 then 'viewed' else 'sent' end,
           sent_at = r.issue + time '17:30'
     where id = v_doc;

    select total, due_date into v_total, v_due from public.documents where id = v_doc;
    v_r := random();

    if v_due < v_today then
      if v_r < 0.04 then
        update public.documents
           set status = 'voided',
               voided_at = least(r.issue + 3, v_today) + time '16:00',
               void_reason = case when random() < 0.5
                                  then 'Customer cancelled the job'
                                  else 'Issued by mistake — re-issued with corrected scope' end
         where id = v_doc;
      elsif v_r < 0.87 then
        v_pay := least(r.issue + floor(random() * (greatest(v_due - r.issue, 0) + 10))::int, v_today);
        if v_total > 1200 and random() < 0.35 then
          v_first := round(v_total * 0.5, 2);
          perform pg_temp.seed_pay(v_company, v_doc, v_first, r.issue, v_cat_pay);
          perform pg_temp.seed_pay(v_company, v_doc, v_total - v_first, greatest(v_pay, r.issue + 1), v_cat_pay);
        else
          perform pg_temp.seed_pay(v_company, v_doc, v_total, v_pay, v_cat_pay);
        end if;
      elsif v_r < 0.94 then
        perform pg_temp.seed_pay(v_company, v_doc, round(v_total * (0.3 + random() * 0.4)::numeric, 2),
                                 least(r.issue + floor(random() * 15)::int, v_today), v_cat_pay);
      end if;
      -- else: unpaid and overdue.
    else
      if v_r < 0.35 then
        perform pg_temp.seed_pay(v_company, v_doc, v_total,
                                 r.issue + floor(random() * (v_today - r.issue + 1))::int, v_cat_pay);
      elsif v_r < 0.50 then
        perform pg_temp.seed_pay(v_company, v_doc, round(v_total * (0.3 + random() * 0.4)::numeric, 2),
                                 r.issue + floor(random() * (v_today - r.issue + 1))::int, v_cat_pay);
      end if;
    end if;
  end loop;

  -- Other income ----------------------------------------------------------
  v_month := v_start;
  while v_month <= v_today loop
    v_day := least(v_month + 10 + floor(random() * 15)::int, v_today);
    if random() < 0.55 then
      insert into public.incomes
        (company_id, title, income_category_id, amount, payment_method, date, notes, icon_key, created_at)
      values (v_company, 'Scrap metal recycling', v_cat_other,
              round((35 + random() * 105)::numeric, 2), 'cash', v_day,
              'Old water heaters and copper', 'attach_money', v_day + time '18:00');
    end if;
    if extract(month from v_month) in (3, 9) then
      insert into public.incomes
        (company_id, title, income_category_id, amount, payment_method, date, reference, notes, icon_key, created_at)
      values (v_company, 'Manufacturer rebate — water heaters', v_cat_other,
              round((90 + random() * 80)::numeric, 2), 'check', v_day,
              'Check #' || (5000 + floor(random() * 4000))::int,
              'Pro installer rebate program', 'redeem', v_day + time '18:00');
    end if;
    if v_month = date '2026-04-01' then
      insert into public.incomes
        (company_id, title, income_category_id, customer_id, amount, payment_method, date, notes, icon_key, created_at)
      values (v_company, 'Referral bonus', v_cat_other,
              (select id from pg_temp.seed_customers where key = 9),
              200, 'zelle', v_day, 'Referral to a new property owner', 'savings', v_day + time '18:00');
    end if;
    v_month := (v_month + interval '1 month')::date;
  end loop;

  -- Expenses --------------------------------------------------------------
  v_month := v_start;
  while v_month <= v_today loop
    perform pg_temp.seed_expense(v_company, v_today, v_month + 4, 'General liability & auto insurance',
      'Insurance', 'sf', null, 289.00, 'ach', 'shield', 'Policy 87-BK-2291', 'Monthly premium');
    perform pg_temp.seed_expense(v_company, v_today, v_month + 11, 'Business phones & hotspot',
      'Utilities & phone', 'att', null, 138 + random() * 14, 'card', 'smartphone', '', '2 lines + hotspot');
    perform pg_temp.seed_expense(v_company, v_today, v_month + 2, 'Google Workspace',
      'Office & software', null, 'Google', 14.40, 'card', 'cloud', '', '2 users');
    perform pg_temp.seed_expense(v_company, v_today, v_month, 'Google Local Services ads',
      'Advertising', null, 'Google Ads',
      case when extract(month from v_month) between 3 and 8 then 260 else 160 end + random() * 90,
      'card', 'campaign', '', 'Pay-per-lead');

    for v_i in 0..3 loop
      perform pg_temp.seed_expense(v_company, v_today, v_month + 2 + v_i * 7 + floor(random() * 3)::int,
        'Fuel — work truck', 'Car and truck expenses', null,
        (array['Shell', 'Buc-ee''s', 'H-E-B Fuel', 'Exxon'])[1 + floor(random() * 4)::int],
        55 + random() * 40, 'card', 'local_gas_station', '', '');
    end loop;

    v_count := 4 + floor(random() * 4)::int;
    if extract(month from v_month) between 4 and 9 then
      v_count := v_count + 2;
    end if;
    for v_i in 1..v_count loop
      v_vendor := (array['hd', 'hd', 'lowes', 'lowes', 'ferg', 'sw', 'graybar'])[1 + floor(random() * 7)::int];
      perform pg_temp.seed_expense(v_company, v_today, v_month + floor(random() * 28)::int,
        'Job materials', 'Materials & supplies', v_vendor, null,
        120 + random() * 780, case when v_vendor = 'ferg' then 'ach' else 'card' end,
        'construction', 'Receipt #' || (100000 + floor(random() * 899999))::int, 'Materials for scheduled jobs');
    end loop;

    if random() < 0.5 then
      perform pg_temp.seed_expense(v_company, v_today, v_month + 5 + floor(random() * 20)::int,
        'Equipment rental', 'Equipment rental', 'sunbelt', null, 95 + random() * 185, 'card', 'build',
        'Contract #' || (700000 + floor(random() * 99999))::int,
        (array['Drywall lift, 1 day', 'Scissor lift, 1 day', 'Pressure washer, 1 day', 'Drain auger, 1 day'])[1 + floor(random() * 4)::int]);
    end if;

    if extract(month from v_month)::int % 2 = 0 then
      v_check := v_check + 1;
      perform pg_temp.seed_expense(v_company, v_today, v_month + 14 + floor(random() * 10)::int,
        'Electrical subcontract', 'Contract labor', 'marcus', null, 450 + random() * 850, 'check',
        'engineering', 'Check #' || v_check, 'Panel and circuit work');
    end if;

    if extract(month from v_month) in (3, 7, 11) then
      perform pg_temp.seed_expense(v_company, v_today, v_month + 8 + floor(random() * 10)::int,
        'Truck service', 'Car and truck expenses', null, 'Firestone Complete Auto Care',
        89 + random() * 370, 'card', 'directions_car', '', 'Oil change, rotation, inspection');
    end if;

    if random() < 0.6 then
      perform pg_temp.seed_expense(v_company, v_today, v_month + floor(random() * 27)::int,
        'Lunch meeting with client', 'Meals', null,
        (array['Torchy''s Tacos', 'Chuy''s', 'Salt Lick BBQ', 'Kerbey Lane Cafe'])[1 + floor(random() * 4)::int],
        18 + random() * 47, 'card', 'restaurant', '', 'Walkthrough of upcoming job');
    end if;

    if extract(month from v_month) = 2 then
      perform pg_temp.seed_expense(v_company, v_today, v_month + 9, 'Truck registration renewal',
        'Taxes & licenses', null, 'Texas DMV', 75.75, 'card', 'description', '', 'Annual registration');
    end if;
    if extract(month from v_month) = 5 then
      perform pg_temp.seed_expense(v_company, v_today, v_month + 6, 'Yard signs & door hangers',
        'Advertising', null, 'Vistaprint', 186.40, 'card', 'campaign', '', 'Spring campaign');
    end if;

    v_month := (v_month + interval '1 month')::date;
  end loop;

  -- Reminders -------------------------------------------------------------
  -- Collect the most overdue invoices.
  insert into public.reminders
    (company_id, name, description, date, icon_key, customer_id, customer_name, document_id)
  select v_company, 'Collect ' || d.number,
         'Overdue since ' || to_char(d.due_date, 'Mon DD') || '. Balance $' ||
           to_char(d.balance_due, 'FM999,990.00') || '. Call and resend the invoice.',
         (v_today + (row_number() over (order by d.due_date))::int) + time '15:00',
         'payments', d.customer_id, c.name, d.id
    from public.documents d
    join public.customers c on c.id = d.customer_id
   where d.company_id = v_company and d.kind = 'invoice'
     and d.status in ('sent', 'viewed', 'partiallyPaid') and d.due_date < v_today
   order by d.due_date
   limit 3;

  -- Follow up on open estimates.
  insert into public.reminders
    (company_id, name, description, date, icon_key, customer_id, customer_name, document_id)
  select v_company, 'Follow up on ' || d.number,
         'Ask if they have questions about the ' || lower(d.private_notes) || ' estimate.',
         (v_today + 1 + (row_number() over (order by d.issue_date desc))::int) + time '16:00',
         'campaign', d.customer_id, c.name, d.id
    from public.documents d
    join public.customers c on c.id = d.customer_id
   where d.company_id = v_company and d.kind = 'estimate' and d.status in ('sent', 'viewed')
   order by d.issue_date desc
   limit 3;

  insert into public.reminders
    (company_id, name, description, date, recurring, recurrence, recurrence_start_date, days_week, icon_key)
  values
    (v_company, 'Order materials for the week', 'Check upcoming jobs and place the Home Depot Pro order.',
     (v_today + ((8 - extract(isodow from v_today)::int) % 7)) + time '13:00',
     true, 'everyWeek', timestamptz '2025-12-01 13:00+00', '{1}', 'shopping_cart'),
    (v_company, 'Quarterly estimated taxes (Form 1040-ES)', 'Pay federal estimated tax for the quarter.',
     timestamptz '2027-01-15 15:00+00', true, 'everyThreeMonths', timestamptz '2026-01-15 15:00+00', '{}', 'account_balance'),
    (v_company, 'Renew liability & auto insurance', 'Policy 87-BK-2291 renews. Compare quotes first.',
     timestamptz '2027-01-05 15:00+00', true, 'everyYear', timestamptz '2026-01-05 15:00+00', '{}', 'shield'),
    (v_company, 'Truck oil change', 'Due at 48,000 miles.',
     timestamptz '2026-12-18 15:00+00', false, 'none', null, '{}', 'directions_car'),
    (v_company, 'Year-end review with CPA', 'Bring the profit & loss and expense reports.',
     timestamptz '2026-12-28 16:00+00', false, 'none', null, '{}', 'insights'),
    (v_company, 'Send 1099-NEC to Marcus Lopez', 'Contract labor paid in 2026. Deadline Jan 31.',
     timestamptz '2027-01-20 15:00+00', false, 'none', null, '{}', 'description');

  -- Restore the Free-plan counter --------------------------------------------
  if v_usage_before is null then
    delete from public.plan_usage where owner_id = v_owner and period = v_period;
  else
    update public.plan_usage set documents_created = v_usage_before
     where owner_id = v_owner and period = v_period;
  end if;

  raise notice 'Rivera Home Services loaded: % estimates, % invoices, % payments, % expenses.',
    (select count(*) from public.documents where company_id = v_company and kind = 'estimate'),
    (select count(*) from public.documents where company_id = v_company and kind = 'invoice'),
    (select count(*) from public.incomes where company_id = v_company and document_id is not null),
    (select count(*) from public.expenses where company_id = v_company);
end;
$seed$;

drop table if exists pg_temp.seed_vendors, pg_temp.seed_materials,
  pg_temp.seed_products, pg_temp.seed_components, pg_temp.seed_customers,
  pg_temp.seed_jobs, pg_temp.seed_job_lines, pg_temp.seed_plan;
