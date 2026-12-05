-- InvoiceVelo: allow deleting issued invoices.
-- Run once in Supabase → SQL Editor (already included in schema.sql).

-- Direct deletes still refuse issued invoices; the app deletes through
-- delete_document(), which removes the invoice, its lines and its payments
-- in one transaction.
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
