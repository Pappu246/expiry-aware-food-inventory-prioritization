-- FreshTrack public inventory schema snapshot, captured read-only on 2026-12-18.
--
-- SNAPSHOT / TEST FIXTURE ONLY. This is NOT a production migration and MUST NOT
-- be applied to the linked production project. It captures the observed public
-- FreshTrack objects, not the Supabase-managed auth schema, roles, extensions,
-- network settings, database data, or platform default ACLs. Existing tracked
-- migrations are historical deltas and are not a complete clean-install chain.
-- The PGlite tests bootstrap minimal auth.users/auth.uid and API roles separately.
--
-- Provenance: pg_catalog / information_schema metadata and pg_get_functiondef
-- read-only queries on project lnpkoldlxcjypfgnqzix. No row data was exported.

CREATE TABLE public.freshtrack_batches (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  batch_code text NOT NULL,
  item_name text NOT NULL,
  category text DEFAULT 'Uncategorized'::text NOT NULL,
  quantity numeric(15,3) NOT NULL,
  unit text DEFAULT 'units'::text NOT NULL,
  received_date date NOT NULL,
  expiry_date date NOT NULL,
  supplier text DEFAULT ''::text NOT NULL,
  cost_per_unit numeric(15,3) DEFAULT 0 NOT NULL,
  notes text DEFAULT ''::text NOT NULL,
  archived boolean DEFAULT false NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT freshtrack_batches_pkey PRIMARY KEY (id),
  CONSTRAINT freshtrack_batches_batch_code_check CHECK (length(btrim(batch_code)) BETWEEN 1 AND 60),
  CONSTRAINT freshtrack_batches_category_check CHECK (length(category) <= 80),
  CONSTRAINT freshtrack_batches_cost_per_unit_check CHECK (cost_per_unit >= 0 AND cost_per_unit <= 1000000000),
  CONSTRAINT freshtrack_batches_item_name_check CHECK (length(btrim(item_name)) BETWEEN 1 AND 120),
  CONSTRAINT freshtrack_batches_notes_check CHECK (length(notes) <= 500),
  CONSTRAINT freshtrack_batches_quantity_check CHECK (quantity >= 0 AND quantity <= 1000000000),
  CONSTRAINT freshtrack_batches_supplier_check CHECK (length(supplier) <= 120),
  CONSTRAINT freshtrack_batches_unit_check CHECK (length(btrim(unit)) BETWEEN 1 AND 24),
  CONSTRAINT freshtrack_batches_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT freshtrack_expiry_after_receipt CHECK (expiry_date >= received_date)
);

CREATE TABLE public.freshtrack_movements (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  batch_id uuid,
  date date DEFAULT CURRENT_DATE NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  batch_code text NOT NULL,
  item_name text NOT NULL,
  unit text NOT NULL,
  type text NOT NULL,
  quantity numeric(15,3) NOT NULL,
  policy text DEFAULT ''::text NOT NULL,
  reference text DEFAULT ''::text NOT NULL,
  notes text DEFAULT ''::text NOT NULL,
  CONSTRAINT freshtrack_movements_pkey PRIMARY KEY (id),
  CONSTRAINT freshtrack_movements_batch_code_check CHECK (length(btrim(batch_code)) BETWEEN 1 AND 60),
  CONSTRAINT freshtrack_movements_batch_id_fkey FOREIGN KEY (batch_id) REFERENCES public.freshtrack_batches(id) ON DELETE SET NULL,
  CONSTRAINT freshtrack_movements_item_name_check CHECK (length(btrim(item_name)) BETWEEN 1 AND 120),
  CONSTRAINT freshtrack_movements_notes_check CHECK (length(notes) <= 500),
  CONSTRAINT freshtrack_movements_policy_check CHECK (policy IN ('', 'FEFO', 'FIFO')),
  CONSTRAINT freshtrack_movements_quantity_check CHECK (quantity >= 0.001 AND quantity <= 1000000000),
  CONSTRAINT freshtrack_movements_reference_check CHECK (length(reference) <= 80),
  CONSTRAINT freshtrack_movements_type_check CHECK (type IN ('RECEIVE', 'ISSUE', 'ADJUSTMENT_ADD', 'ADJUSTMENT_REMOVE', 'EXPIRED_WRITE_OFF')),
  CONSTRAINT freshtrack_movements_unit_check CHECK (length(btrim(unit)) BETWEEN 1 AND 24),
  CONSTRAINT freshtrack_movements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE TABLE public.freshtrack_settings (
  user_id uuid NOT NULL,
  alert_days integer DEFAULT 7 NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT freshtrack_settings_pkey PRIMARY KEY (user_id),
  CONSTRAINT freshtrack_settings_alert_days_check CHECK (alert_days BETWEEN 1 AND 90),
  CONSTRAINT freshtrack_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE TABLE public.freshtrack_backup_snapshots (
  user_id uuid NOT NULL,
  snapshot jsonb NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT freshtrack_backup_snapshots_pkey PRIMARY KEY (user_id),
  CONSTRAINT freshtrack_backup_snapshots_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX freshtrack_active_batch_code_per_user
  ON public.freshtrack_batches USING btree (user_id, lower(btrim(batch_code)))
  WHERE archived = false;
CREATE INDEX freshtrack_batches_user_expiry_idx
  ON public.freshtrack_batches USING btree (user_id, expiry_date, received_date);
CREATE INDEX freshtrack_batches_user_item_idx
  ON public.freshtrack_batches USING btree (user_id, lower(item_name));
CREATE INDEX freshtrack_movements_batch_id_idx
  ON public.freshtrack_movements USING btree (batch_id);
CREATE INDEX freshtrack_movements_user_batch_idx
  ON public.freshtrack_movements USING btree (user_id, batch_id);
CREATE INDEX freshtrack_movements_user_created_idx
  ON public.freshtrack_movements USING btree (user_id, created_at DESC);

ALTER TABLE public.freshtrack_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.freshtrack_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.freshtrack_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.freshtrack_backup_snapshots ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can read their own batches"
  ON public.freshtrack_batches FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = user_id);
CREATE POLICY "Users can read their own movements"
  ON public.freshtrack_movements FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = user_id);
CREATE POLICY "Users can read their own settings"
  ON public.freshtrack_settings FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = user_id);
CREATE POLICY "Users can read their own backup snapshot"
  ON public.freshtrack_backup_snapshots FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = user_id);

CREATE OR REPLACE FUNCTION public.freshtrack_set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

CREATE TRIGGER freshtrack_batches_updated_at
  BEFORE UPDATE ON public.freshtrack_batches
  FOR EACH ROW EXECUTE FUNCTION public.freshtrack_set_updated_at();
CREATE TRIGGER freshtrack_settings_updated_at
  BEFORE UPDATE ON public.freshtrack_settings
  FOR EACH ROW EXECUTE FUNCTION public.freshtrack_set_updated_at();

CREATE OR REPLACE FUNCTION public.freshtrack_preserve_snapshot()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_snapshot jsonb;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required.' USING ERRCODE = '28000';
  END IF;

  SELECT jsonb_build_object(
    'version', 1,
    'backupFormat', 'freshtrack-backup-v1',
    'exportedAt', now(),
    'createdAt', coalesce(
      (SELECT min(b.created_at) FROM public.freshtrack_batches AS b WHERE b.user_id = v_user_id),
      now()
    ),
    'settings', jsonb_build_object(
      'alertDays', coalesce(
        (SELECT s.alert_days FROM public.freshtrack_settings AS s WHERE s.user_id = v_user_id),
        7
      )
    ),
    'batches', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', b.id::text,
        'batchCode', b.batch_code,
        'itemName', b.item_name,
        'category', b.category,
        'quantity', b.quantity,
        'unit', b.unit,
        'receivedDate', b.received_date::text,
        'expiryDate', b.expiry_date::text,
        'supplier', b.supplier,
        'costPerUnit', b.cost_per_unit,
        'notes', b.notes,
        'archived', b.archived,
        'createdAt', b.created_at,
        'updatedAt', b.updated_at
      ) ORDER BY b.created_at)
      FROM public.freshtrack_batches AS b WHERE b.user_id = v_user_id
    ), '[]'::jsonb),
    'movements', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', m.id::text,
        'date', m.date::text,
        'createdAt', m.created_at,
        'batchId', m.batch_id::text,
        'batchCode', m.batch_code,
        'itemName', m.item_name,
        'unit', m.unit,
        'type', m.type,
        'quantity', m.quantity,
        'policy', m.policy,
        'reference', m.reference,
        'notes', m.notes
      ) ORDER BY m.created_at DESC)
      FROM public.freshtrack_movements AS m WHERE m.user_id = v_user_id
    ), '[]'::jsonb)
  ) INTO v_snapshot;

  INSERT INTO public.freshtrack_backup_snapshots (user_id, snapshot, created_at)
  VALUES (v_user_id, v_snapshot, now())
  ON CONFLICT (user_id)
  DO UPDATE SET snapshot = EXCLUDED.snapshot, created_at = EXCLUDED.created_at;
END;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_receive_batch(p_batch jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_batch public.freshtrack_batches%rowtype;
  v_quantity numeric(15,3);
  v_cost numeric(15,3);
  v_today date := (timezone('Asia/Kolkata',now()))::date;
  v_received date;
  v_expiry date;
begin
  if v_user_id is null then raise exception 'Authentication is required.' using errcode='28000'; end if;
  v_quantity := (p_batch->>'quantity')::numeric;
  v_cost := coalesce(nullif(p_batch->>'costPerUnit','')::numeric,0);
  v_received := (p_batch->>'receivedDate')::date;
  v_expiry := (p_batch->>'expiryDate')::date;
  if coalesce(trim(p_batch->>'batchCode'),'')='' or length(trim(p_batch->>'batchCode'))>60
    or coalesce(trim(p_batch->>'itemName'),'')='' or length(trim(p_batch->>'itemName'))>120
    or coalesce(trim(p_batch->>'unit'),'')='' or length(trim(p_batch->>'unit'))>24
    or v_quantity is null or v_quantity < 0.001 or v_quantity > 1000000000
    or v_cost is null or v_cost < 0 or v_cost > 1000000000
    or v_received is null or v_expiry is null
    or v_received > v_today
    or v_expiry < v_received or v_expiry < v_today then
    raise exception 'Batch details are invalid or the batch is already expired.' using errcode='22023';
  end if;
  perform public.freshtrack_preserve_snapshot();
  insert into public.freshtrack_batches(user_id,batch_code,item_name,category,quantity,unit,received_date,expiry_date,supplier,cost_per_unit,notes,archived)
  values(v_user_id,trim(p_batch->>'batchCode'),trim(p_batch->>'itemName'),
    coalesce(nullif(left(p_batch->>'category',80),''),'Uncategorized'),v_quantity,trim(p_batch->>'unit'),
    v_received,v_expiry,left(coalesce(p_batch->>'supplier',''),120),v_cost,left(coalesce(p_batch->>'notes',''),500),false)
  returning * into v_batch;
  insert into public.freshtrack_movements(user_id,batch_id,date,batch_code,item_name,unit,type,quantity,notes)
  values(v_user_id,v_batch.id,v_today,v_batch.batch_code,v_batch.item_name,v_batch.unit,'RECEIVE',v_quantity,'Initial stock entry');
  return to_jsonb(v_batch);
end;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_issue_stock(
  p_item_name text,
  p_unit text,
  p_quantity numeric,
  p_policy text,
  p_issue_date date,
  p_reference text DEFAULT ''::text,
  p_notes text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_batch public.freshtrack_batches%rowtype;
  v_remaining numeric(15,3);
  v_take numeric(15,3);
  v_fulfilled numeric(15,3) := 0;
  v_allocations jsonb := '[]'::jsonb;
begin
  if v_user_id is null then raise exception 'Authentication is required.' using errcode='28000'; end if;
  if coalesce(trim(p_item_name),'')='' or coalesce(trim(p_unit),'')=''
    or p_quantity is null or p_quantity < 0.001 or p_quantity>1000000000
    or p_policy is null or upper(p_policy) not in ('FEFO','FIFO')
    or p_issue_date is null or p_issue_date > (timezone('Asia/Kolkata',now()))::date then
    raise exception 'Stock issue details are invalid.' using errcode='22023';
  end if;
  perform public.freshtrack_preserve_snapshot();
  v_remaining := round(p_quantity,3);
  for v_batch in
    select * from public.freshtrack_batches b
    where b.user_id=v_user_id and b.archived=false and b.quantity>0
      and lower(trim(b.item_name))=lower(trim(p_item_name))
      and lower(trim(b.unit))=lower(trim(p_unit))
      and b.received_date<=p_issue_date and b.expiry_date>=p_issue_date
    order by
      case when upper(p_policy)='FEFO' then b.expiry_date end asc,
      case when upper(p_policy)='FIFO' then b.received_date end asc,
      case when upper(p_policy)='FEFO' then b.received_date end asc,
      case when upper(p_policy)='FIFO' then b.expiry_date end asc,
      b.batch_code asc
    for update
  loop
    exit when v_remaining<=0;
    v_take := least(v_batch.quantity,v_remaining);
    update public.freshtrack_batches set quantity=round(quantity-v_take,3) where id=v_batch.id and user_id=v_user_id;
    insert into public.freshtrack_movements(user_id,batch_id,date,batch_code,item_name,unit,type,quantity,policy,reference,notes)
    values(v_user_id,v_batch.id,p_issue_date,v_batch.batch_code,v_batch.item_name,v_batch.unit,'ISSUE',v_take,upper(p_policy),left(coalesce(p_reference,''),80),left(coalesce(nullif(p_notes,''),'Stock issued using '||upper(p_policy)),500));
    v_allocations := v_allocations || jsonb_build_array(jsonb_build_object(
      'batchId',v_batch.id::text,'batchCode',v_batch.batch_code,'itemName',v_batch.item_name,
      'unit',v_batch.unit,'quantity',v_take,'expiryDate',v_batch.expiry_date::text
    ));
    v_fulfilled := v_fulfilled+v_take;
    v_remaining := round(v_remaining-v_take,3);
  end loop;
  return jsonb_build_object('policy',upper(p_policy),'requested',round(p_quantity,3),'fulfilled',v_fulfilled,'shortfall',greatest(0,v_remaining),'allocations',v_allocations);
end;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_adjust_stock(
  p_batch_id uuid,
  p_action text,
  p_quantity numeric,
  p_notes text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_batch public.freshtrack_batches%rowtype;
  v_new_quantity numeric(15,3);
  v_type text;
begin
  if v_user_id is null then raise exception 'Authentication is required.' using errcode='28000'; end if;
  if p_action is null or p_action not in ('receive','remove','writeoff')
    or p_quantity is null or p_quantity < 0.001 or p_quantity > 1000000000
    or p_batch_id is null then
    raise exception 'Invalid stock adjustment.' using errcode='22023';
  end if;
  select * into v_batch from public.freshtrack_batches where id=p_batch_id and user_id=v_user_id and archived=false for update;
  if not found then raise exception 'Batch not found.' using errcode='P0002'; end if;
  if p_action='receive' and v_batch.expiry_date < (timezone('Asia/Kolkata',now()))::date then
    raise exception 'Cannot receive more units into an expired batch.' using errcode='22023';
  end if;
  if p_action<>'receive' and p_quantity>v_batch.quantity then
    raise exception 'Adjustment quantity exceeds current stock.' using errcode='22023';
  end if;
  if p_action='writeoff' and v_batch.expiry_date >= (timezone('Asia/Kolkata',now()))::date then
    raise exception 'Only expired stock can be written off.' using errcode='22023';
  end if;
  if p_action='receive' and v_batch.quantity+p_quantity>1000000000 then
    raise exception 'Resulting stock exceeds the allowed limit.' using errcode='22023';
  end if;
  perform public.freshtrack_preserve_snapshot();
  v_new_quantity := case when p_action='receive' then v_batch.quantity+p_quantity else v_batch.quantity-p_quantity end;
  update public.freshtrack_batches set quantity=v_new_quantity where id=p_batch_id and user_id=v_user_id returning * into v_batch;
  v_type := case p_action when 'receive' then 'ADJUSTMENT_ADD' when 'remove' then 'ADJUSTMENT_REMOVE' else 'EXPIRED_WRITE_OFF' end;
  insert into public.freshtrack_movements(user_id,batch_id,date,batch_code,item_name,unit,type,quantity,notes)
  values(v_user_id,v_batch.id,(timezone('Asia/Kolkata',now()))::date,v_batch.batch_code,v_batch.item_name,v_batch.unit,v_type,p_quantity,left(coalesce(p_notes,''),500));
  return to_jsonb(v_batch);
end;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_archive_batch(p_batch_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_batch public.freshtrack_batches%rowtype;
begin
  if v_user_id is null then raise exception 'Authentication is required.' using errcode='28000'; end if;
  select * into v_batch from public.freshtrack_batches where id=p_batch_id and user_id=v_user_id and archived=false for update;
  if not found then raise exception 'Batch not found.' using errcode='P0002'; end if;
  if v_batch.quantity<>0 then raise exception 'A batch can be archived only when quantity is zero.' using errcode='22023'; end if;
  perform public.freshtrack_preserve_snapshot();
  update public.freshtrack_batches set archived=true where id=p_batch_id and user_id=v_user_id returning * into v_batch;
  return to_jsonb(v_batch);
end;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_set_alert_days(p_alert_days integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_alert_days integer;
begin
  if v_user_id is null then raise exception 'Authentication is required.' using errcode='28000'; end if;
  if p_alert_days is null or p_alert_days<1 or p_alert_days>90 then raise exception 'Alert window must be from 1 to 90 days.' using errcode='22023'; end if;
  perform public.freshtrack_preserve_snapshot();
  insert into public.freshtrack_settings(user_id,alert_days) values(v_user_id,p_alert_days)
  on conflict(user_id) do update set alert_days=excluded.alert_days returning alert_days into v_alert_days;
  return jsonb_build_object('alertDays',v_alert_days);
end;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_update_batch(p_batch_id uuid, p_batch jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_old public.freshtrack_batches%rowtype;
  v_new public.freshtrack_batches%rowtype;
  v_quantity numeric(15,3);
  v_cost numeric(15,3);
  v_received date;
  v_expiry date;
  v_delta numeric(15,3);
begin
  if v_user_id is null then raise exception 'Authentication is required.' using errcode='28000'; end if;
  select * into v_old from public.freshtrack_batches where id=p_batch_id and user_id=v_user_id and archived=false for update;
  if not found then raise exception 'Batch not found.' using errcode='P0002'; end if;
  v_quantity := (p_batch->>'quantity')::numeric;
  v_cost := coalesce(nullif(p_batch->>'costPerUnit','')::numeric,0);
  v_received := (p_batch->>'receivedDate')::date;
  v_expiry := (p_batch->>'expiryDate')::date;
  if coalesce(trim(p_batch->>'batchCode'),'')='' or length(trim(p_batch->>'batchCode'))>60
    or coalesce(trim(p_batch->>'itemName'),'')='' or length(trim(p_batch->>'itemName'))>120
    or coalesce(trim(p_batch->>'unit'),'')='' or length(trim(p_batch->>'unit'))>24
    or v_quantity < 0 or v_quantity > 1000000000
    or v_cost < 0 or v_cost > 1000000000
    or v_received > (timezone('Asia/Kolkata',now()))::date
    or v_expiry < v_received then
    raise exception 'Batch details are invalid.' using errcode='22023';
  end if;
  perform public.freshtrack_preserve_snapshot();
  update public.freshtrack_batches set
    batch_code=trim(p_batch->>'batchCode'),item_name=trim(p_batch->>'itemName'),
    category=coalesce(nullif(left(p_batch->>'category',80),''),'Uncategorized'),
    quantity=v_quantity,unit=trim(p_batch->>'unit'),received_date=v_received,expiry_date=v_expiry,
    supplier=left(coalesce(p_batch->>'supplier',''),120),cost_per_unit=v_cost,notes=left(coalesce(p_batch->>'notes',''),500)
  where id=p_batch_id and user_id=v_user_id
  returning * into v_new;
  v_delta := v_quantity-v_old.quantity;
  if v_delta > 0 then
    insert into public.freshtrack_movements(user_id,batch_id,date,batch_code,item_name,unit,type,quantity,notes)
    values(v_user_id,v_new.id,(timezone('Asia/Kolkata',now()))::date,v_new.batch_code,v_new.item_name,v_new.unit,'ADJUSTMENT_ADD',v_delta,'Quantity increased during batch edit');
  elsif v_delta < 0 then
    insert into public.freshtrack_movements(user_id,batch_id,date,batch_code,item_name,unit,type,quantity,notes)
    values(v_user_id,v_new.id,(timezone('Asia/Kolkata',now()))::date,v_new.batch_code,v_new.item_name,v_new.unit,'ADJUSTMENT_REMOVE',abs(v_delta),'Quantity reduced during batch edit');
  end if;
  return to_jsonb(v_new);
end;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_replace_inventory(p_batches jsonb, p_movements jsonb, p_alert_days integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_batch_count integer := 0;
  v_movement_count integer := 0;
begin
  if v_user_id is null then raise exception 'Authentication is required.' using errcode='28000'; end if;
  if p_batches is null or p_movements is null
    or jsonb_typeof(p_batches) is distinct from 'array'
    or jsonb_typeof(p_movements) is distinct from 'array'
    or jsonb_array_length(p_batches)>50000
    or jsonb_array_length(p_movements)>250000
    or p_alert_days is null or p_alert_days<1 or p_alert_days>90 then
    raise exception 'Backup payload is invalid or exceeds restore limits.' using errcode='22023';
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_batches) x
    where coalesce(x->>'id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
      or coalesce(trim(x->>'batchCode'),'')=''
      or coalesce(trim(x->>'itemName'),'')=''
      or coalesce(trim(x->>'unit'),'')=''
      or coalesce(x->>'quantity','') !~ '^\d+(\.\d{1,3})?$'
      or coalesce(x->>'receivedDate','') !~ '^\d{4}-\d{2}-\d{2}$'
      or coalesce(x->>'expiryDate','') !~ '^\d{4}-\d{2}-\d{2}$'
      or coalesce(x->>'archived','') not in ('true','false')
      or (x->>'receivedDate')::date > (timezone('Asia/Kolkata',now()))::date
      or (x->>'expiryDate')::date < (x->>'receivedDate')::date
  ) then raise exception 'Backup contains an invalid batch record.' using errcode='22023'; end if;

  if exists (
    select 1 from jsonb_array_elements(p_movements) x
    where coalesce(x->>'id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
      or coalesce(x->>'date','') !~ '^\d{4}-\d{2}-\d{2}$'
      or coalesce(x->>'type','') not in ('RECEIVE','ISSUE','ADJUSTMENT_ADD','ADJUSTMENT_REMOVE','EXPIRED_WRITE_OFF')
      or coalesce(x->>'quantity','') !~ '^\d+(\.\d{1,3})?$'
      or coalesce(x->>'policy','') not in ('','FEFO','FIFO')
      or (nullif(x->>'batchId','') is not null
          and not exists (select 1 from jsonb_array_elements(p_batches) b where b->>'id'=x->>'batchId'))
  ) then raise exception 'Backup contains an invalid stock movement.' using errcode='22023'; end if;

  perform public.freshtrack_preserve_snapshot();
  delete from public.freshtrack_movements where user_id=v_user_id;
  delete from public.freshtrack_batches where user_id=v_user_id;

  insert into public.freshtrack_batches
    (id,user_id,batch_code,item_name,category,quantity,unit,received_date,expiry_date,supplier,cost_per_unit,notes,archived,created_at,updated_at)
  select
    (x->>'id')::uuid,v_user_id,left(trim(x->>'batchCode'),60),left(trim(x->>'itemName'),120),
    coalesce(nullif(left(x->>'category',80),''),'Uncategorized'),
    (x->>'quantity')::numeric(15,3),left(trim(x->>'unit'),24),
    (x->>'receivedDate')::date,(x->>'expiryDate')::date,
    left(coalesce(x->>'supplier',''),120),coalesce(nullif(x->>'costPerUnit','')::numeric(15,3),0),
    left(coalesce(x->>'notes',''),500),(x->>'archived')::boolean,
    coalesce(nullif(x->>'createdAt','')::timestamptz,now()),coalesce(nullif(x->>'updatedAt','')::timestamptz,now())
  from jsonb_array_elements(p_batches) x;

  insert into public.freshtrack_movements
    (id,user_id,batch_id,date,created_at,batch_code,item_name,unit,type,quantity,policy,reference,notes)
  select
    (x->>'id')::uuid,v_user_id,nullif(x->>'batchId','')::uuid,(x->>'date')::date,
    coalesce(nullif(x->>'createdAt','')::timestamptz,now()),
    left(trim(x->>'batchCode'),60),left(trim(x->>'itemName'),120),left(trim(x->>'unit'),24),
    x->>'type',(x->>'quantity')::numeric(15,3),coalesce(nullif(x->>'policy',''),''),
    left(coalesce(x->>'reference',''),80),left(coalesce(x->>'notes',''),500)
  from jsonb_array_elements(p_movements) x;

  insert into public.freshtrack_settings(user_id,alert_days) values(v_user_id,p_alert_days)
  on conflict(user_id) do update set alert_days=excluded.alert_days;
  select count(*) into v_batch_count from public.freshtrack_batches where user_id=v_user_id;
  select count(*) into v_movement_count from public.freshtrack_movements where user_id=v_user_id;
  return jsonb_build_object('batches',v_batch_count,'movements',v_movement_count,'restored',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.freshtrack_clear_inventory(p_confirmation text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_batches_deleted integer := 0;
  v_movements_deleted integer := 0;
  v_snapshots_deleted integer := 0;
begin
  if v_user_id is null then
    raise exception using errcode = '28000', message = 'Authentication required.';
  end if;
  if p_confirmation is distinct from 'CLEAR' then
    raise exception using errcode = '22023', message = 'Type CLEAR to confirm inventory data deletion.';
  end if;
  delete from public.freshtrack_movements where user_id = v_user_id;
  get diagnostics v_movements_deleted = row_count;
  delete from public.freshtrack_batches where user_id = v_user_id;
  get diagnostics v_batches_deleted = row_count;
  delete from public.freshtrack_backup_snapshots where user_id = v_user_id;
  get diagnostics v_snapshots_deleted = row_count;
  return jsonb_build_object(
    'cleared', true,
    'batchesDeleted', v_batches_deleted,
    'movementsDeleted', v_movements_deleted,
    'backupSnapshotsDeleted', v_snapshots_deleted
  );
end;
$function$;

REVOKE ALL ON TABLE public.freshtrack_batches, public.freshtrack_movements, public.freshtrack_settings, public.freshtrack_backup_snapshots FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.freshtrack_batches, public.freshtrack_movements, public.freshtrack_settings, public.freshtrack_backup_snapshots TO authenticated;
GRANT ALL ON TABLE public.freshtrack_batches, public.freshtrack_movements, public.freshtrack_settings, public.freshtrack_backup_snapshots TO service_role;

REVOKE ALL ON FUNCTION public.freshtrack_receive_batch(jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_issue_stock(text,text,numeric,text,date,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_adjust_stock(uuid,text,numeric,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_archive_batch(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_set_alert_days(integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_update_batch(uuid,jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_replace_inventory(jsonb,jsonb,integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_clear_inventory(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.freshtrack_preserve_snapshot() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.freshtrack_set_updated_at() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_receive_batch(jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_issue_stock(text,text,numeric,text,date,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_adjust_stock(uuid,text,numeric,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_archive_batch(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_set_alert_days(integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_update_batch(uuid,jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_replace_inventory(jsonb,jsonb,integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_clear_inventory(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.freshtrack_preserve_snapshot() TO service_role;

-- Matches the explicit per-object privilege state. Supabase-managed defaults
-- are intentionally outside this public schema fixture.
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

-- Snapshot-level default privileges for objects created by postgres, matching
-- the tracked 20261207181855 / 20261207182052 hardening migrations.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE ALL ON TABLES FROM anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE USAGE, SELECT ON SEQUENCES FROM anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated, service_role;
