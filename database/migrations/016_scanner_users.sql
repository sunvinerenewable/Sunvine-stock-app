BEGIN;

CREATE TABLE public.scanner_users (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE RESTRICT,
  email text NOT NULL,
  role text NOT NULL CHECK (role IN ('operator','super_admin')),
  active boolean NOT NULL,
  CHECK (role <> 'super_admin' OR active)
);
CREATE UNIQUE INDEX scanner_single_admin ON public.scanner_users(role) WHERE role='super_admin';
ALTER TABLE public.scanner_users ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scanner_users FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.scanner_users TO authenticated, service_role;

-- Override both settings within the migration transaction for a rehearsal.
DO $$
DECLARE
  owner_id uuid := coalesce(nullif(current_setting('scanner.bootstrap_id',true),''),'5a42185d-f152-496b-b7c1-9f2793194f53')::uuid;
  owner_email text := coalesce(nullif(current_setting('scanner.bootstrap_email',true),''),'sunvine@gmail.com');
BEGIN
  IF NOT EXISTS (SELECT FROM auth.users WHERE id=owner_id AND lower(email)=lower(owner_email)
                 AND NOT is_anonymous AND deleted_at IS NULL AND coalesce(banned_until,now()) <= now()) THEN
    RAISE EXCEPTION 'Verify the bootstrap administrator UUID and email';
  END IF;
  -- Fail closed until the owner reviews unexpected existing identities.
  IF EXISTS (SELECT FROM auth.users WHERE id<>owner_id AND NOT is_anonymous AND deleted_at IS NULL) THEN
    RAISE EXCEPTION 'Review and explicitly map additional existing operators before cutover';
  END IF;
  INSERT INTO public.scanner_users SELECT id,email,'super_admin',true FROM auth.users WHERE id=owner_id;
END $$;

CREATE FUNCTION public.sync_scanner_identity() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF TG_OP='INSERT' THEN
    IF NEW.raw_app_meta_data->>'scanner_managed'='true' THEN
      INSERT INTO public.scanner_users VALUES (NEW.id,NEW.email,'operator',true);
    END IF;
  ELSE
    IF NEW.deleted_at IS NOT NULL AND EXISTS (SELECT FROM public.scanner_users WHERE id=NEW.id) THEN
      RAISE EXCEPTION 'Deactivate scanner accounts to preserve their identity';
    END IF;
    UPDATE public.scanner_users SET email=NEW.email,
      active=coalesce(NEW.banned_until,now())<=now() WHERE id=NEW.id;
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.sync_scanner_identity() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER sync_scanner_identity AFTER INSERT OR UPDATE OF email,banned_until,deleted_at
ON auth.users FOR EACH ROW EXECUTE FUNCTION public.sync_scanner_identity();

CREATE FUNCTION public.scanner_is_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS (SELECT FROM public.scanner_users WHERE id=auth.uid() AND active AND role='super_admin')
$$;
REVOKE ALL ON FUNCTION public.scanner_is_admin() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.scanner_is_admin() TO authenticated;
CREATE POLICY scanner_profile_read ON public.scanner_users FOR SELECT TO authenticated
USING (id=auth.uid() OR public.scanner_is_admin());

CREATE OR REPLACE FUNCTION public.scanner_signed_in() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS (SELECT FROM public.scanner_users WHERE id=auth.uid() AND active)
 AND NOT coalesce((nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'is_anonymous')::boolean,false)
$$;
DO $$
DECLARE rel text;
BEGIN
  FOREACH rel IN ARRAY ARRAY['inventory_stock','inward_batches','dispatch_sessions','dispatch_items','parties','brands'] LOOP
    EXECUTE format('CREATE POLICY scanner_active_required ON public.%I AS RESTRICTIVE TO authenticated USING (public.scanner_signed_in()) WITH CHECK (public.scanner_signed_in())',rel);
  END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.scanner_project_stock_page(p_after uuid DEFAULT NULL)
RETURNS SETOF public.inventory_stock LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF NOT public.scanner_signed_in() THEN RAISE EXCEPTION 'Active scanner account required' USING ERRCODE='42501'; END IF;
  RETURN QUERY SELECT s.* FROM public.inventory_stock s WHERE p_after IS NULL OR s.id>p_after ORDER BY s.id LIMIT 500;
END $$;
COMMIT;
