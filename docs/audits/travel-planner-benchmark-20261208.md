# Travel planner benchmark — 8 December 2026

This is a source/capability comparison, not a measured clinical, battery or user-experience benchmark.
NOOP reference: `Experiments/JetLagPlanner` at baseline `bee33258`. Aura reference: exact tag
[v12.2.3](https://github.com/gdorgian/aura/releases/tag/v12.2.3), commit `55918b41`, and its release
notes. The tag exposes README, images, license/notice and SideStore metadata, not planner source.
Its unsigned IPA is approximately 852 MB; binary inspection or decompilation is not used to infer an
algorithm. The owner's quoted release notes match the published Travel section.

Timeshifter references: [product](https://www.timeshifter.com/jet-lag-app) and
[support](https://www.timeshifter.com/support/jet-lag), retrieved 8 December 2026. Product claims
below are attributed to their publisher; no Timeshifter app, proprietary algorithm or device plan was
executed. The live Aura website is general product context, not exact-v12.2.3 implementation evidence.

| Capability | Existing NOOP experiment: source verified | Aura 12.2.3: published claims | Timeshifter: published claims |
| --- | --- | --- | --- |
| Adaptive scheduling | None; an injected instant resolves Now/Next. Rest is manually selected | Plan rebuilt from the user's nights each morning | Circadian Time and Practicality Filter; pre-travel adjustment and short-trip options. Wearable-driven daily rebuilding not established |
| Multi-leg itinerary | Ordered connected flights, explicit dated endpoints, connection windows; rejects invalid order | City search/destination clock; multi-leg/stopover semantics not established | One-way, return, complex multi-city and unlimited stopovers |
| Clock correctness | Absolute instants plus named time zones; rejects DST gaps, requires repeated-hour choice, handles half-hour folds/date line | Destination sky/time claimed; edge-case handling unknown | Itinerary editing supported; exact DST algorithms unavailable |
| Light exposure | No computed exposure/avoidance advice | Light actions claimed | Individually timed light and light avoidance central to advice |
| Sleep | Validated optional flight/connection rests; no body-clock estimate | Sleep guidance based on nights claimed | Sleep/naps within circadian and practical constraints |
| Coffee/meals | None | Coffee and meal actions claimed | Caffeine guidance; optional melatonin described. Meal scheduling not established by inspected pages |
| Widgets | No planner widget | Release mentions a Stacks widget and fasting Live Activity, not a jet-lag widget | No jet-lag widget verified in inspected material |
| Notifications | No planner notification scheduling | No jet-lag notification semantics established | Advice notifications and permission controls documented |
| Offline/preservation | No network dependencies; versioned JSON, validated import, atomic replacement; corruption/version errors preserve existing file | General on-device claims and expanded backup coverage; planner-specific offline behavior untested | Offline operation not established by inspected pages |

## Consolidation and implementation decisions

Keep one clock/itinerary domain: `Planner.swift`, `Timeline.swift`, `ItineraryStore.swift`. Do not
replace validated persistence or put travel data into the health schema to obtain a quick UI route.
The existing Now/Next resolver is clock-aware, not an adaptive circadian engine. A civil UTC-offset
difference, nightly HRV or a short wearable sleep history cannot by itself establish biological phase.

After core hardware acceptance, the first integration should be a small editor/timeline in the existing
Plan area, using a local city/time-zone catalogue and the established saved document. It must expose
leg, city, date, zone and offset without changing ticket instants when the phone's zone changes.
Replanning must validate the whole edited journey before atomic replacement, preserve the last valid
plan on failure, and explicitly mark/remove invalidated user rests after a delay rather than silently
moving them. Multi-day stays and independent trips require an explicit model decision: the current
connected-flight model should not be advertised as arbitrary multi-city circadian planning.

Adaptive recommendations need a separate, versioned, testable model with input coverage and an
explicit insufficient-evidence result. Test schedule stability with missing nights, timezone changes,
late sync and cancelled flights before considering nightly rebuilding. Light advice requires a
validated circadian model and held-out evaluation; copying Aura marketing copy or Timeshifter's
proprietary plan is not validation. Keep user-selected rest usable when adaptive evidence is absent.

A later widget should read a small atomic snapshot of the same Now/Next result, carrying plan
revision, clock zone and stale status; it must not run BLE or independently calculate guidance.
Notifications should be opt-in, scheduled from absolute instants, keyed by plan revision/event, and
cancel obsolete pending requests after edits. Test denied permission, Focus/Summary, duplicate
scheduling, timezone/DST changes, relaunch and offline delivery. Notification delivery is best effort;
travel advice must not silently alter the existing phone/strap wake alarm.

## Acceptance scenarios before planner promotion

Use synthetic itineraries with fixed expected UTC instants: London→Singapore→Sydney, New York DST
spring gap/fall fold, Lord Howe half-hour fold, Auckland→Los Angeles date-line crossing, a delayed
connection that invalidates a rest, and a cancelled leg. Existing package tests cover a subset of these
clock/storage cases; this document does not claim the complete scenario matrix has executed.

For each, verify ordering, elapsed time, city/zone labels, rest fit, Now/Next at exact boundaries,
invalid-edit rollback and reopening saved data with networking disabled. Then test actual iPhone
relaunch, large text/VoiceOver and an in-place signed upgrade with a verified backup. Compare products
on the same itinerary and dates only when their actual plans are available; until then record feature
gaps without inventing efficacy rankings or adaptation-day estimates.
