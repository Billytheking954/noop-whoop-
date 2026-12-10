# Build 448 integration and physical acceptance

This is an isolated unsigned physical-test candidate, not the formal signed V2 release.
Main, previous builds and existing recovery branches are preserved.

## Source integration

Foundation: PR #80 (`2297cbaba7a16541827d72ac004862563a4a8dc6`), which contains
PR #79 (`ba18a4882c57a2596ac8f340c064941ba54754a7`). Merge ancestry retains both.
Merged simplified timeline `0c3c56bb8` and chart touch improvements `e52861f8f`.
The candidate retains Today, Sleep, Trends, Plan and More with the consolidated Sleep view.

Targeted independent reviewers inspected actual chart hierarchy/touch ownership, Jet Lag
intervals/reminders/widgets, and integration/release integrity. Confirmed fixes include
full-size empty overview chart hit targets, exact selected accessibility readings, and
shared elapsed-duration presentation for planner/widget. Regression coverage includes
native tap/horizontal-pan/tab-retention and vertical-scroll/edge-navigation tests, and
DST duration tests. No new physiological formulas, BLE commands or schema changes.

## Automated release evidence

The branch's Travel integration candidate workflow gates a fresh physical-iPhone Release
archive on package, source, localization, tooling, native iPhone and retained parity checks.
The IPA contains source SHA/run provenance; packaging verifies build 448, version 12.0.0,
arm64, one app plus the required widget, unchanged bundle identifiers and App Group,
ZIP integrity and upstream identity compatibility. The downloaded manifest/checksum and
GitHub run are authoritative for the exact built SHA and test outcome.

## Required physical iPhone acceptance (not yet run)

- Back up existing data; re-sign with the existing SideStore identity and install as an update.
  Confirm history, settings, pairing and widgets survive. Unsigned identity comparison alone
  cannot establish the installed signature or successful data retention.
- Confirm Today | Sleep | Trends | Plan | More; tap/reselect tabs, scroll and navigate back.
  Scrub charts horizontally, scroll vertically from charts and edge-swipe outside charts.
- Tap and drag Today live HR, overview/detail timeline, Sleep and Trends and other applicable
  charts. Confirm visible marker, recorded timestamp, value/unit, no invented missing data,
  smooth scrubbing and no accidental day/tab navigation.
- Test WHOOP initial connection, radio loss/reconnection, background and foreground sync,
  historical sync and existing Charge/Effort/Stress/Recovery/Sleep values.
- Offline, inspect Jet Lag daily timeline/day selector, settings/itinerary edits, durations,
  local/target zones, airport transitions and DST. Confirm actionable widget advice matches
  planner intervals and reminders fire/cancel correctly with acknowledgements and edits.
- Check HealthKit permissions, widget refresh, background behavior, responsiveness and battery
  drain over a representative day/night before travel. No physical PASS is implied by CI.

SpO2 and physiological algorithm redesign remain deferred.
