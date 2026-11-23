# Master Excel rollout

Production is blocked. The owner preflight shows existing scoped warehouse and
membership tables and an inward RPC. Migration 005 creates objects with those
names. Compare full definitions, policies, grants and data before producing a
deployment-specific migration. A matching function signature alone is insufficient.

## Owner checklist

- Confirm tenant count, warehouse count and names, and staff login readiness.
- Supply the read-only preflight and legacy audit results.
- Validate the updated phone spike, including baseline and peak RSS.
- Open a patched export in desktop Excel. Expect no recovery prompt, INWARD
  followed by OUTWARD, and column A plus rows 1–9 frozen on both sheets.

## Backup and preflight

1. Record the deployed app build, migration state and grants. Take a database
   backup and verify that it can be restored to a disposable project.
2. Run `preflight-005-006.sql` and `export-audit-queries.sql`. Compare columns,
   policies, constraints, grants and function definitions with the tested
   baseline. Review any differences and rehearse the reconciled SQL on the
   disposable copy. Pause rollout if any existing scoped objects collide.
3. Preserve legacy receipt and dispatch records and pending client work. Resolve
   ownership separately using verified records. Keep unattributed records out
   of warehouse exports.

## Apply and provision

Apply 005, 006 and 007 in that order on a matching 002–004 baseline or use the
owner-reviewed reconciled migration sequence for a divergent deployment. Keep
both build flags off during migration and device verification. Use
`provision-memberships.template.sql` only after replacing placeholders and
checking existing rows. Provision Supabase Auth accounts, warehouse membership,
operation rights and verified supplier organization assignments.

Verify the provisioned rows as the owner:

```sql
SELECT w.name, w.organization_id, m.user_id, m.can_receive, m.can_dispatch
FROM public.scanner_warehouses w
LEFT JOIN public.scanner_memberships m ON m.warehouse_id = w.id
ORDER BY w.name, m.user_id;
```

Use real staging Auth sessions to verify correct membership, denial across
warehouses, expired and absent sessions, and clear missing-RPC messages.
In the disposable project, submit both modes, retry after an uncertain
acknowledgement, test a mixed-warehouse tray and reconcile movement lines and
export totals. Confirm an export or export retry causes zero stock writes.

## Enable the flags

The normal release defaults are `SCOPED_MODE=false` and
`ENABLE_MASTER_EXCEL=false`. Build a scoped pilot after server verification with
`--dart-define=SCOPED_MODE=true --dart-define=ENABLE_MASTER_EXCEL=true`.
Sign in, select an assigned warehouse and open Stock Dashboard. Download Master
Excel appears above the stock cards once the server preview succeeds.

Keep `008_lockdown.sql` as a draft until all devices use scoped mode and every
legacy flow, including returns and stock operations, has been verified. The
draft intentionally removes direct legacy access.

## Rollback

Disable Master Excel and stop new scoped submissions. Keep clients' pending
files and retry IDs available for reconciliation. If any scoped data or
provisioning exists, preserve it and use a reviewed recovery plan. For the
empty scoped schema on the exact checked-in baseline, the disposable
`rollback-005-007.sql` rehearsal restores the legacy schema and aborts if
scoped records exist. For a divergent deployment, use its verified backup and
recorded grants. Reconcile acknowledged and pending movement IDs before
reopening writers.
