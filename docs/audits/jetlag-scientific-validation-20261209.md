# Experimental Jet Lag: scientific rationale and validation report

This report distinguishes published circadian findings, conservative product policies, software
verification and unverified physiological effects. It does **not** clinically validate NOOP's planner.
Build 445 is a separate experiment; Build 444 remains the stability checkpoint. No main merge or
production-readiness claim is permitted before Build 444 passes physical-device acceptance.

## Protected baseline and scope

The development branch starts at verified product/test commit
`a1969937639a79115bae3eee25ed4506c797e569`, Build 444. Annotated tag
`stability/build-444-verified` points there. The original IPA's SHA256 remains
`f87abe1be0651ab999bdee9692f20d9ef82637aa4cc26ae89d9199d7fe274000`.
The original source worktree and release folder are separate from the experiment. A complete Git
bundle and original artifact checksum inventory are retained in `/workspace/backups/build-444-protected`.
GitHub rejected creation of an enforced tag ruleset with HTTP 403; the tag and backup are verified,
but server-side immutability is **not** established. No tag rewrite/deletion is part of this task.

The experiment retains the iPhone app name, bundle/widget/group identities, database schema,
`.noopbak` settings contract, WHOOP protocol, BLE/reconnection/offload logic and existing analytics.
No AI, telemetry, location polling, background task, flight service or network dependency is added.
The new travel document is separate from the health database and has explicit export/import.
This is an iPhone-only experiment: Android/macOS integration and cross-platform travel-document
interchange are not claimed. Existing shared health values/formulas are unchanged.

## Verifiable comparison

Retrieved 9 December 2026. This is a source/capability benchmark, not a clinical or competitive
efficacy trial. Proprietary binaries/algorithms were not copied, decompiled or inferred from screenshots.

| Capability | NOOP baseline and this experiment | Aura 12.2.3 | Timeshifter |
| --- | --- | --- | --- |
| Evidence | Local source, executable simulations and native tests; exact final revision in build manifest | [Exact release](https://github.com/gdorgian/aura/releases/tag/v12.2.3), tag commit `55918b4168887da8b2d036cbddb57c80d020a884`; public distribution repository, no planner source | [Product](https://www.timeshifter.com/jet-lag-app) and [support](https://www.timeshifter.com/support/jet-lag); publisher documentation |
| Adaptation | New sleep inputs, edits and skipped/completed recommendations trigger local recalculation; proposed schedule, not measured biological phase | Release says plans are “rebuilt from your nights every morning”; algorithm and accuracy unverified | Individual circadian/practicality/pre-travel guidance claimed; wearable-driven daily adaptation not established by inspected pages |
| Journey | Connected, dated multi-leg flights, long stays, onward flights, manual rests; explicit endpoint zones and fold choices | Destination city/time and light/sleep/coffee/meals claimed; multi-leg edge cases not established | Complex multi-city/stopover support and flight editing documented |
| Advice | Sleep opportunities, ordinary-light/low-light windows with uncertainty gates, optional habitual caffeine and cutoffs; no medication dosing | Light/sleep/coffee/meals are release claims | Light exposure/avoidance, sleep/caffeine and optional melatonin described; no proprietary schedule reproduced |
| Offline | Creation, editing, recomputation, review, import/export and pre-scheduled local reminders use no network | General on-device claims; planner-specific offline editing not tested | Support explicitly says an existing plan works without internet, while creating/modifying it needs internet |
| Widgets/reminders | One shared saved plan for Home Screen/Lock Screen widgets and local reminder replacement; iOS delivery remains device acceptance work | Exact release does not establish jet-lag-specific widgets/reminder semantics | Notifications and permission controls documented; widget support not established |
| Scientific validity | Transparent approximation with explicit fail-closed policies; no trial or biomarker validation | No public algorithm/validation evidence established by this review | Published scientific foundations and product claims are not evidence that NOOP is equivalent |

The upstream NOOP checkout at `2a1de7609843b095505274ad6fc811757210be80` contains
`CircadianEngine.planShift` and an estimate-only `BodyClockCard(estimate:)` in Health. Its dormant
one-hour/day light/sleep heuristic is not integrated into this experiment. Pooled HR/cosinor is not
used as a measured circadian phase. The original clock/itinerary/rest model and v1 document contract
are retained; no parallel itinerary engine or health-scoring model is introduced.

This corrects the previous benchmark's uncertainty about Timeshifter offline access. It does not
establish that Aura/Timeshifter handle a specific DST/date-line case or produce clinically correct
advice for this user. No installed competitor app or proprietary plan was executed.

## Scientific sources and what they support

| Source | Supported finding | Limit of application |
| --- | --- | --- |
| [CDC Yellow Book: Jet Lag Disorder](https://www.cdc.gov/yellow-book/hcp/travel-air-sea/jet-lag-disorder.html) | Travel direction, individual variability, gradual pre-travel sleep changes, timed light, strategic sleep and caffeine timing matter | Average delay/advance rates are not individual predictions; advice must reflect uncertainty |
| [Eastman & Burgess, 2009: How To Travel the World Without Jet lag](https://pmc.ncbi.nlm.nih.gov/articles/PMC2829880/) | Light before/after the biological temperature minimum can shift phase in opposite directions; approximate Tmin/wake relationships and large-shift difficulties | A sleep-derived proxy is not measured CBTmin/DLMO. Broad windows and a margin do not prove correct timing in an individual |
| [AASM practice parameters, 2007](https://pmc.ncbi.nlm.nih.gov/articles/PMC2082098/) | Published clinical context for circadian rhythm disorders, strategic sleep and timed interventions | Dated practice parameters, not a validation of this app or a current personalized prescription |
| [CDC: About Sleep](https://www.cdc.gov/sleep/about/index.html) | Teenagers generally need 8–10 hours; adults need at least 7, with age-specific ranges | Minimum opportunity is not sufficient sleep for every person; pediatric sleep needs vary substantially |
| [Drake et al., 2013: Caffeine effects on sleep taken 0, 3, or 6 hours before going to bed](https://pmc.ncbi.nlm.nih.gov/articles/PMC3805807/) | Caffeine can impair sleep even six hours before bed under the studied conditions | Studied dose/design do not prove a universal safe cutoff. NOOP gives no dose and uses a more conservative eight-hour product policy |
| [FDA: Spilling the Beans—How Much Caffeine is Too Much?](https://www.fda.gov/consumers/consumer-updates/spilling-beans-how-much-caffeine-too-much) | Individual sensitivity, age, pregnancy, medication and medical factors matter; caffeine is unsuitable as routine encouragement for children | NOOP does not calculate a personal safe dose or override clinician advice |
| [Apple: scheduling a notification locally](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app) | Notifications can be scheduled locally with explicit triggers and authorization | A scheduled request is not proof of physical delivery through Focus, permission changes or OS policy |

The HTML/text snapshots and retrieval hashes are retained alongside the experimental evidence.
Two initially guessed source URLs returned 404 and are not used as evidence. No credential, personal
sleep data or external clinical service was used in research or simulation.

## Transparent experimental policies

1. **Recorded sleep is an uncertain input.** The core selects recent main sleep intervals, rejects
   invalid/future samples, avoids counting nearby in-flight sleeps as independent nights, and keeps
   recording zones explicit. Cached pre-travel zones stay unknown; stay zones are inferred from the
   entered tickets, not reconstructed or observed by GPS. Manual travel-only corrections take priority.
2. **Proposed timing has bounded changes.** Adult schedule changes are capped at 45 minutes earlier
   or 60 later per proposed day; cautious/older-adult mode uses 30 minutes. These are conservative
   engineering limits, **not** validated adaptation rates. A new actual sleep is the primary anchor;
   a small bounded contribution from the previous proposal prevents needless discontinuity. Without
   a new night, the existing proposal is continued without claiming that the body followed it.
3. **No precise phase measurement.** The light heuristic uses a sleep-based timing proxy 3.75 hours
   before proposed waking, informed by the review's broad 3–4.5-hour example. Ordinary-light/low-light
   windows stay three hours away from that proxy crossover and exclude sleep and travel safety buffers.
   This does not establish light dosage, actual solar availability, biological phase or effectiveness.
4. **Fail closed under uncertainty.** Timed light requires an explicit adult/older-adult opt-in,
   three stable recent nights in one known zone, low observed timing spread and fresh sleep evidence.
   It is withheld for normalized clock shifts of eight hours or more and after skipped light advice.
   The thresholds/margins are product safeguards, not clinically validated safety cutoffs. In particular,
   a UK–Sydney jump does **not** receive a fabricated precise light-response schedule from sleep alone.
5. **Protect sleep and age needs.** Adult/older-adult opportunities are at least seven hours, teenagers
   at least eight, with a default eight-hour preference and an additional half hour after insufficient
   recent sleep. Travel can shorten actual opportunities; the UI states this. Unknown age and children
   under 13 receive ticket/manual-rest support, not an automatic sleep/light/caffeine schedule. Teenagers
   receive no automatic phase shift or caffeine encouragement. No alarm is moved or armed.
6. **No caffeine prescription.** Encouragement is optional only for confirmed adult habitual users
   who affirm suitability and enable experimental guidance. Older adults/minors/unknown age do not
   receive it. Sleep cutoffs use eight hours; no dose, stimulant, supplement or melatonin schedule is
   given. Pregnancy, sensitivity, medication, eye/psychiatric conditions and clinician concerns are
   reasons to leave experimental guidance off. They are not diagnosed by this app.
7. **Adherence is not adaptation.** Completed/skipped actions are retained and acknowledged reminders
   are not re-posted. Skipped light pauses targeted timing for a day. Completion never implies a
   measured physiological shift. New sleep, flight changes, settings and day changes rebuild future advice.

Short connections are treated as transit, not destinations for immediate full adaptation. Onward
flights and long stays select the next relevant destination. Sleep opportunities exclude 90 minutes
before departure, the first flight hour, the last flight hour and 90 minutes after arrival; short
connections are excluded. These practical buffers are editable-ticket safeguards, not airline facts.

## Clock, storage and delivery contracts

- Ticket endpoints are resolved independently from full civil date/time and named IANA zones.
  DST gaps are rejected; each endpoint can choose either occurrence of a repeated hour, including
  Lord Howe's 30-minute fold. Intervals, rests and notifications use absolute instants. Display-zone
  changes do not move a flight. Calendar day selection uses the destination zone, not 86,400-second
  local-day assumptions. Proposed sleep duration is elapsed time across DST.
- The v1 itinerary format stays readable. Travel settings/inputs/advice/history/feedback live in a
  separate versioned JSON document, validated before atomic replacement. Corrupt/unknown versions
  cause visible errors and preserve bytes. They never reset or migrate the health database. A corrupt
  source clears published travel advice/reminders so stale advice is not silently continued.
- Travel export/import includes the isolated document. `.noopbak` remains unchanged; therefore a
  **separate travel export is needed** in addition to the existing complete health backup. Imports
  disable reminders until explicit re-enabling. No automatic file upload or account is added.
- The app, widgets and reminders consume the same immutable plan. Widgets have saved boundary
  timelines and never open SQLite, call a network service or run circadian calculations. Stale/expired
  snapshots ask the user to reopen NOOP. OS refresh budgets can delay visual refresh.
- Foreground/cache-change hooks coalesce identical sleep/day/zone inputs. There is no new background
  task, live HR subscription, dedicated background timer or location polling. Visible screen clock updates
  do not recompute the schedule. Snapshot writes/reloads are deduplicated.
- Up to twelve owned local reminders cover the next 48 hours, with a conservative aggregate pending
  budget and reserved room for other reminders. UTC calendar triggers preserve instants across timezone
  changes. Reconciliation removes only obsolete `noop.jetlag.` requests, preserves other alarms,
  avoids sleeping periods and never prompts for permission on passive refresh. Failures are visible.
  **Open NOOP at least daily and after changes** to extend this rolling reminder horizon. No app can
  guarantee physical notification delivery or wake itself daily without OS cooperation.
- Itineraries are bounded to 24 flights/180 days; the local advice horizon is rolling, up to 42 days.
  This is not a live airline delay service. Enter changes manually, review date/time settings, and
  recheck tickets after government timezone-rule changes. Stored ticket instants are preserved.

## Final verification status

Verified product/test source: `7119c6a3244a54d1d830c56e4451d57ed614f34c`.
[Primary CI run 48321503495](https://github.com/Billytheking954/noop-whoop-/actions/runs/48321503495)
completed successfully: repository/tools, source/packages, iPhone simulator and unsigned iPhone Release
archive. [Draft PR 76](https://github.com/Billytheking954/noop-whoop-/pull/76) remains separate from main.
Later evidence-only edits to this report change no product/test input or archive source.

| Area | Final status and evidence |
| --- | --- |
| iPhone build and hosted regressions | Completed: 324 tests, zero failures, all 38 expected classes including 15 new Jet Lag integration tests. Saved XCTest ZIP CRC/SHA256 verified; its retained log independently confirms 324 unique passes and preservation of all baseline classes. Simulator evidence only |
| Planner and journey simulations | Completed: 50 pure tests and 1,680 recalculations; Linux/macOS simulation outputs are identical |
| Package/shared-tool regressions | Completed: all 11 suites, 4,572 tests, two intentional skips, zero failures. Includes the 50 planner tests; do not add them again. Backfill tool is build-only |
| Repository/capture checks | Completed: 342 repository tests plus 234 capture/decoder tests with one intentional skip; localization and source hygiene passed |
| Simulator launch/preservation | Completed: install, launch and synthetic same-candidate Documents retention. This does not establish an original-app signed upgrade or personal database preservation |
| Identity/database compatibility | Completed in source/archive: original-v12 identities and entitlements match; BLE, collection, health storage, analytics and identity configuration remain unchanged |
| Offline planner UI, widgets and reminders | Implemented; native/pure failure and lifecycle tests passed. Actual Lock Screen refresh, Focus behavior and notification delivery remain physical acceptance work |
| Adaptive/light guidance | Experimental heuristic, not clinical validation. Unknown/pediatric age and uncertain/large shifts deliberately restrict automatic advice |
| Signed installation and physical acceptance | Blocked/unverified: no signing material or installed identity verified; supplied IPA requires re-signing. Build 444 must pass physical acceptance before promotion |
| Enforced remote checkpoint protection | Blocked: GitHub ruleset write returned HTTP 403. Verified tag, original artifact hashes and restored source backups are retained |

The separate, duplicate planner-only PR workflow on `macos-15` failed to acquire a runner in its
initial attempts (empty runner name and no executed steps). It was retried without changing source.
That is an infrastructure failure, not a passed test run; its status is recorded separately from the
successful primary workflow, which ran the same planner suite and simulation on `macos-15-intel`.

Regression discovery included a reproducible forecast-expiry failure: actions could extend beyond
`validUntil` and leave widget boundaries after expiry. Advice is now clipped and validated; expired
widgets have no future boundaries. Another focused regression failed in both array orders when a
shorter manual correction lost priority to a longer detected block. Manual travel input now wins.
The before-fix logs and subsequent passing results are retained. Native regressions additionally cover
rapid queued edits, failed/partial saving, corrupt imports, original-v1 itinerary import, permission
and capacity reconciliation, cold notification taps, partial reminder failures, bundled resources,
manual correction/removal and unavailable repository caches. Empty data during hydration/read failure
preserves saved travel inputs; an authoritative snapshot can reflect actual deletions.

The executable simulation uses synthetic London–Singapore–Sydney–Adelaide–Manila–Singapore–London
tickets over Christmas/January, short sleep, a two-hour mid-journey delay and skipped recommendations,
with four age groups, three device zones and 35 daily recalculations (1,680 cases). Assertions cover
clock-zone invariance, reopen idempotence, conflicting advice, boarding/landing buffers, reminder
capacity and offline serialization. Additional fixtures cover UK/Australian DST, Sydney/Los Angeles
date-line crossings, Adelaide/Darwin/Lord Howe and quarter-hour zones. These verify implementation
invariants, not human adaptation or actual airline performance.

## Independently checked experimental IPA

Version `12.0.0`, Build `445`; artifact `16300707229`, `jetlag-experimental-445-unsigned-iphone`.
Filename: `NOOP-JetLag-experimental-445-7119c6a3244a-unsigned.ipa` (16,863,092 bytes).
SHA256: `eca8c470989c4e6d1d1e32ef7edf88ae03dae459e26bc0eb74343dac8335937d`.

The downloaded archive passed ZIP/CRC, duplicate/path checks, manifest and sidecar SHA256, embedded
source/version/Release provenance, iPhone-only arm64 app/widget payload, original-v12 identity and
entitlement comparison, and travel-catalog presence in both app and widget. App `com.noopapp.noop`,
widget `com.noopapp.noop.widgets`, group `group.com.noopapp.noop.staging` remain unchanged. No Watch app
or personal provisioning profile is included. An ad-hoc payload signature is not a device signing route.

**Unverified:** clinical benefit, circadian-phase accuracy, actual light response, physical notifications,
widget refresh, signed upgrade/history retention, current iOS/WHOOP behavior and battery consumption.
Installed-signed-identity, physical-validation, safe-in-place-migration and measured-battery-improvement
flags remain false. No app was installed on the owner's phone, main merge made or release published.

## Concise iPhone 16 Pro checklist

1. Finish Build 444 physical acceptance first. Keep its verified IPA, source and complete health backup;
   export travel JSON separately. Confirm matching signing identity/group and expiry before any update.
2. Open Plan → Jet Lag. Enter actual dated UK–Australia–Philippines tickets and review every city,
   year, UTC offset and overnight connection. Test each endpoint's fold choice and rejection of a gap.
3. Confirm age/safety preferences. Log a different sleep, correct/remove a travel-only record, mark a
   recommendation skipped and delay an onward flight. Check future advice changes without moving
   ticket instants, duplicating a schedule step or changing health history/strap alarms.
4. In Airplane Mode, force-quit/relaunch, edit a flight, review later itinerary days and export/import
   the travel file. Change device zone London → Sydney → Adelaide → Manila; compare the same instants.
5. Add Home Screen and Lock Screen travel widgets. Enable reminders explicitly; lock the phone and
   verify an upcoming reminder with Focus off. Repeat with denied permission/Focus and after a flight
   edit. Confirm obsolete reminders disappear and existing alarms survive. Reopen daily for renewal.
6. Compare phone/strap drain with the checkpoint during matched overnight/flight-offline conditions.
   Exercise large text and VoiceOver, interrupted saving and corrupt import using copied data.

The experimental IPA requires sideload re-signing unless a verified Apple signing route is supplied.
No direct-installability, physical acceptance, measured battery improvement or production release is claimed.
