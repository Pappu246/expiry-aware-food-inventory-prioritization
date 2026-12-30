-- DRAFT PROTOTYPE ONLY — DO NOT APPLY AS A PRODUCTION MIGRATION.
-- Apply only after 20261218_org_location_access.sql in a disposable PGlite DB.
-- This adds org/location-scoped inventory write contracts for tests; it does
-- not alter FreshTrack production tables, RPC signatures, or migration history.

CREATE TABLE public.org_inventory_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  location_id uuid NOT NULL,
  batch_code text NOT NULL CHECK (length(btrim(batch_code)) BETWEEN 1 AND 60),
  item_name text NOT NULL CHECK (length(btrim(item_name)) BETWEEN 1 AND 120),
  unit text NOT NULL CHECK (length(btrim(unit)) BETWEEN 1 AND 24),
  quantity numeric(15,3) NOT NULL CHECK (quantity >= 0 AND quantity <= 1000000000),
  received_date date NOT NULL,
  expiry_date date NOT NULL,
  safety_status text NOT NULL DEFAULT 'active'
    CHECK (safety_status IN ('active', 'quarantined', 'recalled', 'archived')),
  created_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT org_inventory_batch_expiry_after_receipt CHECK (expiry_date >= received_date),
  CONSTRAINT org_inventory_batch_id_org_location_unique UNIQUE (id, organization_id, location_id),
  CONSTRAINT org_inventory_batch_location_fk
    FOREIGN KEY (location_id, organization_id)
    REFERENCES public.locations(id, organization_id) ON DELETE RESTRICT
);

CREATE UNIQUE INDEX org_inventory_active_batch_code_unique
  ON public.org_inventory_batches (organization_id, location_id, lower(btrim(batch_code)))
  WHERE safety_status <> 'archived';
CREATE INDEX org_inventory_fefo_lookup_idx
  ON public.org_inventory_batches (organization_id, location_id, item_name, unit, expiry_date, received_date, id)
  WHERE safety_status = 'active' AND quantity > 0;

CREATE TABLE public.org_inventory_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL,
  location_id uuid NOT NULL,
  batch_id uuid NOT NULL,
  actor_user_id uuid NOT NULL REFERENCES auth.users(id),
  event_date date NOT NULL,
  event_type text NOT NULL CHECK (event_type IN ('RECEIVE', 'ISSUE', 'ADJUSTMENT_ADD', 'ADJUSTMENT_REMOVE', 'EXPIRED_WRITE_OFF')),
  quantity numeric(15,3) NOT NULL CHECK (quantity >= 0.001 AND quantity <= 1000000000),
  policy text NOT NULL DEFAULT '' CHECK (policy IN ('', 'FEFO', 'FIFO')),
  reference text NOT NULL DEFAULT '' CHECK (length(reference) <= 80),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT org_inventory_movement_batch_scope_fk
    FOREIGN KEY (batch_id, organization_id, location_id)
    REFERENCES public.org_inventory_batches(id, organization_id, location_id) ON DELETE RESTRICT
);
CREATE INDEX org_inventory_movements_org_location_created_idx
  ON public.org_inventory_movements (organization_id, location_id, created_at DESC);

-- Request/result rows are private to SECURITY DEFINER RPCs. Persisting the
-- canonical request payload (not only a client-supplied hash) makes retries
-- replay-safe and rejects reuse of a key with different operation arguments.
CREATE TABLE public.org_inventory_operations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
  actor_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  idempotency_key text NOT NULL CHECK (length(btrim(idempotency_key)) BETWEEN 1 AND 128),
  request_payload jsonb NOT NULL,
  result jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT org_inventory_operations_actor_key_unique
    UNIQUE (organization_id, actor_user_id, idempotency_key)
);
ALTER TABLE public.org_inventory_operations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.org_inventory_operations FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.org_can_manage_location(p_organization_id uuid, p_location_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.organization_memberships AS m
    WHERE m.organization_id = p_organization_id
      AND m.user_id = auth.uid()
      AND m.status = 'active'
      AND m.role IN ('owner', 'manager')
  ) AND public.org_has_location_access(p_organization_id, p_location_id);
$function$;

ALTER TABLE public.org_inventory_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.org_inventory_movements ENABLE ROW LEVEL SECURITY;

CREATE POLICY org_inventory_batches_location_read
  ON public.org_inventory_batches FOR SELECT TO authenticated
  USING (public.org_has_location_access(organization_id, location_id));
CREATE POLICY org_inventory_movements_location_read
  ON public.org_inventory_movements FOR SELECT TO authenticated
  USING (public.org_has_location_access(organization_id, location_id));

REVOKE ALL ON TABLE public.org_inventory_batches, public.org_inventory_movements FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.org_inventory_batches, public.org_inventory_movements TO authenticated;
GRANT ALL ON TABLE public.org_inventory_batches, public.org_inventory_movements TO service_role;
REVOKE ALL ON FUNCTION public.org_can_manage_location(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.org_can_manage_location(uuid, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.org_receive_batch(
  p_organization_id uuid,
  p_location_id uuid,
  p_batch_code text,
  p_item_name text,
  p_unit text,
  p_quantity numeric,
  p_received_date date,
  p_expiry_date date,
  p_idempotency_key text,
  p_reference text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_today date := (timezone('Asia/Kolkata', now()))::date;
  v_batch public.org_inventory_batches%rowtype;
  v_payload jsonb;
  v_existing_payload jsonb;
  v_existing_result jsonb;
  v_inserted integer;
  v_result jsonb;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.org_has_location_access(p_organization_id, p_location_id) THEN
    RAISE EXCEPTION 'No access to this organization location.' USING ERRCODE = '42501';
  END IF;
  IF coalesce(btrim(p_batch_code), '') = '' OR length(btrim(p_batch_code)) > 60
    OR coalesce(btrim(p_item_name), '') = '' OR length(btrim(p_item_name)) > 120
    OR coalesce(btrim(p_unit), '') = '' OR length(btrim(p_unit)) > 24
    OR p_quantity IS NULL OR p_quantity < 0.001 OR p_quantity > 1000000000
    OR p_received_date IS NULL OR p_expiry_date IS NULL
    OR p_received_date > v_today OR p_expiry_date < p_received_date OR p_expiry_date < v_today
    OR coalesce(length(btrim(p_idempotency_key)), 0) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'Batch details or idempotency key are invalid, or the batch is already expired.' USING ERRCODE = '22023';
  END IF;

  v_payload := jsonb_build_object(
    'operation', 'receive',
    'organizationId', p_organization_id,
    'locationId', p_location_id,
    'batchCode', btrim(p_batch_code),
    'itemName', btrim(p_item_name),
    'unit', btrim(p_unit),
    'quantity', round(p_quantity, 3),
    'receivedDate', p_received_date,
    'expiryDate', p_expiry_date,
    'reference', left(coalesce(p_reference, ''), 80)
  );
  INSERT INTO public.org_inventory_operations
    (organization_id, actor_user_id, idempotency_key, request_payload)
  VALUES (p_organization_id, v_user_id, btrim(p_idempotency_key), v_payload)
  ON CONFLICT (organization_id, actor_user_id, idempotency_key) DO NOTHING;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  IF v_inserted = 0 THEN
    SELECT request_payload, result INTO v_existing_payload, v_existing_result
    FROM public.org_inventory_operations
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key)
    FOR UPDATE;
    IF v_existing_payload IS DISTINCT FROM v_payload THEN
      RAISE EXCEPTION 'Idempotency key was already used with different request data.' USING ERRCODE = '22023';
    END IF;
    IF v_existing_result IS NULL THEN
      RAISE EXCEPTION 'Matching operation has no committed result; retry the request.' USING ERRCODE = '40001';
    END IF;
    RETURN v_existing_result;
  END IF;

  INSERT INTO public.org_inventory_batches
    (organization_id, location_id, batch_code, item_name, unit, quantity,
     received_date, expiry_date, created_by)
  VALUES
    (p_organization_id, p_location_id, btrim(p_batch_code), btrim(p_item_name),
     btrim(p_unit), p_quantity, p_received_date, p_expiry_date, v_user_id)
  RETURNING * INTO v_batch;

  INSERT INTO public.org_inventory_movements
    (organization_id, location_id, batch_id, actor_user_id, event_date,
     event_type, quantity, reference)
  VALUES
    (p_organization_id, p_location_id, v_batch.id, v_user_id, v_today,
     'RECEIVE', p_quantity, left(coalesce(p_reference, ''), 80));

  v_result := to_jsonb(v_batch);
  UPDATE public.org_inventory_operations
    SET result = v_result
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key);
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.org_issue_stock(
  p_organization_id uuid,
  p_location_id uuid,
  p_item_name text,
  p_unit text,
  p_quantity numeric,
  p_policy text,
  p_issue_date date,
  p_idempotency_key text,
  p_reference text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_today date := (timezone('Asia/Kolkata', now()))::date;
  v_batch public.org_inventory_batches%rowtype;
  v_payload jsonb;
  v_existing_payload jsonb;
  v_existing_result jsonb;
  v_inserted integer;
  v_result jsonb;
  v_remaining numeric(15,3);
  v_take numeric(15,3);
  v_fulfilled numeric(15,3) := 0;
  v_allocations jsonb := '[]'::jsonb;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.org_has_location_access(p_organization_id, p_location_id) THEN
    RAISE EXCEPTION 'No access to this organization location.' USING ERRCODE = '42501';
  END IF;
  IF coalesce(btrim(p_item_name), '') = '' OR coalesce(btrim(p_unit), '') = ''
    OR p_quantity IS NULL OR p_quantity < 0.001 OR p_quantity > 1000000000
    OR p_policy IS NULL OR upper(p_policy) NOT IN ('FEFO', 'FIFO')
    OR p_issue_date IS NULL OR p_issue_date > v_today
    OR coalesce(length(btrim(p_idempotency_key)), 0) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'Stock issue details or idempotency key are invalid.' USING ERRCODE = '22023';
  END IF;

  v_payload := jsonb_build_object(
    'operation', 'issue',
    'organizationId', p_organization_id,
    'locationId', p_location_id,
    'itemName', btrim(p_item_name),
    'unit', btrim(p_unit),
    'quantity', round(p_quantity, 3),
    'policy', upper(p_policy),
    'issueDate', p_issue_date,
    'reference', left(coalesce(p_reference, ''), 80)
  );
  INSERT INTO public.org_inventory_operations
    (organization_id, actor_user_id, idempotency_key, request_payload)
  VALUES (p_organization_id, v_user_id, btrim(p_idempotency_key), v_payload)
  ON CONFLICT (organization_id, actor_user_id, idempotency_key) DO NOTHING;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  IF v_inserted = 0 THEN
    SELECT request_payload, result INTO v_existing_payload, v_existing_result
    FROM public.org_inventory_operations
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key)
    FOR UPDATE;
    IF v_existing_payload IS DISTINCT FROM v_payload THEN
      RAISE EXCEPTION 'Idempotency key was already used with different request data.' USING ERRCODE = '22023';
    END IF;
    IF v_existing_result IS NULL THEN
      RAISE EXCEPTION 'Matching operation has no committed result; retry the request.' USING ERRCODE = '40001';
    END IF;
    RETURN v_existing_result;
  END IF;

  v_remaining := round(p_quantity, 3);
  FOR v_batch IN
    SELECT b.*
    FROM public.org_inventory_batches AS b
    WHERE b.organization_id = p_organization_id
      AND b.location_id = p_location_id
      AND b.safety_status = 'active'
      AND b.quantity > 0
      AND btrim(b.item_name) = btrim(p_item_name)
      AND btrim(b.unit) = btrim(p_unit)
      AND b.received_date <= p_issue_date
      AND b.expiry_date >= p_issue_date
    ORDER BY
      CASE WHEN upper(p_policy) = 'FEFO' THEN b.expiry_date END ASC,
      CASE WHEN upper(p_policy) = 'FIFO' THEN b.received_date END ASC,
      CASE WHEN upper(p_policy) = 'FEFO' THEN b.received_date END ASC,
      CASE WHEN upper(p_policy) = 'FIFO' THEN b.expiry_date END ASC,
      b.id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_remaining <= 0;
    v_take := least(v_batch.quantity, v_remaining);
    UPDATE public.org_inventory_batches
      SET quantity = round(quantity - v_take, 3), updated_at = now()
      WHERE id = v_batch.id AND organization_id = p_organization_id AND location_id = p_location_id;
    INSERT INTO public.org_inventory_movements
      (organization_id, location_id, batch_id, actor_user_id, event_date,
       event_type, quantity, policy, reference)
    VALUES
      (p_organization_id, p_location_id, v_batch.id, v_user_id, p_issue_date,
       'ISSUE', v_take, upper(p_policy), left(coalesce(p_reference, ''), 80));
    v_allocations := v_allocations || jsonb_build_array(jsonb_build_object(
      'batchId', v_batch.id::text,
      'batchCode', v_batch.batch_code,
      'quantity', v_take,
      'expiryDate', v_batch.expiry_date::text
    ));
    v_fulfilled := v_fulfilled + v_take;
    v_remaining := round(v_remaining - v_take, 3);
  END LOOP;

  v_result := jsonb_build_object(
    'policy', upper(p_policy),
    'requested', round(p_quantity, 3),
    'fulfilled', v_fulfilled,
    'shortfall', greatest(0, v_remaining),
    'allocations', v_allocations
  );
  UPDATE public.org_inventory_operations
    SET result = v_result
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key);
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.org_adjust_stock(
  p_organization_id uuid,
  p_location_id uuid,
  p_batch_id uuid,
  p_action text,
  p_quantity numeric,
  p_idempotency_key text,
  p_reference text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_today date := (timezone('Asia/Kolkata', now()))::date;
  v_batch public.org_inventory_batches%rowtype;
  v_payload jsonb;
  v_existing_payload jsonb;
  v_existing_result jsonb;
  v_inserted integer;
  v_result jsonb;
  v_event_type text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.org_can_manage_location(p_organization_id, p_location_id) THEN
    RAISE EXCEPTION 'Manager access to this organization location is required.' USING ERRCODE = '42501';
  END IF;
  IF p_action IS NULL OR p_action NOT IN ('add', 'remove', 'writeoff')
    OR p_batch_id IS NULL OR p_quantity IS NULL OR p_quantity < 0.001 OR p_quantity > 1000000000
    OR coalesce(length(btrim(p_idempotency_key)), 0) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'Stock adjustment details or idempotency key are invalid.' USING ERRCODE = '22023';
  END IF;

  v_payload := jsonb_build_object(
    'operation', 'adjust',
    'organizationId', p_organization_id,
    'locationId', p_location_id,
    'batchId', p_batch_id,
    'action', p_action,
    'quantity', round(p_quantity, 3),
    'reference', left(coalesce(p_reference, ''), 80)
  );
  INSERT INTO public.org_inventory_operations
    (organization_id, actor_user_id, idempotency_key, request_payload)
  VALUES (p_organization_id, v_user_id, btrim(p_idempotency_key), v_payload)
  ON CONFLICT (organization_id, actor_user_id, idempotency_key) DO NOTHING;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  IF v_inserted = 0 THEN
    SELECT request_payload, result INTO v_existing_payload, v_existing_result
    FROM public.org_inventory_operations
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key)
    FOR UPDATE;
    IF v_existing_payload IS DISTINCT FROM v_payload THEN
      RAISE EXCEPTION 'Idempotency key was already used with different request data.' USING ERRCODE = '22023';
    END IF;
    IF v_existing_result IS NULL THEN
      RAISE EXCEPTION 'Matching operation has no committed result; retry the request.' USING ERRCODE = '40001';
    END IF;
    RETURN v_existing_result;
  END IF;

  SELECT * INTO v_batch
  FROM public.org_inventory_batches
  WHERE id = p_batch_id AND organization_id = p_organization_id
    AND location_id = p_location_id AND safety_status = 'active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active batch not found in this location.' USING ERRCODE = 'P0002';
  END IF;
  IF p_action = 'writeoff' AND v_batch.expiry_date >= v_today THEN
    RAISE EXCEPTION 'Only expired stock can be written off.' USING ERRCODE = '22023';
  END IF;
  IF p_action = 'add' AND v_batch.expiry_date < v_today THEN
    RAISE EXCEPTION 'Cannot add stock to an expired batch.' USING ERRCODE = '22023';
  END IF;
  IF p_action <> 'add' AND p_quantity > v_batch.quantity THEN
    RAISE EXCEPTION 'Adjustment quantity exceeds current stock.' USING ERRCODE = '22023';
  END IF;
  IF p_action = 'add' AND v_batch.quantity + p_quantity > 1000000000 THEN
    RAISE EXCEPTION 'Resulting stock exceeds the allowed limit.' USING ERRCODE = '22023';
  END IF;

  v_batch.quantity := CASE WHEN p_action = 'add'
    THEN v_batch.quantity + round(p_quantity, 3)
    ELSE v_batch.quantity - round(p_quantity, 3) END;
  UPDATE public.org_inventory_batches
    SET quantity = v_batch.quantity, updated_at = now()
    WHERE id = p_batch_id AND organization_id = p_organization_id AND location_id = p_location_id
    RETURNING * INTO v_batch;
  v_event_type := CASE p_action
    WHEN 'add' THEN 'ADJUSTMENT_ADD'
    WHEN 'remove' THEN 'ADJUSTMENT_REMOVE'
    ELSE 'EXPIRED_WRITE_OFF'
  END;
  INSERT INTO public.org_inventory_movements
    (organization_id, location_id, batch_id, actor_user_id, event_date,
     event_type, quantity, reference)
  VALUES
    (p_organization_id, p_location_id, p_batch_id, v_user_id, v_today,
     v_event_type, round(p_quantity, 3), left(coalesce(p_reference, ''), 80));

  v_result := to_jsonb(v_batch);
  UPDATE public.org_inventory_operations
    SET result = v_result
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key);
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.org_archive_batch(
  p_organization_id uuid,
  p_location_id uuid,
  p_batch_id uuid,
  p_idempotency_key text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_batch public.org_inventory_batches%rowtype;
  v_payload jsonb;
  v_existing_payload jsonb;
  v_existing_result jsonb;
  v_inserted integer;
  v_result jsonb;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.org_can_manage_location(p_organization_id, p_location_id) THEN
    RAISE EXCEPTION 'Manager access to this organization location is required.' USING ERRCODE = '42501';
  END IF;
  IF p_batch_id IS NULL OR coalesce(length(btrim(p_idempotency_key)), 0) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'Batch or idempotency key is invalid.' USING ERRCODE = '22023';
  END IF;

  v_payload := jsonb_build_object(
    'operation', 'archive',
    'organizationId', p_organization_id,
    'locationId', p_location_id,
    'batchId', p_batch_id
  );
  INSERT INTO public.org_inventory_operations
    (organization_id, actor_user_id, idempotency_key, request_payload)
  VALUES (p_organization_id, v_user_id, btrim(p_idempotency_key), v_payload)
  ON CONFLICT (organization_id, actor_user_id, idempotency_key) DO NOTHING;
  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  IF v_inserted = 0 THEN
    SELECT request_payload, result INTO v_existing_payload, v_existing_result
    FROM public.org_inventory_operations
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key)
    FOR UPDATE;
    IF v_existing_payload IS DISTINCT FROM v_payload THEN
      RAISE EXCEPTION 'Idempotency key was already used with different request data.' USING ERRCODE = '22023';
    END IF;
    IF v_existing_result IS NULL THEN
      RAISE EXCEPTION 'Matching operation has no committed result; retry the request.' USING ERRCODE = '40001';
    END IF;
    RETURN v_existing_result;
  END IF;

  SELECT * INTO v_batch
  FROM public.org_inventory_batches
  WHERE id = p_batch_id AND organization_id = p_organization_id
    AND location_id = p_location_id AND safety_status = 'active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active batch not found in this location.' USING ERRCODE = 'P0002';
  END IF;
  IF v_batch.quantity <> 0 THEN
    RAISE EXCEPTION 'A batch can be archived only when quantity is zero.' USING ERRCODE = '22023';
  END IF;
  UPDATE public.org_inventory_batches
    SET safety_status = 'archived', updated_at = now()
    WHERE id = p_batch_id AND organization_id = p_organization_id AND location_id = p_location_id
    RETURNING * INTO v_batch;

  v_result := to_jsonb(v_batch);
  UPDATE public.org_inventory_operations
    SET result = v_result
    WHERE organization_id = p_organization_id
      AND actor_user_id = v_user_id
      AND idempotency_key = btrim(p_idempotency_key);
  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.org_receive_batch(uuid, uuid, text, text, text, numeric, date, date, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.org_issue_stock(uuid, uuid, text, text, numeric, text, date, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.org_receive_batch(uuid, uuid, text, text, text, numeric, date, date, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.org_issue_stock(uuid, uuid, text, text, numeric, text, date, text, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.org_adjust_stock(uuid, uuid, uuid, text, numeric, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.org_archive_batch(uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.org_adjust_stock(uuid, uuid, uuid, text, numeric, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.org_archive_batch(uuid, uuid, uuid, text) TO authenticated, service_role;
