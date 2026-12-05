# Sleep consolidation audit — 5 December 2026

Baseline: `76d6883e58833e2e8d5304f6b0e9c428e943b8d0`, branch
`rebuild/ryanbr-noop12-selective-sleep-v3-20261202`. Its 2 December workflow
`46935688263` succeeded and produced an unsigned IPA. That result does not validate this candidate.

## Feature comparison

| Capability | Existing Sleep | Sleep V3 | Decision |
| --- | --- | --- | --- |
| Night navigation and sleep window | Present; integrated editing and navigation | Separate sheet, captured night array | Keep existing navigation and live model |
| Asleep and stage durations | Present | Same stored records, independently re-counted | Share one accounting implementation |
| Stage timeline and selection | Multiple existing chart styles; brief wakes retained | Another chart and selection state | Keep familiar charts |
| Overnight HR | Existing source-scoped buckets, filtering and gap handling | Same data, extra chart | Keep existing HR chart |
| Trends, typical ranges, debt, naps, edits | Present | Mostly absent | Preserve existing functions |
| Wake-bout list and longest bout | Not explicit | New presentation of existing timed stages | Add expandable detail beneath existing chart |
| Unknown time and stage coverage | Partial-coverage notes, limited accounting | Explicit accounting | Promote after regression verification |
| Evidence/source and limitations | Scattered notes | Clear explanation | Add expandable evidence detail |
| Better wake detection | Same detector | No independent detector | Do not claim improved detection accuracy |

## Confirmed calculation problems

1. The legacy stage decoder clipped onset but not the edited end. The merged page summed duplicate
   records, while V3 normalized overlaps. The candidate clips each fragment's two bounds and uses
   `SleepRecordAccounting` plus `SleepEvidenceSummary` for one result.
2. The old daily rollup treated gaps between fragments as awake, while the page/V3 treated them as
   unknown. The candidate keeps unclassified time out of both asleep and awake, withholds whole-window
   efficiency and the derived Rest score when coverage is incomplete, and applies the same policy to
   edited-day recomputation. Stage totals do not turn missing sensor data into waking.
3. Daily scoring could use a supplied efficiency inconsistent with the supplied hypnogram. The
   candidate derives it from the same clipped, deduplicated stage evidence used by the page.
4. V3 discarded valid totals-only fragments in a mixed night. The shared resolver preserves validated,
   non-overlapping untimed totals without inventing their timeline positions or wake bouts. Contradictory
   overlaps stay unknown. Timestamp-free imports cannot locate awakenings.
5. Missing data must not be displayed as 100% efficiency. A complete totals-only record can still have
   a valid efficiency even though its stage timing is unknown.

The whole-pass scoring watermark is versioned to request a fresh recent-window calculation after an
update. This does not rewrite sensor records, change app identity or add a database migration. Historical
cached/provider daily values outside a recomputed window require separate consistency verification.

## Wake-time investigation

The reported roughly 43 minutes awake versus roughly two hours remembered is not resolved by this audit.
There is no identified raw recording of the affected night in this checkout. Its date, timezone, selected
source, effective edited bounds, raw HR/RR/motion, stored stage intervals and classifier configuration
are needed for a replay. Compare the remembered 03:00–04:00 interval separately from whole-night totals.

Code-level candidates, not a diagnosis of that night:

- `SleepStagerV2` caps positive cardiac wake evidence when motion is missing or quiescent. Quiet waking
  can therefore lack positive wake evidence.
- The app defaults to V2 only when `noopExperimentalSleepV2` is unset; a saved preference can select V1.
  The API's `analyzeDay` default is not evidence of the recipe used on the affected device.
- The separately opt-in `noopMotionAwareWake` refinement only shrinks already detected wake into light
  sleep under its stable-posture/motion gates. Its default is off. If enabled, compare its before/after
  intervals as well as the original classifier output; it is not a remedy for missed quiet waking.
- Sparse-motion handling, transition smoothing and session/fragment selection may omit or relabel
  wake periods. Older persisted stages can already contain filled gaps; a presentation change cannot
  reconstruct the original observations.
- Edited bounds, duplicate records and the old gap policy can produce inconsistent readouts even when
  the underlying labels have not changed.

No classifier thresholds, inferred extra waking, sensor acquisition or HealthKit writes are changed.

## Rollout and validation

Work stays on a development branch. Keep `SleepV3View`, its resources and the comparison seam while
validating the consolidated page. Remove its ordinary navigation entry only after the replacement's
regression suite and native build pass; retain a development-only comparison route. Do not delete the
experimental implementation during this change.

Regression coverage includes both edited bounds, duplicate and contradictory intervals, unknown gaps,
complete/incomplete imports, mixed timed/untimed fragments, invalid totals, daily/page agreement, and
incomplete-night scoring. Existing graph, nap, edit, backup and iPhone safety tests remain required.
Native layout, Dynamic Type, selected historical nights, sync refresh and actual device migration must
be reported separately from unit-test results.

Scope: iPhone and shared Swift used by iPhone. Android is unchanged by the user's established project
scope; its earlier accounting policy is not represented as updated or cross-platform identical.


## Follow-up review

The first candidate (`f59b8b2`) passed package tests and native compilation, but its iPhone
regression run failed one exact duration assertion: 500 recorded seconds became
500.00000000000006 after a seconds → minutes → seconds round trip. The correction retains timed
seconds directly and combines untimed import totals only at the accounting boundary.

The Today-hosted stage detail still fell back to today's daily efficiency or to asleep divided by
classified time when the selected night had incomplete evidence. It now uses the same selected-night
resolver as Sleep and the development comparison, including the evidence disclosures. This prevents a
historical or partly recorded night borrowing today's efficiency.

Stage coverage now includes valid totals-only fragments. Previously a mixed night could report less
coverage than its own classified totals implied. Missing/rejected records leave the known window
unclassified; a fractional-second shortfall cannot be rounded into complete efficiency, and an
oversized import cannot be rounded into an admissible window.

A further mismatch came from the established leading-fragment policy: Sleep omitted a brief,
essentially sleepless pre-onset fragment, while daily and edited-day aggregation retained it. That
policy now lives in the shared accounting helper; all three paths use its onset. Genuine first sleep
episodes of at least 20 minutes remain included. Edited-day selection also used a different ranking: asleep totals could promote a long daytime nap
above a fragmented main night that Sleep and `analyzeDay` selected by its real bounds. When exact ends
are supplied, edited-day accounting now calls their same bounds-based group selector. The legacy
compatibility path remains for callers without ends. Existing onset, nap, confidence, result-change and
read-window regressions are also wired into the iPhone test target.

The V3 comparison route is retained in Debug builds, alongside its implementation and resources.
Release navigation uses the consolidated Sleep page. The change remains on the development branch;
its native regression results are recorded below. No experimental functionality is deleted, and no
staging thresholds have been tuned to resemble another wearable.

## Wearable comparison protocol

The user reports that an Apple Watch Series 7 showed less deep sleep than WHOOP; a Garmin Fenix 6
is also available as a possible comparison device. Neither consumer stage estimate is ground truth.
Matching WHOOP or Garmin is not a physiological accuracy test.

For a useful comparison, the same wearer must use both devices simultaneously on several nights.
Keep original exports and timezone/UTC offsets, device models, fit, source and classifier settings,
manual edits, sync completeness and a brief diary of remembered awakenings. Do not substitute another
person's night or shift clocks to make stages align. Compare sleep onset, final wake and remembered
awake intervals before interpreting stage disagreement. Report coverage and unknown intervals; separate
a wake-time error from an error in total awake duration. Compare the existing classifier against an
experimental candidate on held-out nights, with special attention to quiet waking and false awakenings.
A staging-accuracy claim needs an independent reference such as PSG with expert labels, rather than
agreement between two consumer wearables. A full classifier rewrite is not justified by the reported
inter-device difference alone.

The repository already contains `Tools/SleepPSG`, including a port-consistency check and per-stage
precision/recall/F1 and stage-fraction reporting against PSG data. Extend that evaluation path before
commissioning another staging implementation. No PSG dataset was supplied or physiological comparison
run in this task; passing the tool's regression suite only verifies its implementation consistency.


## Other duration readers aligned

The history learner also contained an independent `span × efficiency` calculation and substituted
90% efficiency when none was stored. Its duration now uses the same record accounting when stage data
exists and excludes incomplete records. Records with no stage JSON can retain an explicitly stored,
finite legacy efficiency in range; missing efficiency no longer invents a history point. Longest-block
selection and habitual timing are preserved, and an incomplete main block cannot silently become a
nap-derived history point. This aligns duration accounting without changing the sleep-need formula or
classifier. The existing finished-night test and two new cases are included in iPhone regression CI.

Nap debt credit also used the older onset-only decoder. It now resolves each nap through the shared
record accounting, honoring both edited bounds and deduplicating timed rows. Invalid totals cannot
credit more sleep than the nap's window. Two regressions pin edited duplicate segments and oversized
nap totals; the nap row's elapsed clock window remains a distinct, unchanged display value.

## Final verification

Product source: `56f3fd40dcf9af2ceb3de0c52aca7ba56d5d9600`, on development branch
`work/sleep-consolidation`, also retained by remote checkpoint tag
`sleep-consolidation-backup-20261205-56f3fd4`.

| Check | Result |
| --- | --- |
| Native shared-app and iPhone compilation | PASS |
| Shared-app regressions | 2,334 tests; two intentional skips; zero failures |
| iPhone regressions | 140 tests; zero failures |
| Swift packages/tools | All 11 CI jobs passed, including 2,183 analytics, 34 SleepPSG and 13 SleepBench tests |
| Python repository/tool checks | 342 tests passed against final product source |
| Decoder checks | 234 tests completed, one intentional skip, no failures |
| Upgrade identity/migration checks | PASS |
| Localization, doc-comment lint and diff whitespace | PASS |
| Seeded native Sleep capture | Dark/light screenshots captured and inspected |

[Final native run](https://github.com/Billytheking954/noop-whoop-/actions/runs/47583294446)
passed against the exact product source above. The
[package/tool run](https://github.com/Billytheking954/noop-whoop-/actions/runs/47580499898)
passed against `320171c`; package/tool sources were unchanged by the subsequent app-only fixes.

Regression verification also exposed a backup-test path comparison that depended on the spelling of
macOS temporary-directory symlinks. It now compares the exact resolved recovery file and still verifies
its database contents. Screenshot capture is a separate CI step that boots the selected simulator and
installs the built app explicitly; it does not assume XCTest's simulator clone remains available.
The derived inventory was refreshed through the guarded authority-migration flow against `f59b8b2`,
with exact Swift-only dispositions for the new accounting helpers.

The captures establish that the existing hero and navigation remain recognizable. They are Debug
captures, so the retained V3 comparison entry is visible; Release navigation excludes that entry.
The captures cover the initial viewport, not expanded evidence disclosures or a complete accessibility
review. Light-hero contrast, Dynamic Type, historical-night interaction, sync refresh, actual device
upgrades and physical strap/HealthKit behavior remain separate manual checks. No physiological accuracy
claim follows from these tests or synthetic captures. Original records from the affected night are
still required to investigate missed quiet waking.

The experimental implementation remains available in development. No classifier rewrite, threshold
adjustment, sensor-record migration, production HealthKit change, merge to main or release publication
was performed. A full source/Git backup and resume instructions were saved after major checkpoints,
with a final restore check and verification evidence retained alongside the work.
