BEGIN;

-- 1. Reset any existing banned_until to NULL in auth.users for scanner users
UPDATE auth.users
SET banned_until = NULL
WHERE raw_app_meta_data->>'scanner_managed' = 'true';

-- 2. Grant service_role management permissions on scanner_users
GRANT SELECT, INSERT, UPDATE, DELETE ON public.scanner_users TO service_role;

-- 3. Update sync_scanner_identity trigger to no longer sync banned_until to active
CREATE OR REPLACE FUNCTION public.sync_scanner_identity() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF TG_OP='INSERT' THEN
    IF NEW.raw_app_meta_data->>'scanner_managed'='true' THEN
      INSERT INTO public.scanner_users (id, email, role, active)
      VALUES (NEW.id, NEW.email, 'operator', true)
      ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
    END IF;
  ELSE
    IF NEW.deleted_at IS NOT NULL AND EXISTS (SELECT FROM public.scanner_users WHERE id=NEW.id) THEN
      RAISE EXCEPTION 'Deactivate scanner accounts to preserve their identity';
    END IF;
    UPDATE public.scanner_users SET email=NEW.email WHERE id=NEW.id;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS sync_scanner_identity ON auth.users;
CREATE TRIGGER sync_scanner_identity AFTER INSERT OR UPDATE OF email,deleted_at
ON auth.users FOR EACH ROW EXECUTE FUNCTION public.sync_scanner_identity();

-- 4. Backfill any existing scanner-managed auth users into public.scanner_users
INSERT INTO public.scanner_users (id, email, role, active)
SELECT id, email, 'operator', true
FROM auth.users
WHERE raw_app_meta_data->>'scanner_managed'='true'
  AND id NOT IN (SELECT id FROM public.scanner_users)
ON CONFLICT (id) DO NOTHING;

COMMIT;
