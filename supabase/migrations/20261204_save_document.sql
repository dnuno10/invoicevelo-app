-- InvoiceVelo: save estimates/invoices with their lines in one transaction.
-- Run once in Supabase → SQL Editor (already included in schema.sql).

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

revoke execute on function public.save_document(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.save_document(uuid, jsonb, jsonb) to authenticated;
