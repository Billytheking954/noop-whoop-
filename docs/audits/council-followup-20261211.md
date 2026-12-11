# Engineering Council follow-up — 11 December 2026

Baseline: `45a31d09d24731bdee770b082c9a46c31ae55640` (`fix/jetlag-local-dates`, draft PR 81),
based on the existing build 459 integration. Follow-up work is isolated on
`fix/council-followup-20261211`; main is not the implementation baseline and must not be merged
or replaced as part of this work.

## Independent review and implementation decisions

The Engineering Council independently reviewed navigation/responsiveness, travel guidance/delivery,
and sleep evidence. The review reused the existing audits and implementations rather than initiating
another broad redesign or replacing the planner.

| Priority | Finding and decision |
| --- | --- |
| Back/exit access | `LiquidTodayView` metric links constructed destinations outside the typed `TabRoute` path. Route these through the existing sourced-metric destination so the shell's navigation ownership applies consistently. Retain existing destination and sheet dismissal owners. |
| Narrow-screen operation | `SleepTimeEditor` imposed a 360-point minimum width, exceeding a 320-point viewport. Remove the fixed minimum without replacing the editor or its design tokens. |
| Dates, Today and overnight guidance | PR 81 already implements recommendation-zone local-day membership, overnight carryovers, exclusive end boundaries, date-line-aware Today and stable explicit day selection. Reuse it; do not create a second date resolver. |
| Shared timings | Recommendation persistence already normalizes whole-second instants, and planner/widget/reminder text shares the existing interval formatter. Keep this source of truth. |
| Caffeine exclusion | A stored `usesCaffeine = true` could still generate caffeine guidance even though a false preference hid it. Suppress caffeine generation, archived advice and delivery regardless of that legacy value; preserve the Codable field for older documents. |
| Explicit timed guidance | Existing sleep, stay-awake, light and meal intervals are reused. The reminder allowlist omitted meal and stay-awake intervals; include these authoritative actions rather than deriving independent times. |
| Release validation | Reuse the successful travel-integration workflow and its archive/identity gates. The follow-up increments the build counter to 460 and adds the isolated branch trigger; a prior passing run does not validate the new source. |

The Council challenged the assumption that restoring a visible navigation bar alone fixes every
route: a link outside the shell's path can bypass that ownership. It also challenged treating a
user preference as sufficient caffeine exclusion and treating visible meal/stay-awake cards as
proof that reminders include them. These are concrete follow-up defects rather than reasons to
replace existing navigation or schedule calculations.

## Sleep and awake-time investigation

The previous investigation in [sleep-consolidation-20261205.md](sleep-consolidation-20261205.md)
remains applicable. Available repository fixtures include protocol golden frames and paired RR
captures, but no identified affected-night database, continuous HR/RR/gravity recording, independent
wake diary or PSG reference was found. These fixtures cannot establish why approximately 43 minutes
awake was reported against approximately two hours remembered, or locate the remembered 03:00–04:00
interval in that night.

`SleepStagerV2` suppresses positive cardiac wake evidence when adjacent motion is absent or quiescent.
Quiet waking can consequently lack sufficient positive wake evidence, particularly with sparse WHOOP 4
motion. A persisted V1 selection and the separately opt-in motion-aware refinement are also relevant
configuration checks. The latter shrinks existing waking under its gates; it is not a remedy for
missed quiet waking. These are documented limitations and investigation candidates, not a diagnosis
of the unavailable recording.

Existing fixes already reset Viterbi transitions across missing epochs and require contiguous epochs
for sustained sleep onset. Shared `SleepRecordAccounting`/`SleepEvidenceSummary` already deduplicate
and clip intervals and preserve unknown coverage without inventing awake time or timed awakenings
from totals-only imports. Do not duplicate these implementations or tune thresholds to resemble a
consumer wearable. No new confirmed physiological calculation defect was established by this review.

Use the existing read-only `Tools/SleepBench` and `Tools/SleepPSG` evaluation paths when a matched
recording/reference becomes available. Required inputs are the affected date and named timezone,
selected source, original and edited bounds, complete HR/RR/gravity data, stored stage intervals,
classifier/refinement settings and independent remembered-awake intervals. Another wearable's stage
estimate is a comparison, not physiological ground truth. A classifier change requires held-out,
varying-reference evaluation under the repository's artifact-validation guidance.

## Preservation and acceptance boundaries

This follow-up targets iPhone navigation and the existing experimental Swift travel planner.
It does not authorize changes to BLE acquisition, historical sensor records, database schema,
physiological thresholds, app/group identity, backup contracts or SideStore signing identity.
Android has no equivalent experimental planner implementation to update; retained Android checks
must still be reported separately from planner behavior.

Automated validation must be recorded against the actual pushed product commit, with the complete
expected CI roster, retained test results and the inspected unsigned IPA manifest/checksum.
Package tests establish package behavior; native simulator compilation and hosted tests establish
additional app behavior. Neither establishes physical iPhone, strap or signing behavior. Final
results and artifact evidence are to be appended after those operations complete.

Physical acceptance remains separate:

1. Export and verify the installed app's backup. Re-sign through the existing SideStore identity and
   update in place; compare oldest/newest history, selected nights, manual edits and HealthKit grants.
2. Check back/exit controls on each tab, pushed metric, nested route and sheet, including 320-point
   width, large Dynamic Type, scrolling content and screen rotation where supported.
3. Compare the same sleep, stay-awake, light and meal action across planner, widget and reminder.
   Check overnight dates, flight boundaries, destination timezone changes, DST folds and Today after
   browsing another date. Confirm caffeine is absent even in a previously caffeine-enabled document.
4. Edit or delete the plan, relaunch offline and verify stale widget/reminder actions are replaced or
   cancelled. Confirm actual notification delivery with device permission and Focus settings recorded.
5. Verify live WHOOP HR, history sync, Bluetooth out-of-range recovery, background/locked operation
   and offline historical access. A simulator pass is not a radio or battery measurement.
6. Replay the affected sleep night only when its original recording/reference is available. Until
   then, report sleep-stage/quiet-awake accuracy as unresolved, with no physiological improvement claim.
