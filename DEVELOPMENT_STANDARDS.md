# NOOP V2 — Development standards

Status: proposed v0.1. Supplements [AGENTS.md](AGENTS.md), [contributing](docs/CONTRIBUTING.md), [build](docs/BUILD.md), [iOS](docs/IOS.md) and upstream BLE, security, license and parity contracts.

## Start every session with evidence
Record the repository, exact remote branch/head, local checkout and dirty state, relevant CI run/jobs, latest artifact identity and known blockers. Identify ongoing work and preserve it. Inspect the actual implementation and trace the relevant data/UI/build path before changing it. Do not restart an audit already supported by current evidence; re-check stale facts. If access or tools are missing, say so.

## Working method
- Keep a protected verified release ref. Use narrowly scoped feature or documentation branches from an identified base; isolate experiments and high-risk changes. Never force-push, overwrite unrelated work or merge a stale branch blindly. Keep changes reviewable.
- For substantial features: proposal and alternatives -> evidence review -> isolated prototype -> owner approval -> integration -> regression and device validation -> release. Small fixes use proportionate review, not needless ceremony.
- A council is an explicitly labelled set of review perspectives: product/design, health science, architecture/privacy, performance and adversarial QA. Record concrete objections and their resolution. Do not invent independent reviewers or imply separate agents ran unless they actually did. Unresolved high-risk findings block promotion.
- Prefer existing abstractions and design tokens. Maintain canonical data paths and avoid duplicate calculations, competing timers or navigation trees. Follow Swift/Kotlin parity and the existing parity ledger; no unexplained divergence.
- Protect BLE commands and sync under the upstream safety contract. Respect SQLite migrations, backup/restore, HealthKit/Health Connect permissions, deduplication and source ownership. Do not delete user data or change installed app identity to fix a build.
- Instrument performance locally where appropriate: compare launch, UI responsiveness, background activity, database/query cost and battery on repeatable workloads. Batch work, cancel obsolete tasks and avoid per-sample UI invalidation. Do not claim an optimisation without measurements. No telemetry.
- Add meaningful regression cases, including real feature entry points, target inclusion, feature flags, state transitions, persistence and negative cases. Generated projects follow project.yml; use upstream toolchain and CI commands.

## Promotion gates
Labs must be isolated, labelled and default-off when included; no changes to stable scores, sync, storage or network behaviour while disabled. Owner approval precedes promotion of major designs/new experiments. Development changes require a reviewed diff and relevant exact-head checks. Stable release requires [release criteria](RELEASE_CRITERIA.md). These lanes do not require multiple install identities.

## Handoff
Provide Done / In progress / Blocked / Unverified, exact commit and branch, tests with outcome, artifacts with provenance, owner decisions required, rollback/checkpoint and a concise next action. Never equate source presence, a successful upload or a package-only build with usable device functionality. Do not claim physical-device testing without evidence.
