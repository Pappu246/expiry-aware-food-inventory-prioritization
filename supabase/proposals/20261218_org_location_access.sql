-- DRAFT PROTOTYPE ONLY — DO NOT APPLY AS A PRODUCTION MIGRATION.
-- This is an isolated PGlite access-control prototype for the proposal in
-- ORG_ACCESS_MODEL_PROPOSAL.md. It creates no FreshTrack production objects.
-- Assumptions under test: one role per org membership; owners see all org
-- locations; managers/staff see only explicitly assigned locations; only
-- owners can see all members. Inventory operations are intentionally absent.

CREATE TABLE public.organizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT locations_id_organization_unique UNIQUE (id, organization_id),
  CONSTRAINT locations_name_per_organization_unique UNIQUE (organization_id, name)
);

CREATE TABLE public.organization_memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('owner', 'manager', 'staff')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT organization_memberships_one_per_user UNIQUE (organization_id, user_id),
  CONSTRAINT organization_memberships_id_organization_unique UNIQUE (id, organization_id)
);

CREATE TABLE public.membership_locations (
  membership_id uuid NOT NULL,
  organization_id uuid NOT NULL,
  location_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT membership_locations_pkey PRIMARY KEY (membership_id, location_id),
  CONSTRAINT membership_locations_membership_org_fkey
    FOREIGN KEY (membership_id, organization_id)
    REFERENCES public.organization_memberships(id, organization_id) ON DELETE CASCADE,
  CONSTRAINT membership_locations_location_org_fkey
    FOREIGN KEY (location_id, organization_id)
    REFERENCES public.locations(id, organization_id) ON DELETE CASCADE
);

CREATE INDEX organization_memberships_user_active_idx
  ON public.organization_memberships (user_id, organization_id) WHERE status = 'active';
CREATE INDEX membership_locations_location_idx
  ON public.membership_locations (organization_id, location_id);

CREATE OR REPLACE FUNCTION public.org_is_member(p_organization_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.organization_memberships AS m
    JOIN public.organizations AS o ON o.id = m.organization_id
    WHERE m.organization_id = p_organization_id
      AND m.user_id = auth.uid()
      AND m.status = 'active'
      AND o.status = 'active'
  );
$function$;

CREATE OR REPLACE FUNCTION public.org_is_owner(p_organization_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.organization_memberships AS m
    JOIN public.organizations AS o ON o.id = m.organization_id
    WHERE m.organization_id = p_organization_id
      AND m.user_id = auth.uid()
      AND m.role = 'owner'
      AND m.status = 'active'
      AND o.status = 'active'
  );
$function$;

CREATE OR REPLACE FUNCTION public.org_has_location_access(p_organization_id uuid, p_location_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.organization_memberships AS m
    JOIN public.organizations AS o ON o.id = m.organization_id
    JOIN public.locations AS l ON l.organization_id = m.organization_id
    WHERE m.organization_id = p_organization_id
      AND l.id = p_location_id
      AND m.user_id = auth.uid()
      AND m.status = 'active'
      AND o.status = 'active'
      AND l.status = 'active'
      AND (
        m.role = 'owner'
        OR EXISTS (
          SELECT 1 FROM public.membership_locations AS ml
          WHERE ml.membership_id = m.id
            AND ml.organization_id = m.organization_id
            AND ml.location_id = l.id
        )
      )
  );
$function$;

CREATE OR REPLACE FUNCTION public.org_is_own_membership(p_membership_id uuid, p_organization_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.organization_memberships AS m
    JOIN public.organizations AS o ON o.id = m.organization_id
    WHERE m.id = p_membership_id
      AND m.organization_id = p_organization_id
      AND m.user_id = auth.uid()
      AND m.status = 'active'
      AND o.status = 'active'
  );
$function$;

ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.membership_locations ENABLE ROW LEVEL SECURITY;

CREATE POLICY organizations_member_read
  ON public.organizations FOR SELECT TO authenticated
  USING (public.org_is_member(id));
CREATE POLICY locations_scoped_read
  ON public.locations FOR SELECT TO authenticated
  USING (public.org_has_location_access(organization_id, id));
CREATE POLICY memberships_self_or_owner_read
  ON public.organization_memberships FOR SELECT TO authenticated
  USING (public.org_is_own_membership(id, organization_id) OR public.org_is_owner(organization_id));
CREATE POLICY membership_locations_self_or_owner_read
  ON public.membership_locations FOR SELECT TO authenticated
  USING (public.org_is_own_membership(membership_id, organization_id) OR public.org_is_owner(organization_id));

REVOKE ALL ON TABLE public.organizations, public.locations, public.organization_memberships, public.membership_locations FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.organizations, public.locations, public.organization_memberships, public.membership_locations TO authenticated;
GRANT ALL ON TABLE public.organizations, public.locations, public.organization_memberships, public.membership_locations TO service_role;
REVOKE ALL ON FUNCTION public.org_is_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.org_is_owner(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.org_has_location_access(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.org_is_own_membership(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.org_is_member(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.org_is_owner(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.org_has_location_access(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.org_is_own_membership(uuid, uuid) TO authenticated, service_role;
