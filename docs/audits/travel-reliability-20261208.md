# NOOP travel reliability candidate — 8 December 2026

## Scope and baseline

The owner reports that normal RyanBr 12.0 now works on the iPhone 16 Pro. The originally reported
pairing failure is no longer reproducible from the supplied evidence. Exact installed build, iOS,
firmware, signed entitlements and a failure capture remain unavailable. This candidate does not
establish the cause or resolution of that earlier failure.

Repository inspection preceded changes. `main` is `526c1422`, an older divergent release tree.
`work/reliability-continuation-20261206` is `22ca6c85`; the later, linear
`work/noop-v5-interface-polish` head `bee33258` retains it plus already-built chart/accessibility
improvements. The latter is the candidate base. No broad branch merges, new design work, Android,
macOS or Watch product targets are introduced. Earlier sleep accounting, missing-night baseline aging,
HealthKit safeguards, workout review and broadcast Stop safeguards remain intact.

Reviewed evidence includes PRs 68–73, `NOOP12_UPGRADE437.md`, the October full reliability audit,
`RYANBR_V12_CONSOLIDATION_20261126.md`, the December Sleep audit and the separate
`battery-baseline-and-drain-fixes` measurement plan. Earlier audit fixes are not assumed present
merely because an audit branch contains them; current source and current tests remain authoritative.

Baseline workflow `47719421369` completed all four selective jobs successfully at `bee33258`:
packages/tools, repository checks, simulator/tests and unsigned device archive. Artifact ID
`16019490365` was independently downloaded and inspected through the GitHub connector after direct
CLI download returned HTTP 403. ZIP/CRC, SHA256, source provenance, arm64 binaries and app/widget
entitlements passed; details are in the validation record. Published build 439's manifest and identity report were downloaded:
source `c57f8452`, IPA SHA256 `8a6747ff62f19ba2e3f4b58f3a8d71aa8244b148cbb29513136e363ce3325429`.
That older artifact is not this candidate. Baseline local repository suite: 342 passed.

## Confirmed source defects addressed

1. CoreBluetooth restoration unconditionally asserted `didBond`, `bonded`, `encryptedBond` and
   called `noteGenuineBond`, although WHOOP 5 live-HR-only connections can also be restored.
   Restoration now resets command readiness and lets ordinary service discovery/confirmed-write
   completion establish it. The suppression latch is retained. Transport restoration alone cannot
   re-adopt a strap as securely paired or authorize history. This corrects evidence handling, not an
   asserted fix to the owner's now-working device.
2. The WHOOP 5 successful-write callback rejected a foreign completion as CLIENT_HELLO evidence,
   but still continued into post-handshake subscriptions, clock writes and history readiness.
   An explicit `didBond` guard now enforces that existing decision. Valid acknowledged handshakes
   retain their order and commands; there is no new opcode, encryption bypass or destructive action.

3. Upstream's WHOOP 5 acknowledgement classification is selectively retained from `2a1de760`.
   A re-entered link can have `didBond == true` while `encryptedBond == false` if no disconnect
   callback preceded `didConnect`. The hello's own new completion can now re-establish the flag
   without restarting first-bond counters, the bond-loop stopwatch or the once-only handshake.
   Foreign completions cannot do so. The upstream classification and its additional tests are
   credited to RyanBr NOOP; no unrelated ECG, analytics or broadcast changes were copied.

Fourteen existing suites now participate in iPhone-hosted regression testing: hello attribution and
suppression, refusal/backoff/timeout loops, background task identity, pending reconnect replay,
WHOOP 5 battery/empty-history policies, historical continuation, forged metadata rejection, and
sub-threshold HR lifecycle persistence. Two additional hosted regressions check restoration readiness
and retention of the live-HR fallback. Two further fault-injection tests cover all three persistence
failure stages, later metadata-only acknowledgements and a fresh-session replay. The replay fixture
simulates a deduplicating store; actual SQLite behavior remains covered by package/store tests.
These tests cannot simulate actual CoreBluetooth restoration.
Build advances from 442 to 443; marketing version and app/widget/group identifiers are unchanged.

## Upstream and OpenStrap comparison

| Area | Current NOOP and decision | Reference inspected |
| --- | --- | --- |
| Pairing | Keep family-specific framing, confirmed-write hello, suppression and manual retry; require current-session evidence | RyanBr NOOP `2a1de760` supplies the selectively retained hello re-entry classifier/tests; its unconditional restoration assumption is corrected locally |
| Reconnection | Keep one restoration-capable central and immediate standing connect; timer-only reconnect can die during suspension | OpenStrap/edge `a507f365` uses per-peripheral native restoration and an explicit ownership handoff to its Flutter central; copying that two-central architecture would add contention to NOOP |
| History | Keep full frame integrity gates and existing decode → archive → cursor → acknowledgement ordering | Edge also persists raw frames before cursor advancement; its different framing/driver is not a drop-in WHOOP 5 implementation |
| Storage/offline | Keep on-device SQLite and explicit user export; never replace it with a server-backed data store | Edge has a different raw-record/backend architecture and different retention semantics |
| Battery | Keep existing empty-offload throttling, bounded retries and user capture preferences | Neither source comparison nor compilation proves lower phone/strap drain; matched hardware measurements remain required |

Reference SHAs are observed snapshots, not claims of temporal release equivalence. Edge is AGPL-3.0;
no Edge code was copied into this PolyForm project. The earlier `rmazz05/edge` fork was also inspected
but is not treated as the authoritative OpenStrap repository. Current upstream changes outside these
paths (including ECG experiments and analytics) are not integrated by this reliability task.

Current v1–v47 migrations remain checked against the exact upstream v12 source `7acce06c`;
v48/v49 identity ledgers remain additive and unchanged by this candidate. Store paths and the
CoreBluetooth restoration identifier are unchanged. Source compatibility does not prove signed
SideStore in-place compatibility, downgrade safety, or retention of a real user's data.

## Historical recovery and outstanding regressions

- Repeated/partial offloads must retain already committed rows, reject forged history boundaries and
  withhold cursor acknowledgement on persistence failure. Expanded hosted tests exercise those paths.
- An empty offload is not proof that local history was deleted. Check source selection, local day/time
  zone, raw frame coverage, firmware and strap data range before changing stored data.
- History absent from both the strap and available backups cannot be reconstructed from live HR.
  No invented sleep, RR, stages or recovery values are added. Unknown/unsupported records remain a
  decoding/recovery limitation; bounded diagnostic archives are not an unlimited raw-data backup.
- HealthKit aggregate/legacy tombstone reconciliation and physical read-only/denied-permission behavior
  remain open. Empty reads must not trigger broad deletion.
- Battery measurements remain open for idle, background sync, Live, workouts, phone rebroadcast and
  strap broadcast. Report phone and strap separately in percentage points/hour with matched settings,
  firmware, temperature/radio conditions, screen time and repeated runs. Record reconnects, empty
  offloads, persisted rows and background expiration alongside battery changes.
- iOS background execution is discretionary. A standing connect and declared background modes do not
  guarantee a fixed sync cadence or recovery after user force-quit.

## Planner boundary

See [the benchmark](travel-planner-benchmark-20261208.md). The existing package is consolidated on
this candidate branch, with versioned atomic itinerary storage and no network dependency. It remains
isolated from the app until core device acceptance is complete. Adaptive physiological light/sleep
advice, widgets and notifications are not promoted into this reliability RC. No major UI redesign,
weather, fasting, AI or unrelated Aura features are added.

## Validation status

Final exact-source CI, archive inspection and device acceptance results are recorded in
`travel-rc-validation-20261208.md`. Until they exist, this is a development candidate, not a stable
travel release. Automated results and the owner's working-12.0 report do not establish build 443
hardware behavior.
