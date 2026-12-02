# Jet lag planner experiment

First implementation slice: an offline Swift core that turns dated ticket times into an ordered
itinerary, separates elapsed time from local clocks, and checks whether a user-selected rest
window fits a connection or flight. A Now / Next state reports the current travel phase, the
next flight time and any optional rest blocks. All sample data are synthetic. This package is not linked to NOOP and
does not change the current app or release workflow. No network, data storage, or dependencies.

## What we took from the reference

[Timeshifter's product overview](https://www.timeshifter.com/jet-lag-app) and [support guide](https://www.timeshifter.com/support/jet-lag)
emphasise the next action, plans specific to individual legs, and practical alternatives when a
plan changes. This experiment follows that information hierarchy. It does not reproduce their
algorithm, predict adaptation, or replace their individually timed circadian guidance.

## Council decision

1. **Clock safety first:** resolve each endpoint in its own named time zone. Store absolute
   timestamps separately from display labels. Reject skipped hours and ask which occurrence of
   a repeated hour the user means. Never infer duration by subtracting clocks.
2. **First iPhone screen:** editable legs and optional rest blocks, a clear next event, and explicit
   date, city, and clock labels. Show a destination clock alongside the local clock without moving
   the event. Keep the familiar screen usable at large text sizes and with VoiceOver.
3. **Keep guidance flexible:** use chosen sleep windows, with a fallback if travel changes or the
   user is too tired for the plan. Civil time difference is not a circadian-phase estimate.
   No calculated bright-light schedules, supplements, scoring, syncing, or reminders in this slice.

Next: build the standalone SwiftUI itinerary editor and timeline, then verify offline relaunch,
large text and VoiceOver on iPhone. Decide on NOOP integration only after that test.

Run the package tests from the repo root:

```sh
swift test --package-path Experiments/JetLagPlanner
```

General background: [NHS jet lag guidance](https://www.nhs.uk/conditions/jet-lag/) and
[CDC Yellow Book](https://www.cdc.gov/yellow-book/hcp/travel-air-sea/jet-lag-disorder.html).
