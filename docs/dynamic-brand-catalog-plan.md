# Dynamic Brand and Capacity Catalog — Implementation Plan

**Status:** Client implementation complete locally; catalog and inward RPC verified; remaining test and device verification pending  
**Baseline:** `main`, commit `2323623`, with existing uncommitted catalog and dropdown changes  
**Specification:** [Brand panel specifications](../brand_panel_specifications.md)

## 1. Objective

Make Supabase the authoritative catalog for panel and inverter brands, wattages, capacities, default selections, activation status, and DCR eligibility. An authorized administrator must be able to add a brand, add or remove a capacity, or change DCR eligibility in Supabase. Installed Android and iOS clients must receive these changes through their existing catalog refresh path without requiring a new app release.

The existing catalog schema already supports this objective. Complete and verify the current implementation before considering additional tables or a dedicated catalog management interface.

## 2. Catalog contract

Retain `public.brands` as the single authoritative catalog.

| Field | Contract |
| --- | --- |
| `id` | Existing stable database identity |
| `name` | Unique brand name used by existing inventory records and RPCs |
| `product_type` | Existing supported product classification (`PANEL`, `INVERTER`, or supported legacy `BOTH`) |
| `default_capacity` | A valid value included in the applicable capacity list |
| `dcr_wattages` | Panel wattages eligible for DCR |
| `non_dcr_wattages` | Panel wattages eligible for Non-DCR, or inverter capacities |
| `is_active` | Controls availability for new inward selections |

The administrator manages catalog entries through the Supabase Table Editor. Use the existing exact brand and capacity format to preserve compatibility with installed clients, saved drafts and server validation. Changes involving a new product category, new inventory attributes, or renaming brands referenced by historical stock require a separate design and compatibility review.

### Eligibility rules

| Selected capacity's membership | Result |
| --- | --- |
| DCR array only | Automatically select DCR and disable Non-DCR |
| Non-DCR array only | Automatically select Non-DCR and disable DCR |
| Both arrays | Permit switching DCR and Non-DCR while preserving brand and wattage |
| Neither array | Mark the specification invalid and require a valid selection before saving |
| Inverter | Show the brand's inverter capacities and use the existing inverter classification contract |

Panel watt picks show the unique union of the two arrays. The selected wattage determines availability of the pallet category controls. A category tap must preserve the selected wattage; a user may explicitly select another wattage from the same brand.

## 3. Implementation phases

### Phase A — Read-only audit and baseline

1. Review the current branch, staged and unstaged changes, catalog specification and numbered migrations 021–029.
2. Query the intended Supabase project for active catalog rows, existing constraints, grants, RLS policies, Realtime publication membership, and the current `commit_inward_batch` definition. Verify deployment state independently of repository migration files.
3. Check that defaults are valid, arrays contain unique consistently formatted values, brand names are unambiguous, and panel/inverter classifications agree with the approved specifications.
4. Identify any pending submissions or drafts affected by the catalog change before migration. Preserve their serials, inventory identities, and existing event IDs.

### Phase B — Database catalog update

1. Rehearse on a disposable or staging database using the existing schema and authenticated RPC contract.
2. Confirm Adani Solar uses DCR-only 535W, 540W, 545W and 550W, with 620W, 625W and 630W available in both categories.
3. Apply the existing pending migration `029_waaree_topcon_dcr_and_non_dcr.sql` if required. Waaree 535W, 540W and 545W remain DCR-only; 580W, 585W, 610W, 615W and 620W become eligible for both categories. Verify exactly the intended Waaree panel row was updated.
4. Compare APS, Rayzon Solar, Avaada and the inverter catalog with the approved specification. Preserve existing valid data and brand identities.
5. Check that active staff have read access, catalog mutations require authorized administrative access, and all new inward receipts are validated by the authenticated RPC. If the audit reveals missing catalog data validation, use a new numbered migration after 029 to enforce valid defaults, capacity formats, and eligibility arrays without rewriting historical records.
6. Preserve existing migrations and the acknowledgement-first retry path in `commit_inward_batch`.

### Phase C — Flutter catalog and UI

| File | Responsibility |
| --- | --- |
| `lib/data/models/brand_model.dart` | Parse catalog rows and derive available capacities and category eligibility from arrays |
| `lib/data/services/brand_service.dart` | Fetch active brands, maintain an immutable catalog snapshot, and cache the last successful result by project |
| `lib/features/scanner/continuous_scanner_view.dart` | Refresh on initial visibility, resume, Realtime notifications and the existing periodic fallback |
| `lib/features/scanner/scanner_stock_fields.dart` | Render database-driven brand and wattage options, and enable or disable category controls based on the selected wattage |
| `lib/features/scanner/state/continuous_scanner_cubit.dart` | Enforce the same eligibility and preserve brand/wattage on category changes; reset brand and capacity when switching product types |
| `lib/features/scanner/state/continuous_scanner_state.dart` | Derive receipt validity from the current catalog and apply one selected specification to the staged inward batch |

1. Reuse the existing model and service APIs. Production brand names, defaults and supported capacities must come from catalog data. Test and preview fixtures can contain synthetic catalog entries.
2. Complete the selected-wattage auto-lock behavior and remove any remaining automatic wattage replacement on DCR/Non-DCR taps.
3. Verify both DCR and Non-DCR controls remain accessible when changing from an inverter batch to a panel batch. Keep product-specific brand selection and capacities correct.
4. Reuse existing refresh coalescing and offline cache. Verify a background catalog update can be reflected within the existing Realtime or periodic refresh interval.
5. When a refresh invalidates an existing selection, keep the scanned serials and draft, explain the invalid specification, and require explicit reselection before a new save. Preserve the payload and event ID of an already prepared submission until the existing acknowledgement/rejection handling completes.
6. With no valid cached catalog on a fresh offline installation, show the existing unavailable or retry state and prevent invalid submissions. Once connectivity returns, refresh the catalog and allow normal selection.

### Phase D — Verification

| Scenario | Required result |
| --- | --- |
| Adani 545W | DCR locked; Non-DCR tap preserves 545W |
| Adani 620W, 625W, 630W | Both categories available; capacity remains unchanged on switch |
| Waaree 535W, 540W, 545W | DCR locked |
| Waaree 580W, 585W, 610W, 615W, 620W | Both categories available |
| APS 550W / 600W | DCR-only / both categories |
| Rayzon 545W, 550W | DCR-only |
| Avaada 720W | Non-DCR-only |
| New synthetic panel brand and capacity | Appears and follows category eligibility through the same client build |
| New inverter capacity | Appears for the matching inverter brand through the same client build |
| Catalog activation changes | Newly activated brands appear; retired brands disappear from new selections; historical stock remains readable |
| Catalog change during an inward draft | Serial tray remains intact; invalid specification requires explicit correction |
| Offline, reconnect and app resume | Cached catalog is usable, then refreshes when connectivity returns |
| Invalid or unauthorized submission | Database rejects the request without partial inventory writes |
| Retry of previously acknowledged event | Existing receipt acknowledgement is returned without duplicate stock movement |

Run `flutter analyze`, `flutter test`, the targeted solar panel specification and dropdown tests, and a release-compatible Android build. Exercise the same scenarios on the connected Samsung S24 and on an installed iPad build when available. Validate changes against disposable data; verify the release app's data preservation and existing outward, Excel and scanner flows.

### Phase E — Rollout and rollback

1. Record baseline catalog rows and the deployed RPC and policy definitions. Reconcile prepared submissions before the controlled rollout.
2. Apply the approved additive Waaree eligibility update to staging first and verify installed clients receive it without rebuilding.
3. Release client changes once if needed to correct selection and refresh behavior. Subsequent catalog-only additions use the existing schema and require only a database update.
4. Apply the verified catalog update to production after staging approval. Confirm database state, Realtime delivery, device selection and receipt validation.
5. For rollback, restore affected catalog values with a compensating update while retaining all historical stock and receipts. Before removing eligibility for a capacity, reconcile pending submissions and accepted inventory movements. Preserve app data and event IDs throughout the rollback.

## 4. Completion criteria

- Catalog additions and eligibility changes flow from Supabase to an existing installed client and can be selected and validated without a code change.
- The approved panel and inverter specifications match the deployed catalog.
- Locked categories cannot silently change wattage, and dual-eligible capacities retain their value when switching categories.
- Database authorization, receipt validation, offline drafts and retry semantics pass staging verification.
- Analyzer reports zero issues, automated tests pass, and device results or specific blockers are recorded.
- The final implementation report includes the branch, base commit, changed files, migration deployment status and test results.

## 5. Implementation checkpoint

- The selection logic derives available capacities and DCR locking from the active catalog. Invalidated selections show a persistent explanation while the draft remains intact.
- The specifications and migration 029 define the updated Waaree eligibility. The supplied catalog output confirms five active panel brands and four active inverter brands, all matching the recorded capacity and eligibility lists. No existing numbered migration has been rewritten.
- The deployed inward RPC was initially missing catalog validation. Migration 030 restores the existing validation contract, and the owner-supplied definition confirms the update.
- [Catalog preflight](../database/tests/brand_catalog_preflight.sql) audits live catalog rows, constraints, grants, policies, Realtime membership, and the inward RPC definition without writes.
- [Catalog contract rehearsal](../database/tests/brand_catalog_contract.sql) uses disposable fixture data to verify that a new brand is usable, a removed eligibility rejects new receipts, and previously accepted receipts retain their retry acknowledgement. The transaction rolls back.
- The Flutter regression suite includes synthetic future panel and inverter brands, product switching, and a catalog change that invalidates a draft without changing its serials.
- The owner reports running migrations 029 and 030 and the catalog contract script. Catalog rows and the RPC definition were verified from supplied output. The contract test result, grants, RLS policies and Realtime publication result were not supplied for independent confirmation. Flutter testing and device verification remain pending because the SDK lockfile and device access are unavailable in this session.
