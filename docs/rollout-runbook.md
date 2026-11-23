# Signed-in scanner rollout

1. Sync or preserve pending submissions and drafts on the old APK. Capture a database backup and record the per-table totals and serial identities. Hold writes during cutover.
2. Disable public user registration and anonymous sign-ins in Supabase Auth. Create staff accounts from the owner dashboard. Confirm the app URL and public key target this project.
3. Run docs/preflight-014.sql. Check the receipt tables, dashboard RPC, existing unique constraint, duplicate keys and unexpected grants/policies. Missing dispatch objects from 007 are supported. Resolve unexpected drift before applying 014. Never run old migration scripts to fill numeric gaps.
4. Rehearse the migration against a restored copy first. Run database/migrations/014_signed_in_stock_operations.sql as a single transaction. It removes staff assignment data and preserves inventory, receipts, dispatch records, and historical warehouse labels.
5. Install the matching APK. With a new owner-created account confirm dashboard totals, camera, gun, manual entry, optional supplier, dispatch, quarantined return and inspection. Verify signed-out requests fail. Open the Downloads workbook in desktop Excel and check INWARD and OUTWARD. Check a signed release build as well as debug.
6. If cutover fails before commit, PostgreSQL rolls back the transaction. After commit, pause writers, preserve new movements and retry IDs, and restore the backup to a separate database. Reconcile post-cutover writes before switching back to the previous database and APK together.
