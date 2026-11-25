-- Disposable rehearsal for the exact checked-in 002–004 baseline.
-- Run during maintenance as the migration owner. Stop if scoped data exists.
-- Restore the owner-reviewed backup instead if the deployment differs.
BEGIN;
DO $$
BEGIN
  IF to_regclass('public.inward_receipt_lines') IS NULL
    OR to_regclass('public.inward_receipt_requests') IS NULL
    OR to_regprocedure('public.master_excel_snapshot(uuid,boolean,date,date,text,text)') IS NULL
    OR to_regclass('public.scoped_dispatch_requests') IS NULL
    OR to_regprocedure('public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text)') IS NULL
    OR to_regprocedure('public.commit_outward_dispatch_core(text,text,text,text,jsonb)') IS NULL
  THEN
    RAISE EXCEPTION 'Full rollback requires the complete rehearsed 005–007 schema. Roll back this transaction and review the applied objects before making changes.';
  END IF;
END;
$$;

LOCK TABLE public.scanner_warehouses, public.scanner_memberships,
  public.inward_receipt_requests, public.inward_receipt_lines,
  public.scoped_dispatch_requests, public.parties, public.inventory_stock,
  public.inward_batches, public.dispatch_sessions, public.dispatch_items
  IN ACCESS EXCLUSIVE MODE;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.scanner_warehouses)
    OR EXISTS (SELECT 1 FROM public.scanner_memberships)
    OR EXISTS (SELECT 1 FROM public.inward_receipt_requests)
    OR EXISTS (SELECT 1 FROM public.inward_receipt_lines)
    OR EXISTS (SELECT 1 FROM public.scoped_dispatch_requests)
    OR EXISTS (SELECT 1 FROM public.parties WHERE organization_id IS NOT NULL)
    OR EXISTS (SELECT 1 FROM public.inventory_stock WHERE warehouse_id IS NOT NULL)
    OR EXISTS (SELECT 1 FROM public.inward_batches WHERE warehouse_id IS NOT NULL)
    OR EXISTS (SELECT 1 FROM public.dispatch_sessions WHERE warehouse_id IS NOT NULL)
  THEN RAISE EXCEPTION 'Scoped data exists. Preserve it and use the reviewed recovery plan.';
  END IF;
END;
$$;

DROP FUNCTION public.commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text);
DROP FUNCTION public.commit_outward_dispatch_atomic(text,text,text,text,jsonb);
ALTER FUNCTION public.commit_outward_dispatch_core(text,text,text,text,jsonb)
  RENAME TO commit_outward_dispatch_atomic;
-- 004 relies on the baseline PUBLIC EXECUTE default.
GRANT EXECUTE ON FUNCTION public.commit_outward_dispatch_atomic(text,text,text,text,jsonb) TO PUBLIC;
DROP FUNCTION public.master_excel_snapshot(uuid,boolean,date,date,text,text);
DROP FUNCTION public.commit_inward_batch(uuid,uuid,uuid,text,jsonb);

DROP POLICY member_dispatch_lines ON public.dispatch_items;
DROP POLICY member_dispatch_header ON public.dispatch_sessions;
DROP POLICY legacy_dispatch_lines ON public.dispatch_items;
DROP POLICY legacy_dispatch_header ON public.dispatch_sessions;
DROP POLICY legacy_inward_header ON public.inward_batches;
DROP POLICY member_stock ON public.inventory_stock;
DROP POLICY legacy_stock ON public.inventory_stock;
DROP POLICY member_parties ON public.parties;
DROP POLICY legacy_parties ON public.parties;

CREATE POLICY "Public access for parties" ON public.parties FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Public access for inventory_stock" ON public.inventory_stock FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Public access for inward_batches" ON public.inward_batches FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Public access for dispatch_sessions" ON public.dispatch_sessions FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Public access for dispatch_items" ON public.dispatch_items FOR ALL USING (true) WITH CHECK (true);

DROP TABLE public.scoped_dispatch_requests;
DROP TABLE public.inward_receipt_requests;
DROP TABLE public.inward_receipt_lines;
ALTER TABLE public.parties DROP COLUMN organization_id;
ALTER TABLE public.inventory_stock DROP COLUMN warehouse_id;
ALTER TABLE public.inward_batches DROP COLUMN warehouse_id;
ALTER TABLE public.dispatch_sessions DROP COLUMN warehouse_id;
DROP POLICY member_warehouses ON public.scanner_warehouses;
DROP TABLE public.scanner_memberships;
DROP TABLE public.scanner_warehouses;
COMMIT;
