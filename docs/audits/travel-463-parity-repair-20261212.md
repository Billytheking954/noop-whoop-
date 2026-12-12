# Build 463 parity-gate repair — 12 December 2026

The initial integration at `b89d37de62e84ac4b08b8096a214020e6be2135d` ran as
[48993015896](https://github.com/Billytheking954/noop-whoop-/actions/runs/48993015896).
Source/packages, Android and the iPhone simulator passed. The Python and parity metadata
jobs failed; unsigned IPA packaging was skipped. That run did not produce a release.

- Keep the two single-row readers as independent SQL oracles in tests. Production uses
  the batch readers and the exact-row deletion snapshot, so the old one-off production
  methods had no remaining shipped callers. This does not alter the batch queries.
- Record exact platform-specific dispositions for the four GRDB snapshot/compare/restore
  helpers after reviewing the Apple and Room storage paths. No calculator, backup schema
  or Android behaviour is changed; this does not claim identical Android undo concurrency.
- Store tests now call the real atomic Delete and Undo methods to check restoration of
  untouched JSON, refusal to delete/overwrite a changed record, and a second owner with
  the same onset.
- Regenerate derived inventory under the existing ratchet; do not bypass the gate or
  change the pinned workflow base. Keep app and widget identity and Build 463 numbering.

Accept only a fresh green workflow for the repaired SHA and a checksum- and
identity-verified unsigned IPA. On-device upgrade, restore, pairing, offline reminders
and strap battery drain still require physical verification. Do not merge into main.
