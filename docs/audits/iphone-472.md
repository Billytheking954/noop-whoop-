# iPhone 472 acceptance notes

Base is integration/iphone-471 at 71cbc39b08f33317c29aaadfd80cb57ac5182b81. This is the iPhone travel line. The older Aura-informed pairing candidate f701c2e7 diverged from this line. An independent Aura v3 source was not identified. No pairing UI transplant or database migration.

## What to compare

- Compare an unscored morning and the preceding scored evening. Recovery can carry. Stored Effort comes from the selected day. Today can also use a live HR estimate before storage catches up. HRV and resting HR use their own most recent readings. Respiratory carry ends after seven days. Rest uses the most recent eligible point within two days, excluding future points. Verify at midnight and at local 04:00 across DST. WidgetKit chooses actual redraw times.
- Full widget publication requests four elapsed days of Rest history instead of 4,000. This covers the carry period, early-morning logical date and a DST margin. The repository still iterates its in-memory daily cache. Profile cold launch, large-history scrolling, background transitions and a deep backfill with Instruments on the same phone and dataset before claiming latency or memory gains.
- The travel cache keeps completed bounds from the last 14 days without stage payloads. Test a night beginning exactly on arrival, a flight crossing midnight, a changed phone zone, local DST gaps and repeated hours. Check opt-in reminders, unrelated alarms, widget transitions, stale data and permission revocation offline. Invalid intervals are skipped only in the travel projection.
- Scoring remains with the existing staging, wake, RR window, baseline, strain and respiratory engines. Both stress views use StressDayCurve. Test edited nights, sparse motion, deep-only versus whole-night HRV, missing RR and off-wrist periods against timestamped reference data. Regression tests do not establish physiological accuracy.

## WHOOP baseline and acceptance

Replayed the existing GaugePoll implementation with 2,880 ticks spaced 30 seconds apart, threshold zero and one immediate response per request. At 69% noncharging the count was 288, at 20% it was 1,440, while charging at 69% it was 2,880, and with invalid 255 readings it was 1,440. This counts simulated requests only. BLE, collection, storage, sync floors, ACKs and retry policy remain unchanged.

Follow the matched 24-hour protocol in [the battery investigation](travel-468-battery.md). Include out-of-range reconnect, Bluetooth off/on, locked-screen sync, offline catch-up, duplicate trims, persisted row counts and recovery after interruption. Verify a local backup and use the same signing identity and app groups for an in-place upgrade. Compare pairing, counts, sleep edits and travel settings after offline restart. Never uninstall the existing app for this check.
