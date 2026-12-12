# Build 462 sleep-owner candidate — 12 December 2026

## State and recovery

- Resume base: `d932940ba519d0e1c1bbb2b22dbaab3abb4e8b9b` on `backup/travel-461-resume-20261212`.
- Last documented green rollback: Build 460, tag `checkpoint/build460-before461`, `2826926b9bc65e1f07c3525efb27d96f62b9c75f`.
- Source candidate: `b7bd43de418cf4a164267e8b2caf91e0f5e76053` on `fix/travel-462-sleep-owner-20261212`.
- Build 461 run 48916572838 targets `6d4445171f3a29de2dd07f670998d6ebc1a7709b`, not the resume base. At last check the Python/localization, Android and parity derivation jobs passed; Swift and iPhone jobs were still in progress. No 461 IPA had been verified.
- No personal phone data is contained in these Git references. Keep the pre-update health backup and Jet Lag export separately.

## Change and release gates

Source inspection confirmed that SleepView passed timestamps and Repository searched computed sources first, regardless of the editor's selected source. Undo also removed the marker before attempting a restore. The candidate passes the selected record, rejects stale/unknown owners, captures all row columns including raw JSON tracks, conditionally deletes the unchanged record in a transaction, and restores atomically without overwriting a replacement. Tombstones still precede deletion; failed deletes remove only a newly added marker and Undo leaves pre-existing markers intact. The edit source list now follows the retained-history read list, and restaging reads the chosen source rather than another strap.

Regression tests are added in SleepImportedTimelineTests. They have not yet been executed in native Swift/Xcode. This is a validation candidate, not a release. Android already deletes by device/start; no Android formula, schema, BLE command or backup format changes. The Apple changes implement owner-specific behaviour; the atomic conflict/rollback details require review against Android before cross-platform claims.

The existing dismissal list is intentionally time-only and shared across sources. Its cap/rollback behaviour and concurrent replacement handling need tests. Verify that all callers use the selected-owner API and that source-level/parity gates pass. If parity derivation differs, review its snapshot before updating the checked-in baseline, do not bypass it. Verify all six candidate jobs, exact SHA, archive and IPA SHA-256, upgrade identity against 460, and native widget. Do not label the candidate travel-ready based on compile success.

## Deliberately not changed

No new strap commands or BLE cadence, no firmware changes, no changes to physiological formulas or model thresholds. Previous synthetic offload CPU reductions are host-side work only, not battery evidence. Quiet wake remains a known limitation; the paired PSG benchmark is not personal ground truth. Existing Jet Lag advice excludes caffeine. Estimated SpO₂ routing and SleepBench findings remain open pending source review. Physical signed upgrade, pairing retention, real strap drain/large offload, sleep accuracy, notification delivery and offline behaviour require on-device tests.
