# Experimental offline Jet Lag planner

Build 445 develops this feature separately from the verified Build 444 stability checkpoint.
It is not production-ready or clinically validated. Do not merge into main before Build 444 passes
physical-device validation. The full [scientific rationale, benchmark and device checklist](../../docs/audits/jetlag-scientific-validation-20261209.md)
separates published findings, product policies, software tests and unverified human outcomes.

The original dated-ticket/itinerary/rest types and version-one itinerary format are retained. New
pure Swift components provide conservative sleep-based scheduling, previous-recommendation feedback,
age/safety gates, an isolated atomic travel document and shared widget/reminder policies. They have no
network, database, UI, Bluetooth or third-party dependencies.

The iPhone integration lives in `StrandiOS/Travel`, Plan → Jet Lag. It supports offline flight editing,
multi-city stays, independent DST-fold choices for each endpoint, manual travel-only sleep corrections,
optional flight/connection rests, day-by-day guidance and explicit travel JSON export/import. The new
Home Screen/Lock Screen widget reads the same immutable plan as the app. Local reminders cover a
rolling 48 hours; open NOOP at least daily and after sleep/travel changes to renew them. No background
task, location polling or network flight lookup is added.

Schedules are proposals, not measured circadian phase or predicted adaptation. Timed light is withheld
for uncertain/large shifts. Unknown age and children under 13 get itinerary/manual-rest support only.
Teenagers get no automatic phase shift. Adults must explicitly opt in to approximate light guidance.
The planner excludes caffeine recommendations even when an older document retained an opt-in.
The planner does not alter phone/strap alarms, existing health history, schema or `.noopbak` contracts.
Keep a separate travel export alongside the existing health backup.

When time allows, preparation starts up to 30 minutes before each sleep or planned rest. Earlier plans
could ask travelers to seek light while dimming the cabin or to eat during preparation. Meals and light
seeking now exclude the actual preparation intervals. Existing light safety gates and the 30-minute
minimum for light windows still apply. If several actions start together, the widget preview and
the current action use the same priority order. The schedule cache refreshes on upgrade while keeping
the existing wake targets for unchanged inputs.

The iPhone-only experiment deliberately does not add Android/macOS feature parity or alter shared
health analytics. New travel copy has English plus German, Spanish, French and Portuguese translations;
other languages fall back to English for this feature. Translation coverage is not a medical review.

```sh
swift test --package-path Experiments/JetLagPlanner
swift run --package-path Experiments/JetLagPlanner jetlag-simulate > simulation.json
```

The executable uses synthetic London–Singapore–Sydney–Adelaide–Manila–Singapore–London tickets.
It tests 1,680 daily recalculations across normal/disrupted travel, age groups and device zones, with
assertions for clock invariance, reopen idempotence, conflicting advice, buffers, reminder capacity
and offline snapshots. This is a software simulation, not a human circadian model or efficacy study.
Native controller/persistence/notification/resource tests live in `NOOPiOSTests/JetLagIntegrationTests.swift`.

The experimental iPhone workflow builds an unsigned IPA with Build 445 provenance. Re-signing is
required; physical installability, notification delivery, battery cost and signed data retention must
be checked on the iPhone 16 Pro. Build 444 source/artifacts remain separate and unchanged.
