# Repository controls

## Agent permissions

| Operation | Approval boundary | Enforcement and status |
| --- | --- | --- |
| External network | Default deny. Obtain explicit destination, purpose and duration approval before using shell tools, browsers, connectors, package managers or child processes. Maximum 30 minutes per grant. Stop at expiry and request a fresh grant. | Requires an owner-controlled launcher or egress proxy with automatic expiry. Enforcement across clients is unverified. |
| Terminal and files | Describe command or bounded batch, working directory, write paths and expected effects before execution. An approved time window only covers its stated scope. Request separate approval for a new hard task, such as installing dependencies or building a container. | Launcher must gate command execution and restrict writable paths. Repository-wide client coverage is unverified. |
| Git | Owner performs all Git writes, including staging, commits, branch changes, resets, pushes and hosted mutations. Read-only inspection is allowed within an approved step. | Protect Git metadata and withhold writable remote credentials across CLI, IDE and connectors. Local hooks cover only selected operations. |
| Database | Default read-only. A write requires explicit approval naming target, operation and scope, including indirect calls via Express, Supabase, scripts or startup. Owner performs direct deletions manually. | Use read-only roles and restrict writable credentials and authenticated app sessions. Runtime role coverage is unverified. |
| Production | Obtain target-specific approval for migrations, seeds, live workbook writes and deployment. | Owner controls production credentials and deployment permissions. |

### Proposed critical-operation audit

A trusted launcher should record requests and decisions for critical actions in an append-only `hook.lock`. Record timestamp, agent, action, target, scope, approval reference, expiry where applicable, decision and execution outcome. Redact secrets and sensitive payloads. Agents should have read-only access to the log and its policy. This audit mechanism is planned. Verify blocked, approved and expired requests in each supported client before claiming enforcement.

## Owner setup in a clone

Use Node 24 and Git. Run `git config --get core.hooksPath` first. If it lists existing team hooks, integrate these checks with them before switching paths. Run `npm run hooks:install` once per clone. On Unix, the installer sets both hooks executable. When first adding the hooks to Git, use `git add --chmod=+x .githooks/pre-commit .githooks/pre-push` to preserve executability for other clones.

The pre-commit hook rejects commits on main, changes to existing migrations and staged additions of local databases, environment files or common credential files. The pre-push hook checks destination refs and rejects updates or deletions of main. Use a development branch and open a PR. Use `npm run guard:staged` to inspect staged changes manually.

CI checks every tracked path at the proposed merge result, the migration diff from the PR base, and the scanner buffer proof of concept. These filename checks cannot identify credentials pasted into ordinary source files. The scanner test uses simulated keystrokes. For scanner UX changes, also follow docs/scanner-hardware-tests.md.

## Enforce at the hosted repository

Once the workflow has run, configure a GitHub ruleset on main requiring a pull request, an independent approving review, dismissal of stale approvals and the status check `scanner-guardrails`. Block force pushes and deletion. Keep agents off the bypass list and give deploy credentials only to a separately approved deployment environment. Review changes to workflows, hooks, policy scripts and agent instructions as carefully as application changes.

Markdown guides agents with repository context. Git hooks operate in configured clones and can be bypassed. Remote enforcement depends on GitHub settings and credential permissions. A maintainer should verify enforcement with a disposable PR before relying on it.
