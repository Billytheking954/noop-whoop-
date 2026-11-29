# NOOP V2 — Product principles

Status: proposed fork policy, v0.1, 2026-11-29. Applies to this fork after maintainer adoption. Supplements [AGENTS.md](AGENTS.md), [scope](docs/SCOPE.md), [privacy](docs/PRIVACY_SECURITY.md) and [disclaimer](DISCLAIMER.md); does not relax upstream limits.

## Purpose
NOOP is an offline-first, privacy-first personal health and performance companion for hardware the user owns. Turn recorded signals into understandable, inspectable, useful information without dependence on a proprietary cloud. It is not a medical device, a diagnostic service, a WHOOP clone or an attempt to reproduce proprietary scores.

## Priorities (in order)
1. Preserve user data, strap pairing, security and existing reliable behaviour.
2. Represent signals and uncertainty honestly; avoid harm and unsupported claims.
3. Make core sleep, recovery, strain, activity, trends and device controls dependable and easy to find.
4. Make everyday interactions fast, accessible and visually coherent.
5. Add capabilities only when evidence and genuine user benefit justify the complexity.

Default offline and no NOOP-operated account, server or telemetry. Existing explicitly documented optional network boundaries remain governed by upstream privacy and scope documents; no expansion by implication. Keep clean-room interoperability, licensing and cross-platform contracts.

## Feature acceptance
A proposal must identify a real user job, required inputs and permissions, scientific limitations, offline behaviour, navigation entry, platform impact, battery/data costs, acceptance tests and rollback. Prefer improving an existing path over adding competing dashboards, duplicate scores, settings or background jobs. A competitor screenshot is inspiration, not an acceptance test. Unsupported inputs produce an honest unavailable state, not a fabricated value.

## Stable, Development, Labs
Stable is a verified release, Development contains approved work, Labs isolates uncertain or unapproved prototypes. These are development lanes, not three mandatory apps or a reason to change app identifiers. New high-risk analytics and substantial new UI begin in Labs; minor fixes may go directly to Development. Owner approval is required for design direction, scope expansion and promoting experimental features. Labs defaults off, cannot silently change production scores or sync, and is removable without loss of user data.

Jet lag is a candidate experiment, not a committed feature. Establish evidence, time-zone and itinerary handling, limits and a standalone prototype before owner approval. Avoid prescriptive medical advice or false certainty.

## Success
Users can locate each available metric, see its origin and freshness, understand what it means, and inspect relevant history. Missing data and uncertainty are legible. Updates preserve existing installations and records. The app remains usable offline and without unnecessary processing. Measure outcomes rather than counting features.

Related: [design](DESIGN_SYSTEM.md), [science](HEALTH_SCIENCE_STANDARDS.md), [engineering](DEVELOPMENT_STANDARDS.md), [release](RELEASE_CRITERIA.md).
