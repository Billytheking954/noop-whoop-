# Travel reliability, build 461

## Starting point and recovery

The last all-green travel build was 460, commit `2826926b9bc65e1f07c3525efb27d96f62b9c75f`, [run 48852242638](https://github.com/Billytheking954/noop-whoop-/actions/runs/48852242638). Its unsigned IPA SHA-256 is `9119158c3f61c9fb75abe993caf582d8f5feda1e2d535e4c1249008eca3d0f51`. Keep the tag `checkpoint/build460-before461`. The in-progress backup at `0089ed35a` is incomplete and superseded by the product commits on `fix/travel-reliability-20261212`. Do not use that snapshot as a release.

[Physical feedback for 459](build459-physical-fixes.md) reports passing history, background sync, metric screens, gestures and offline use on **448**. [The 460 council review](council-followup-20261211.md) left device acceptance open. No matched raw sleep/wake reference, power trace or signed device was available in this iteration. Keep the app installed, verify the existing health backup and export the Jet Lag plan separately before considering an update. A source checkpoint cannot restore user data or guarantee a safe downgrade.

## Independent review and decisions

### History offloads

The Apple Backfiller used a full frame parse to recognize metadata on the main actor. It decoded a normal type-47 frame twice more off the main actor, once for extraction and again for reject selection. The new path rejects non-metadata candidates with the existing family-specific type peek. Every potential boundary still receives full validation. Extraction and archival now share the same indexed verdict in the detached task. The Kotlin extractor consumes raw bytes and does not use this Swift array. Its protocol and storage behavior are unchanged.

The raw archive must succeed for rejected bytes before the trim cursor advances. A mixed good/corrupt replay for both families injects archive failure, a second END, and a retry. Session replacement and forged-metadata tests also pass in a local harness that uses the actual state machine with a test store. No changes to command cadence, live subscriptions, reconnects, low-battery or empty-offload backoff, bonds, databases or backup formats.

From `Packages/WhoopProtocol` run `NOOP_OFFLOAD_BENCHMARK=1 swift test -c release --filter testOffloadDecodeWorkload`. One Linux Swift 6.2 process-CPU comparison used 600 batches of 50 records per family, one corrupt frame in each batch.

| Family | Original path, seconds | Shared verdict, seconds | Same workload checksum |
| --- | ---: | ---: | ---: |
| WHOOP 4 | 0.535 | 0.212 | 89,400 |
| WHOOP 5 / MG | 0.706 | 0.292 | 118,800 |

A separate synthetic 30,000-frame replay per family against compiled build 460 varied headers, CRCs, truncations, layouts and diagnostics. Encoded streams and rejected bytes compared equal. WHOOP 4 produced 28,854 HR rows, 28,854 RR rows and 848 rejects. WHOOP 5 produced 28,472 of each row type and 985 rejects. These measure host processing only. To investigate strap drain, compare matched firmware, charge state, capture settings, wear and workout periods, disconnections, offload sizes and elapsed time. Record phone energy separately. No evidence here justifies slowing sync or changing capture defaults.

### Sleep and scores

- Imported totals already included the last edit. Using the immutable detected key as the previous bed time reapplied the same delta. An eight-hour night with 60 awake minutes lost another 30 minutes on a second save. The editor now carries the selected session, clips against its effective bounds and keeps the original key. A known source cannot fall through to an unrelated computed row at the same onset. Rows without a source retain the legacy lookup.
- A partial hypnogram ending before the saved wake used to fill a missing tail as awake even on a shortening. Swift and Kotlin now preserve that gap when stages survive. Tests cover shorter, unchanged and extended wake times. Explicit extension still counts the added tail as wake. Existing all-wake fallback for zero surviving segments remains. These edit semantics cannot locate quiet wake within a summary or validate automatic sleep staging.
- The classic dashboard could show the last experimental oxygen value on an unrelated day. Both Apple layouts now prefer measured data, label a previous measurement on Today and allow only a selected-night estimate with the preference enabled. The unverified label stays visible. No new optical calibration or scoring input.
- Keep the existing Effort duration correction and recovery formulas. The engine's internal Effort confidence still counts the overnight window even when a separate day series is supplied. No display caller currently reads that field. Revisit with a consumer and matched day coverage before interpreting it as a user-facing quality label.

### Offline Jet Lag

- A London to New York test exposed advice to seek light until 01:00 after dimming was due at 00:30. A manual in-flight rest allowed lunch through preparation. Exclude preparation from meal and light-seeking windows, preserve light safety gates and refresh the schedule cache without advancing wake targets.
- Use one priority order for actions starting together. Preview previously selected hydration when the live action was stay awake. A widget with no location evidence now keeps the clock range without guessing the final destination.
- Cancel obsolete Jet Lag requests by both identifier and trigger before replacement. Injected scheduling failure previously left an old lead-time alert alive. Preserve valid imminent alerts and unrelated alarms. Caffeine advice stays excluded, including legacy opt-ins.
- Three new planner regressions failed on 460 and passed after correction. All 74 package tests and 1,680 synthetic daily recalculations passed locally. A separate 216-document upgrade comparison retained wake trajectories and sleep/rest intervals while refreshing the input keys. No clinical shift efficacy or actual Focus delivery is inferred.

## Verification boundaries

Local runs included 829 protocol tests with one optional raw optical corpus skip, 2,197 analytics tests, 11 standalone Kotlin reclip tests and extracted notification, display and persistence checks. The Linux analytics build used snapshot-enabled SQLite and a temporary overlay replacing one unavailable localized String initializer in StoreWriteBarrier. The store on the product branch is unchanged. The persistence harness used in-memory SQLite without raw restaging and exercised repeat saves, a same-onset collision and disappearance of the selected source.

Check the matching candidate run and IPA manifest before installation. The simulator's synthetic file retention probe cannot verify a signed upgrade. Reuse the same SideStore account, signing identity and App Group. Verify historical counts, manual corrections, background reconnect, long sync, offline relaunch, widget refresh and reminder delivery on the physical phone.
