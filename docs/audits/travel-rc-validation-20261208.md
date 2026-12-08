# Travel RC validation record — build 443

Status: all automated gates and independent IPA inspection passed. Build 443 is an unsigned candidate
for real-device validation; physical acceptance has not started. It is not a signed release or a
recommendation to replace the working RyanBr 12.0 before backup/signing checks.

Product/test source: `883834076e4635f169fc271cf22380b9dfa79eab`.
Base: `bee33258f0ee4599b3ca1a691e15d379dcc6c768`. Draft PR: [74](https://github.com/Billytheking954/noop-whoop-/pull/74).
No merge to main, release publication, installed-app operation or device reset has been performed.

## Automated evidence

| Check | Result and scope |
| --- | --- |
| Baseline Python repository/tools | 342 passed |
| Candidate Python repository/tools | 342 passed on final product/test source in retained CI logs |
| Decoder suite | 234 tests, one intentional skip, no failures |
| Historical v12 source upgrade contract | Four checks passed: migrations, storage/reconnect identity, packaging rejection and product identity |
| Source hygiene/localization/whitespace | PASS locally and in completed CI steps; independent governance ratchet: zero errors |
| Native iPhone build/hosted tests | PASS: 303 tests, zero failures; all 35 declared classes verified in the saved XCTest log |
| Simulator install/launch | PASS, including synthetic same-identity Documents retention probe |
| Swift packages / isolated JetLagPlanner | PASS: 21 planner tests; all package/tool suites together ran 4,543 tests with two skips and zero failures |
| Shared Swift tools | PASS: supported builds/tests completed |
| Fresh unsigned Release archive | PASS: all four jobs in [run 48162307278](https://github.com/Billytheking954/noop-whoop-/actions/runs/48162307278) succeeded at exact product/test source |
| Independent final IPA inspection | PASS: ZIP/CRC, SHA256, source provenance, iPhone-only arm64 app/widget, original-v12 identity and required entitlements |
| Physical BLE, HealthKit, battery, signed upgrade | Not tested |

The previous build 442 IPA at `bee33258` was independently downloaded via the GitHub connector,
ZIP/CRC and checksum verified, and its provenance, thin arm64 binaries and embedded entitlements
inspected. SHA256: `d31fe57219d927246289525c913c40891056c784a8ca197b6e07085b78423ecf`.
The app/widget IDs are `com.noopapp.noop` / `com.noopapp.noop.widgets`, group
`group.com.noopapp.noop.staging`; HealthKit and background-delivery entitlements are present in
its ad-hoc app signature. Those checks do not attest an installed SideStore-resigned copy.

## Candidate artifact and preservation checkpoint

Artifact ID: `16223173668`, `noop12-selective-unsigned-iphone`.
File: `NOOP-Ryanbr12-selective-883834076e46-unsigned.ipa` (16,393,368 bytes).
SHA256: `20aaae46890bf10b58b056498abb96c136287a38e3ea02676834330f5a75ddda`.

The downloaded artifact was opened and independently inspected, including comparison with the actual
hash-verified original v12 IPA. It retains app `com.noopapp.noop`, widget
`com.noopapp.noop.widgets`, group `group.com.noopapp.noop.staging`, iPhone device family `[1]`,
version `12.0.0`, build `443`, HealthKit and background-delivery entitlements. No personal provisioning
profile, signing team or Watch application is embedded. It requires re-signing for installation.
Identity comparison reports source compatibility, not verification of the installed SideStore copy.
All installed-identity, physical-validation and in-place-migration safety flags remain false.

The complete source/Git checkpoint at `3999665e6c81a82846b9720176d131070145bb81` was backed up
with all refs plus a source archive, test evidence and resume instructions. A separate clone/extraction
matched all 3,201 tracked files and all 22 checkpoint checksums passed. This backs up development work,
not the unavailable iPhone database. Final evidence/documentation changes add no product or test input
changes to artifact source `88383407`; no new IPA is implied for a later documentation-only commit.

## Real-device acceptance, in order

Record the installed version/build, iOS, iPhone model, WHOOP model/firmware, signing team/app ID,
app group, capture preferences and expected most-recent historical sample before testing. Keep this
record and exported logs local. The owner reports normal RyanBr 12.0 works, not build 443.

1. **Preservation before update.** Export a complete backup from the working app. Verify its integrity
   and that committed WAL history/settings are represented, and keep an independent copy. Compare
   actual signed identity/team/entitlements with the candidate after re-signing. Stop on mismatch;
   do not uninstall/reset the working app or discard the original backup to force an update. Check
   the actual installed provisioning/signing expiry and renewal method against the trip dates; a
   sideloaded app whose signing expires may stop launching even when its local database and Bluetooth
   implementation are sound. This unsigned archive cannot attest that installed validity window.
2. **Controlled same-identity update.** Use the existing sideload entry/signing setup only after the
   preservation check. Compare per-source history ranges/counts, representative old nights/workouts,
   manual edits and HealthKit settings before/after. A simulator reinstall sentinel is not this test.
   A schema-v49 candidate must not be assumed safe to downgrade to a different-schema build.
3. **Working pairing.** Confirm normal connected live HR and historical rows on the owner's WHOOP 5.
   Record the actual hello completion and history result. No forced forget/re-pair is required for a
   working link. Secure pairing and live-HR-only fallback must have distinct readouts.
4. **Reconnection/restoration.** Walk out of range and back, toggle Bluetooth off/on, lock the phone,
   and allow an OS-driven background restore. Verify the standing connect, notification recovery,
   current-session handshake and resumed persisted history. For a suppressed-hello fixture, verify
   live HR resumes without false history readiness or repeated hello churn. Use a controlled fixture,
   not deliberate damage to the owner's working bond. User force-quit is a separate unsupported wake
   guarantee and must not be reported as an OS-restoration test.
5. **Offline travel.** Enable Airplane Mode, explicitly turn Bluetooth back on, and disable Wi-Fi and
   cellular. Confirm live data, multiple historical chunks and old-night views work; background/lock
   and relaunch normally. After several hours/overnight, compare expected strap range with rows
   actually stored, empty passes, timestamps and duplicate keys. Disable optional cloud integrations
   for this test. Network availability must not authorize trim or decide local persistence success.
6. **History/recovery.** On disposable copied data, exercise backup restore/relaunch and a long backlog
   interrupted between chunks. Verify committed earlier data, resumed cursor, row deduplication and
   honest failure messages. Test read-only/denied HealthKit separately; hidden reads must not remove
   stored history. Never use the only original database as a fault-injection fixture.
7. **Battery.** Repeat matched before/after runs for idle, background sync, Live, workout, phone HR
   rebroadcast and strap broadcast. Measure phone and strap separately, with charging intervals removed.
   Report elapsed time, start/end %, screen use, iOS power mode, capture/poll settings, firmware, radio
   conditions, reconnects and sync outcomes. No improvement is claimed without these measurements.
8. **Travel UI sanity.** Existing Today/Trends/Plan/More routes, historical charts, Sleep accounting,
   workout review, backup/export, widget and alarm/notification settings must still work offline at
   normal and large text sizes. No travel notification or strap-alarm changes are included in this RC.

Acceptance requires retained evidence for these scenarios, no unexplained missing/duplicated data,
no persistent reconnect/empty-sync storm, and no regression in matched battery or sync completeness.
Any failure blocks travel sign-off and planner promotion. Keep the known-working installation until
these gates can be exercised safely. No measured battery, physiological accuracy or signed update
claim follows from a green build.

## Planner follow-up

The isolated planner's clock/storage tests run in the selective workflow. Its feature comparison and
next integration constraints are in [the benchmark](travel-planner-benchmark-20261208.md). Adaptive
scheduling, light prescriptions, multi-trip expansion and travel widgets/notifications remain outside
this RC until the reliability acceptance above is recorded. Existing manual itinerary data is preserved;
no travel-to-health database migration or competing planner was introduced.
