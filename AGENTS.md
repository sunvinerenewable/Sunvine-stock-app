# Sunvine Scanner Bridge

Start with the full reading list in [README.md](README.md). Read every project Markdown document and applicable agent instruction in full before implementation. Identify the goal, current stack, relevant write path and any conflict with the task. Surface conflicts for owner resolution.

## Working agreement for all coding agents

- Keep replies short in Hindi, Hinglish or English. Use bullets for steps and tables for comparisons. Write code, identifiers, comments and project documentation in English.
- Reuse existing shared components, contracts and utilities for repeated behavior. Keep single-use logic local. Edit only the files needed for the requested outcome. Avoid duplicated snippets, dead code, unused helpers and unrelated cleanup.
- The term “polytiling” awaits an owner definition. Leave this item open until clarified.
- A task request authorizes routine local inspection, scoped edits and verification. Ask for explicit approval only for critical operations under docs/guardrails.md. Critical grants cover their stated scope and duration in every execution mode.
- Apply the [critical-operation policy](docs/guardrails.md) in every interface, including delegated tools. Leave Git writes to the owner. Use the current branch when the owner requests it. Otherwise the owner prepares a development branch for implementation and merges through a reviewed pull request into main.

## Migration boundaries

- Trace the affected scan from capture through local storage, network submission and acknowledgement. Identify whether Express or Supabase handles it. Preserve queued scans, client event IDs, retry semantics and compatibility with installed Android clients during cutover.
- Preserve serial case and leading zeros. Scope serial uniqueness to organization and brand. Confirm source warehouse and availability before dispatch. Treat offline outward scans as provisional. Keep returned stock quarantined until inspection.
- Validate authorization and tenant scope at the API or database policy boundary. Keep privileged credentials out of browser code, Vite settings, Android assets, logs and fixtures.
- Add a new numbered SQL migration for schema changes. Keep existing numbered migrations intact. Use disposable data for validation. Production migrations, seed execution, live workbook writes and deployments need explicit authorization for the target.
- For a change of database, framework, authoritative write path or sync strategy, record the decision and cutover/rollback plan in docs/architecture.md and obtain project-owner agreement before implementation.
- Keep changes within the requested scope. Report branch, base commit, checks run, failures and untested device or migration paths. Preserve unrelated edits.
