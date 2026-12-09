# Independent Australia reliability review — 9 December 2026

Final software result: build 444 passed all four CI jobs and independent archive inspection. The IPA
is unsigned for sideloading; pre-signed installation and physical acceptance remain blocked/unverified.

## Baseline independently inspected

Branch `work/travel-reliability-20261208`, documentation head `2a38b8a26`, product/test source
`883834076`. The working tree was clean and remote refs were refreshed before changes.
Prior build 443 was reopened and inspected: SHA256
`20aaae46890bf10b58b056498abb96c136287a38e3ea02676834330f5a75ddda`, source provenance, ZIP integrity,
iPhone-only arm64 app/widget, version, identity and actual-original-v12 comparison passed again.
GitHub run `48162307278` is independently confirmed completed/successful. Its 303 hosted tests and
package/tool results remain valid for that source, not for the new build below.

The previous pairing readiness changes correctly avoid declaring a restored transport securely
paired, retain the live-HR fallback and classify an acknowledged hello after radio re-entry.
Their policy tests do not exercise physical CoreBluetooth restoration or current firmware behavior.
The owner's last supplied device report remains that normal RyanBr 12.0 works.

## Additional confirmed source defect and correction

`Backfiller.finishChunk` awaits decode, row insertion, optional raw storage and cursor persistence.
The old implementation can resume after a disconnect, timeout, new `begin`, or active-source change,
then tally the old operation into the replacement session, latch a stale failure, or acknowledge the
old trim token through the BLE manager's current link. The BLE queue also releases its drain flag
on disconnect while an old drain task is awaiting persistence, allowing that task to consume/clear
replacement work when it resumes. Earlier durability tests did not cover this boundary.

Build 444 adds a session generation to Backfiller and a drain generation to BLEManager. Every async
boundary is checked before further effects; cancelled work cannot acknowledge a replacement link,
poison its failure state, update its counters or consume its queued frames. Source ids are captured
for each chunk; a source switch invalidates the old session. Metadata-only ends outside an active
chunk cannot advance the cursor. Disconnect/exit invalidates buffered and awaited work. An active-source change ends the old host
sync before replacing identity, using an interruption reason that cannot stamp a false successful sync.

An already-submitted database operation may finish under its original source id; this change does
not claim to cancel committed I/O. It prevents subsequent old-session effects/acknowledgements.
No data deletion, migration, new command, handshake reordering or schema/identity change is introduced.
Existing validated pairing, broadcast Stop, sleep/readiness and UI changes remain intact.
The new tests pause actual Backfiller store awaits at decoded/raw/cursor stages, replace the session,
and resume both success and failure, plus reject metadata after timeout. These use an injected store;
they do not establish physical disk or radio behavior. The final-source saved XCTest bundle confirms all new cases passed; no pre-fix failing CI run is
claimed. The whole hosted suite passed 309 tests with zero failures, all 37 expected classes present.

## Additional historical clock correction

`AppModel.computeCircadianPhase` and `habitualWakeHour` used today's fixed UTC offset for older
samples. A lookback spanning DST could bin historical HR and wake time in the wrong local hour/day.
The shared date-aware Gregorian clock helper now resolves each instant in the selected zone, retaining
the established hourly binning and phase formulas. Native regressions cover Sydney's fold/gap and
Adelaide/Darwin date rollover. Current-zone interpretation is not a reconstruction of the wearer's
acquisition zone; that history is unavailable. No physiological phase validation follows from this fix.

## Australia clocks, offline storage and scientific review

The existing isolated JetLagPlanner uses absolute instants plus named zones, validates connected
ordered legs and manual rests, rejects DST gaps/folds without a choice, and atomically stores versioned
local JSON. It is not linked into NOOP navigation and does not implement physiological adaptation,
light prescriptions, travel widgets or travel notification scheduling. A clock difference is not a
measurement of circadian phase; wearable sleep/HRV alone cannot justify a precise phase estimate.
Do not add unvalidated light timing or claim adaptation efficacy for this trip.

New deterministic fixtures cover London–Singapore–Sydney over Christmas; Sydney/Los Angeles date-line
crossings both ways; Sydney's spring gap and autumn fold; Lord Howe's 30-minute fold; and Adelaide/
Darwin half-hour/date-dependent offsets. They check absolute duration and exact Now/Next boundaries.
Existing corruption/version/atomic-replacement persistence tests remain required. Device timezone
changes, offline relaunch and actual iPhone backup/restore remain manual acceptance work.

The previous benchmark omitted a second, dormant implementation: `CircadianEngine.planShift`.
It steps sleep/wake roughly one hour per day and chooses morning/evening light heuristically.
Production Health mounts `BodyClockCard(estimate:)` without a plan or planner route; `planShift` has
no production caller in this checkout. Its cosinor phase input is pooled HR, not a measured CBT minimum
or DLMO, and `planShift` is not personalized by phase, light history, multi-leg timing or observed
adherence. It lacks validation for direction/crossover effects on large shifts. Keep that prototype
unpromoted; do not connect it to the itinerary clock core or call it scientifically accurate adaptive
travel guidance. The existing approximate phase card is retained. This corrects the prior review's
incomplete inventory, without rewriting its model or thresholds.

The previous `travel-planner-benchmark-20261208.md` supplies the external capability comparison. Aura's
latest published release is independently confirmed still v12.2.3 (7 December); its public distribution
repository exposes no planner source. Daily adaptation/light/sleep/coffee/meal claims are publisher
claims, not verified algorithms. Timeshifter's public light-avoidance/circadian/practicality and
multi-city features are reference requirements, not copied code or efficacy evidence for NOOP.
Travel widgets and notifications are incomplete in NOOP. Later implementation must use the same
versioned plan/Now–Next snapshot, cancel obsolete reminders after edits and keep advice separate from
existing phone/strap wake alarms. No AI, weather, fasting or other unrelated features are included.

## Scientific source cross-check

[CDC Yellow Book: Jet Lag Disorder](https://www.cdc.gov/yellow-book/hcp/travel-air-sea/jet-lag-disorder.html),
retrieved 9 December 2026, describes light exposure/avoidance relative to circadian timing, direction
and the number of zones crossed. It reports different average advance/delay rates; those population
averages do not validate a fixed one-hour schedule for an individual. The dormant NOOP heuristic's
same daily rate and coarse wake-based light windows are therefore not evidence of personalized
accuracy. The review adds no medication/supplement advice, measured phase claim, or adaptation promise.
Clock arithmetic and synthetic tests establish implementation behavior, not physiological efficacy.

## Status and release constraints

| Area | Status |
| --- | --- |
| Build 443 source/CI/artifact review | Completed independently |
| Build 444 async history-session correction | Completed in source; controlled-await native regressions passed |
| Existing pairing/reconnect policies | Retained; physical behavior unverified |
| Background/offline/battery | Partially implemented existing policies; no measured device improvement |
| Historical preservation | Existing backup/WAL and failure gates retained; no personal data recovery performed |
| Australia clock fixtures | Five focused planner cases passed; native historical-clock tests passed |
| Jet lag app UI/adaptation/light/widgets/notifications | Incomplete; isolated clock/storage core only |
| Build 444 device archive | Completed and independently inspected; iPhone-only arm64 app/widget |
| Signed/installable IPA | Blocked pending signing route/material; supplied IPA requires re-signing |

GitHub returned HTTP 403 when this connection attempted to inspect signing-secret metadata. This
establishes neither presence nor absence of configured signing material. No private keys/passwords
were requested in chat or printed. The signing question is pending; existing SideStore signing remains
the earlier documented route, with the installed signing identity still unknown. The checked release
workflows build unsigned iOS payloads; they do not establish a configured Apple signing path. No signing
certificate, provisioning profile, team or registered iPhone UDID has been verified here. An unsigned
CI archive alone cannot satisfy a pre-signed-installability claim.

## Concise physical iPhone 16 Pro checklist

1. Export and verify the working app's complete backup; record installed identity/team, app group,
   build/iOS/WHOOP firmware and signing expiry covering the trip. Keep the original app installed.
2. Re-sign through the existing matching entry, update in place, and compare oldest/newest history,
   representative nights/workouts/manual edits and HealthKit grants before/after.
3. Check live HR and historical sync, walk out of range/back, toggle Bluetooth, then lock/background
   overnight. Confirm rows persist and no repeated pairing or empty-sync storm appears.
4. Use Airplane Mode with Bluetooth explicitly on and Wi-Fi/cellular off; verify old history, new
   chunks and normal relaunch. Change the phone to the destination zone and check UTC instants and
   local date labels, including Sydney/Adelaide/Darwin as relevant.
5. On copied/disposable data, interrupt a long backlog/restore and confirm recovery without duplicates
   or loss. Denied/read-only HealthKit must not clear history.
6. Measure phone and strap drain separately in matched idle/background/Live/workout/broadcast modes;
   record settings, screen time, reconnects and sync outcomes. No battery improvement is yet verified.

Main and the installed app remain untouched. The review stays on a separate draft branch. No merge,
release publication, forced re-pair, phone reset or user database operation was performed.

## Final exact-source validation and artifact

Product/test source: `a1969937639a79115bae3eee25ed4506c797e569`.
[Successful CI run 48252130262](https://github.com/Billytheking954/noop-whoop-/actions/runs/48252130262).
[Draft PR 75](https://github.com/Billytheking954/noop-whoop-/pull/75).

- 309 hosted iPhone tests passed, zero failures. Downloaded XCTest ZIP CRC checked; its full retained
  log independently confirms 309 unique passed cases and all 37 expected classes, including the new
  replacement and historical-clock suites. This is simulator evidence, not a physical iPhone result.
- 342 repository/tool tests passed; decoder suite ran 234 tests with one intentional skip.
- All 11 package/planner/tool test suites passed: 4,548 tests, two intentional skips, zero failures;
  includes 26 isolated planner tests. Backfill tool is build-only. Native install/launch and synthetic
  same-candidate Documents retention passed; that sentinel is not an original-app signed upgrade.
- Source hygiene, localization, whitespace and existing v12 migration/storage/identity contracts passed.
- Fresh generic physical-iPhone Release archive passed, with app and widget only. No schema, stored
  backup contract, app/group identity or UI layout changed.
- Independently downloaded final artifact passed ZIP/CRC, SHA256, embedded source provenance,
  iPhone-only arm64 binaries/entitlements, version/build and actual-original-v12 identity comparison.
  Later documentation-only commits change no product/test input or the artifact source.

Artifact ID: `16262691641`, `noop12-selective-unsigned-iphone`.
Filename: `NOOP-Ryanbr12-selective-a1969937639a-unsigned.ipa`, 16,392,912 bytes.
SHA256: `f87abe1be0651ab999bdee9692f20d9ef82637aa4cc26ae89d9199d7fe274000`.
App `com.noopapp.noop`, widget `com.noopapp.noop.widgets`, group `group.com.noopapp.noop.staging`,
version `12.0.0`, build `444`. No personal provisioning profile or signing team is embedded. Required
HealthKit/background-delivery entitlements are present in the ad-hoc signature. Installed signed
identity, physical validation, safe in-place migration and measured battery-improvement flags remain
false. Keep the working RyanBr 12.0 until the backup, signing and device checks above pass.

The new review source has an incremental Git backup layered over the complete previous source
backup. Its restored checkout matched all 3,206 tracked files at the frozen source. Final evidence and
this document are retained alongside the IPA; this is a development-work backup, not an iPhone backup.
