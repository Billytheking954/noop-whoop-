# Build 463 integration candidate — 12 December 2026

Status: source integration candidate only; not released, tested or physical-device verified.

- Common successful ancestor: `6d4445171f3a29de2dd07f670998d6ebc1a7709b` (Build 461 CI run 48916572838).
- Sleep ownership / Undo branch: `649fbc8c2506c0f645355580d2a21c91a120d890` (run 48918855039 failed).
- Compact Jet Lag branch: `a9360fe2dacdd1bd270d9275c2e80b5277fb5754` (iPhone app-build run 48983607378 passed).
- Last documented green physical fallback: Build 460, `checkpoint/build460-before461`, `2826926b9bc65e1f07c3525efb27d96f62b9c75f`.

The two sets of changed paths are disjoint. The integration preserves the sleep candidate tree and copies the exact four changed blobs from the compact Jet Lag branch, with both source commits as parents. Only the integration workflow trigger, build number and this record are additionally changed. Existing release, source-protection and parity gates are retained. No main merge or release publication is intended.

## Open blockers

Run 48918855039: source/package and Android jobs passed; Python repository acceptance failed twice and derived parity refresh was rejected; iPhone simulator cancelled; IPA skipped.

- Existing `AutoWorkoutDetector.sameActivity/5#1` disposition is present but checked-in authority/baseline do not match current source.
- New Swift storage helpers `sleepDeletionRecord/2#1`, `readSleepDeletionRecord/3#1`, `deleteSleepSessionIfUnchanged/1#1`, and `restoreDeletedSleepSession/1#1` need explicit source-level review and exact typed dispositions where warranted.
- Previously used single-session accessors `sessionMotion/2#1` and `sessionSleepState/2#1` now appear test-only; resolve obsolete API or use an appropriate genuine shared implementation rather than fabricating production callsites or waiving the gate.
- Regenerate reviewed snapshots using repository tooling, verify exact candidate SHA, and rerun all required checks before packaging.

Physical acceptance still requires same-identity SideStore upgrade, health backup and Jet Lag export, data retention, pairing, real strap sync and drain, sleep accuracy, timeline, widget, reminders and offline relaunch. No new strap commands, firmware, scoring changes or data migration are introduced by this merge. Copilot upstream findings remain hypotheses, not fork defects.
