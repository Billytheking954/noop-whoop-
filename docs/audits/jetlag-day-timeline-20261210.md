# Jet Lag day timeline and repeated Brisbane window

## Source and scope

The workspace initially contained no repository. The connected `Billytheking954/noop-whoop-`
repository's default `main` (`526c142`) contains no Jet Lag UI. This change uses the latest
travel integration branch, `integration/travel-foundation-20261210`, at
`0eb9e4ecb75910d96e064c2342ef0a883f72e80e`. Changes are on `codex/jetlag-day-timeline`.

This is a presentation change. No planner calculation, document schema, controller persistence,
notification delivery, widget snapshot or health-data path changes. The new portable helper
resolves calendar selection, interval overlap, local event clocks and recommendation state.

## Reproduction and diagnosis

`DayTimelineTests.testRepeatedBrisbaneWindowReproducesConservativeTeenPolicyWithoutChangingInstants`
reproduces exactly **05:46–14:16 Australia/Brisbane** on multiple predeparture days:

- London to Brisbane departure 12 December 2026 10:00 UTC, arrival 13 December 04:00 UTC.
- Now 10 December 10:00 UTC; one six-hour sleep ending 10 December 04:16 UTC.
- Teen settings, preferred sleep eight hours, cautious mode enabled.
- The duration policy adds half an hour after recent sleep below the age minimum: 8.5 hours.
- Teen settings deliberately apply no targeted schedule shift. The anchor remains 04:16 UTC
  and is advanced by 24 hours per proposal. This is a proposal, not measured adaptation.
- `targetPlace` chooses the destination of a connected journey within three days before departure.
  The old UI formats both endpoints using that target zone for every recommendation. Thus
  19:46–04:16 London becomes 05:46–14:16 Brisbane, even while the traveler is still in London.

The repeated clock is reproducible policy behavior plus misleading target-zone presentation.
There is no evidence here of corrupted UTC instants or a reason to shift them cosmetically.
Adult mode applies bounded daily adjustments; the regression checks that difference. No-data
mode uses the preferred wake fallback rather than manufacturing a measured body-clock phase.
Unknown age and under-13 modes continue withholding automatic sleep guidance. One sleep record
is insufficient for targeted light, which remains withheld under existing eligibility checks.

No user travel export or private sleep inputs were supplied. This fixture demonstrates a concrete
cause matching the reported times; it cannot establish that the user's saved age, inputs or history
match it. A different age/configuration requires examination of the existing export before attributing
its repeated clock to a defect. The numerical planner is unchanged.

## Presentation behavior

- Today is selected on entry, follows midnight until the user explicitly selects a date, and has
  a return-to-Today button. Horizontal dates and a native calendar cover the entire itinerary,
  current forecast and retained recommendation history, including dates without guidance.
- Browsing days use one visibly named itinerary-local zone at the present instant. Recommendation
  membership uses half-open calendar-day overlap, not wake dates or fixed 24-hour increments.
- Overnight actions appear on both overlapping days, with full original boundaries. Endpoint dates
  appear when different from the selected date. Local ground zones come from tickets; in-flight
  endpoints use destination time with an explicit flight label. Offset changes show both clocks.
- IDs and absolute times are unchanged. Identical history IDs are deduplicated against current advice.
  Superseded history is marked Previous recommendation, never presented as a fresh action.
- Now, Upcoming, Ended, Completed, Skipped and Update needed are textual states. Ended is not evidence
  of completion. Recorded feedback takes priority. Stale forecasts cannot show a current action.
- Journey controls and preferences, reminders, imports/exports, manual corrections and ticket/rest
  editors live under Journey & settings. Detailed guidance and existing safety/age notes remain under
  Guidance & safety, and individual detail disclosures retain action-specific warnings. The main view
  retains the uncertainty, cabin-safety and drowsy-driving warnings and the age gate explanation.

## Verification

Portable tests cover today/default selection, every itinerary date, clamping, empty days, chronological
order, overnight overlap, exclusive midnight ends, history deduplication, current/completed/skipped/
ended/stale/previous state, London–Brisbane clocks, date-line selection, and 23/25-hour DST days.
The existing package suite also covers persistence, notification UTC triggers, widget validity,
recalculation continuity and pediatric safeguards.

Validation on the task computer: all **61 JetLagPlanner tests passed** with Swift 6.0.3 on Linux;
`doc_comment_lint.py`, `i18n_audit.py --ci HEAD` against the integration base, and `git diff --check`
passed. The two changed native Swift files also passed an iOS-target syntax parse; this does not
type-check SwiftUI or link the iPhone app.

The task computer is Linux, without Xcode or an iPhone Simulator. Native SwiftUI compilation and
visual iPhone verification are **pending**, not established by portable tests. `JetLagLayoutTests`
adds isolated iPhone-hosted screenshot attachments at 320×568, 390×844, 430×932 and accessibility text,
plus an assertion that rendering does not rewrite the saved document. Run the iPhone-hosted suite
and inspect these attachments on macOS, especially the horizontal selector, long zone labels,
calendar sheet and secondary editor navigation. Use `docs/BUILD.md` for the supported Xcode commands.
Do not treat these unexecuted attachments as visual evidence or release approval.

## CI follow-up

[Run 48521477748](https://github.com/Billytheking954/noop-whoop-/actions/runs/48521477748)
on commit `4d6c1d4` built the iPhone app and passed all 339 iPhone-hosted tests, including
`JetLagLayoutTests.testDayTimelineIPhoneLayoutAttachmentsPreserveDocument`. Package, Android,
parity and Python tests also passed. The native build/test portion previously pending above is
therefore established for this revision; visual inspection of the attachments remains pending.

The unsigned archive was skipped because the localization gate failed: implicit `travelText`
defaults were interpreted as the default catalog by the static checker. All affected keys already
had translations in `JetLag.xcstrings`. The follow-up makes the `JetLag` table explicit on literal
calls, preserving runtime localization behavior. The exact CI check against `be094234552cc9238587a2d82560e9c54922270b`
passes locally after this correction. A fresh workflow run must pass before an IPA is available.
