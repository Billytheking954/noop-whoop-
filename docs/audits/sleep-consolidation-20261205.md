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
