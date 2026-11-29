# NOOP V2 — Release criteria

Status: proposed v0.1. Applies to fork release candidates after owner adoption. Existing upstream CI and validation remain mandatory.

## Before declaring a release candidate ready
- [ ] Confirm exact remote head, intended source diff, version/build and upstream/base lineage. Record run IDs and job outcomes for this SHA, not a previous revision.
- [ ] Inspect the actual selected workflow and required jobs. For the RyanBr selective iPhone workflow, require all applicable Python/repository, Android, Swift/source, macOS, iOS and IPA jobs; use exact job names from the workflow. Document any skipped tests, allowed infrastructure exceptions and their residual risk; a green wrapper is not proof its test suite ran.
- [ ] Compile relevant app targets, not just packages. Verify target membership, navigation, feature flags and reachable UI for every advertised feature; exercise negative and empty states.
- [ ] Run regression tests for pairing, reconnect/offload, offline usage, database migrations, backup/restore, imported data deduplication, source ownership and existing workflows appropriate to the change. Verify cross-platform calculations and migration parity.
- [ ] Review accessibility, safe areas, scrolling, loading and performance. Compare repeatable battery and responsiveness baselines when changed. Unmeasured improvement is unverified.
- [ ] For scoring changes, satisfy [validation protocol](docs/VALIDATION_PROTOCOL.md) and [science standards](HEALTH_SCIENCE_STANDARDS.md); unsupported experiments default off.
- [ ] Inspect the exact unsigned IPA and manifest: SHA-256, filename/size, source SHA, version/build, app/extension bundle IDs, entitlements and App Group identifiers. Compare with the actual installed RyanBr v12 source IPA and effective SideStore signing identity where available, not just assumed bundle strings. Preserve database/pairing compatibility. Never promise in-place update from unsigned metadata alone.
- [ ] Link the exact immutable artifact or release asset and its run; verify accessibility and freshness. Do not relabel older artifacts. Record any expiry or authentication requirements.
- [ ] Verify the actual signed update on a physical device with a safe backup and realistic previous data; confirm existing app is replaced, data and pairing survive, launch, core navigation and intended features work. Check relevant supported strap hardware. If unavailable, label as CI-verified candidate / physical-device validation pending, not fully validated stable. Do not require uninstalling an existing app as an update workaround.
- [ ] Record known limitations, severity, unresolved blockers, recovery instructions and rollback compatibility; owner accepts release scope. Data-loss, security, critical functional or integrity failures block stable promotion.

## Release labels
Prototype: isolated, no production assurance. Development build: implementation in progress. CI-verified candidate: exact-head CI and artifact checks passed; disclose physical-device or other gaps. Stable: all required gates including real device evidence passed. Never conflate these.

## Evidence record
For each release record source branch and commit, prior release, version/build, workflow and individual checks, test commands/logs, artifact URL/hash, signing/identity comparison, device/strap validation evidence (redacted), limitations, rollback and owner approval. No secrets or personal health datasets in repository logs.
