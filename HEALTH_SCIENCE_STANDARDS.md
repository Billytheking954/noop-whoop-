# NOOP V2 — Health science and data standards

Status: proposed v0.1. [Upstream validation protocol](docs/VALIDATION_PROTOCOL.md), [scope](docs/SCOPE.md) and [disclaimer](DISCLAIMER.md) remain mandatory. This policy sets requirements, not a claim that existing models have been validated.

## Metric evidence record
For every new or changed metric document: user question; sensor/source; units; sample cadence; algorithm version and equations; source references and population; exclusions, coverage and minimum input requirements; missing-data behaviour; uncertainty and limitations; personal baseline policy; Swift/Kotlin parity; test fixtures; reproducible validation command and result. Distinguish direct sensor readings, imported values, derived estimates and user entries. No numeric confidence percentages unless calibrated and validated.

## Analysis and evaluation
Follow all upstream validation rules: pre-register predictions, evaluation domain, exclusions, thresholds and strata; independent reference; held-out temporal data; base-rate and mechanism checks; reproducible commands; definitions with numbers; report negative outcomes. A unit test proves implementation behaviour, not physiological accuracy. Use appropriate independent reference data; compare against simple baselines and incumbent behaviour. Never tune and report on the same holdout or treat proprietary wearable estimates as clinical ground truth. Preserve raw inputs, model versions and auditability. A material scoring change with insufficient evidence remains default-off instrumentation under upstream rules, with no production dependency.

## Presentation
Display data source, last successful sync/freshness, coverage and metric-specific limitations. Mark insufficient data rather than substituting zero, interpolation or a confident score; graph gaps honestly. Explain factors without implying causality from correlations. Use appropriate rounding and units; do not suggest population ranges or personal recommendations without a defensible source. No diagnosis, disease-risk alerts, medication or supplement dosing, clinical claims or prescriptive exercise advice based solely on a wearable score.

## Critical edge cases
Test sleep crossing midnight, daylight-saving transitions, travel and time-zone changes, naps, non-wear, incomplete sync, duplicated/overlapping imports, corrupted or out-of-order samples, baseline warmup, manual edits and conflicting sources. Distinguish instant timestamps from local calendar dates. Preserve source provenance and edits; no silent historical rewrites. Sleep stages and recovery/readiness scores are estimates; never imply clinical-grade sleep staging or exact WHOOP equivalence.

## Jet lag experiment
Research evidence and population limitations before proposing a model; distinguish itinerary/time-zone arithmetic from uncertain biological predictions. Validate east/west, multi-leg travel, date-line and DST cases, atypical schedules and missing history. Keep any guidance non-diagnostic and uncertainty visible; no automatic changes to production sleep targets until owner approval and adequate validation. A prototype is not scientific evidence.

## Release
A claim of improvement requires reproducible independent evidence under the upstream validation protocol. Document unverified domains and unsupported hardware. Never make a claim stronger than the evidence.
