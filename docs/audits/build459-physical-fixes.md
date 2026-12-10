# Build 459 physical feedback fixes

Base/recovery: Build 448 ca992ed9a45be527bcc6e2e6177b0c5a021d7ccd,
remote tag checkpoint/build448-before459. Existing integration branch; no merge to main.
Build 448 physical passes supplied by the user: history, WHOOP/background sync,
Charge/Effort/Stress, five tabs/swipes, chart tap/scrub and offline operation.

## Implementation and causes

- Navigation roots hid the system bar without explicit restoration at all pushed routes.
  Pushed routes and sheet hosts now restore it. Opaque navigation surfaces keep scrolling
  text from competing with exit/back buttons. Existing per-sheet dismissal owners remain.
- Planner inferred a local display clock while widgets/notifications displayed the schedule's
  target clock. Schedule advice now splits at flight departure/arrival boundaries and owns its
  local zone and flight flag. All three surfaces use TravelTimelineClock.range with both dates
  and explicit UTC offsets (including a repeated-hour transition).
- Today browsed origin time during a flight while action rows used destination time. The
  day calendar now follows the same in-flight destination convention. Today clears selection
  and follows the current day rather than retaining a stale selection.
- Caffeine false suppressed encouragement but still emitted avoidance advice. Never now removes
  both kinds and archived caffeine entries. The preference remains false by default and is
  presented as Never. Nonadult and light safety gates remain.
- Reminder triggers previously had an implicit 15-minute lead for sleep. Sleep preparation is
  now a separate 30-minute action; reminders fire at their own authoritative interval starts.
  UTC triggers, bounded capacity, cancellation and imminent-request retention remain.
- Practical intervals add awake/no planned naps, meals and regular water while excluding
  sleep/rest and boarding/landing buffers. They are suggestions subordinate to medical dietary
  needs, tiredness and crew instructions. Sleep hours and light safety gates are retained.
- Recommendation cards use smaller padding and collapsible explanatory details. The horizontal
  date strip is lazy. Widgets prioritize sleep preparation and meals above background hydration.
- Schedule calculation/validation moved from the main actor to the existing document-store
  actor, preserving FIFO persistence/delivery and avoiding CPU work on the UI thread.

## Validation boundaries

The workflow gates a fresh unsigned arm64 Release archive on package, source, tooling,
localization, native simulator and retained Android checks. New package regressions cover
caffeine removal, local zone/segment ownership, meals/wake versus sleep exclusion, exact
reminder instants and a measured schedule-generation workload. Existing overnight/DST/date-line,
widget persistence, delivery reconciliation, chart and upgrade checks remain enabled.

No physiological classifier thresholds, health DB schema, BLE transport, Charge/Effort/Stress
formulas, bundle IDs or App Group were changed. Existing sleep accounting already deduplicates
intervals, excludes contradictory/unknown time and avoids inventing wake locations from imported
totals. The reported missed/incorrect physiological stages remain unresolved without a matched
raw recording and reference sleep/wake evidence; this build must not be described as proving
sleep-stage accuracy. CPU timing is not a physical battery measurement. Device energy profiling,
visual acceptance, notification delivery under Focus and signed SideStore upgrade retention
require physical iPhone testing. The exact CI run/artifact and downloaded manifest/checksum are
the release evidence for the built commit, not this source document.
