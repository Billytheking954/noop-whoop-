# Jet Lag local dates and recommendation instants

Base: `39c7dabe` on `integration/build448-20261210` (project build 459).
The default branch has no Jet Lag planner. No app version or release number is changed.

The day browser previously intersected advice with midnight boundaries in the traveler's current
zone, while cards displayed the recommendation's own zone. An overnight destination interval
could therefore appear under a different date from the one on the card. Date selection now compares
each recommendation against calendar-day boundaries in its stored itinerary zone. Day buttons
represent date labels; Today uses the current itinerary clock (destination while flying), and an
explicit selection retains its year/month/day when that clock changes. End boundaries are exclusive.
The date selector's range also includes the local dates printed on cards.

Cards label continuations while retaining completion/current status. Intervals always show their
start date and show the end date when crossing midnight. City labels replace routine UTC offsets;
clock-change intervals retain zone abbreviations to distinguish repeated hours. Widget and
notification formatting uses the same helper. Disabled caffeine is filtered from archived display
as well as the existing plan/history recalculation path.

Recommendation construction and legacy decoding normalize to whole seconds, preserving legacy
IDs for feedback. Notification generation uses that stored start directly. This removes independent
notification rounding without changing the sleep trajectory, wake targets, debt adjustment,
phase-shift bounds, light policy, boarding/landing buffers or the minimum available sleep duration. Automatic sleep
opportunities shorter than three hours now say Sleep rather than Optional rest: they already came
from the protected sleep span and already excluded stay-awake guidance. Explicit user rests remain
Planned rest. No physiological validation is claimed by these software tests.

Validation: Swift 6.0.3 on Linux, `swift test --package-path Experiments/JetLagPlanner`: 70 tests pass.
Coverage includes local overnight membership before/during/after travel, midnight-exclusive ends,
DST folds/gaps, date-line Today boundaries, archived caffeine hiding, legacy timestamp decoding and
identical persisted/widget/reminder instants. Source hygiene and diff-scoped localization checks pass.
Native iPhone compilation and hosted tests require the GitHub macOS runner; Linux package tests
alone do not establish that the SwiftUI app builds or that notifications physically deliver.

CI note: the generic app workflow's target-graph assertion rejects this experimental branch before
compilation. The dedicated Jet Lag workflow also has a package preflight pinned to Build 444,
while the integration base already changes protected files beyond that revision. These inherited
gates are not relaxed here. The native simulator job is independent of those preflights. An initial
localization failure for the new carryover label was fixed by explicitly naming the JetLag table;
the diff-scoped localization check then passed against the PR parent.
