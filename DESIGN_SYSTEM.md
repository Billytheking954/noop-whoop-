# NOOP V2 — Design direction and acceptance

Status: proposed v0.1; visual tokens and final designs require owner review. This document adds fork-specific constraints to [the upstream design-system rules](docs/CONTRIBUTING.md#the-design-system-is-the-law). Do not replace the existing system piecemeal or hardcode a second palette.

## Direction
A restrained, native, information-led health instrument. Learn from WHOOP's useful analysis, Bevel's hierarchy and Apple Health's discoverability without copying branded assets, layouts or text. Prefer clarity, legibility, consistent alignment and durable interaction over decoration.

## Rules
- Use existing StrandDesign / StrandPalette / StrandFont and Android token equivalents; audit them first. Changes to tokens must be centralised, documented and previewed across screens.
- Use native platform typography, readable regular/medium body weights and a clear semibold hierarchy; do not rely on ultra-light text or oversized decorative numbers. Use tabular numerals where comparison benefits. Respect Dynamic Type and system accessibility.
- Use a limited semantic palette: text, secondary text, background, surface, separators and meaning-bearing metric colours. Colour is never the only signal. Avoid gratuitous gradients, blur, glow, nested card stacks, ornamental pills and animation. Retain useful native controls rather than mimicking them.
- Align labels, units, values and chart scales consistently. Group related data with hierarchy and whitespace before adding containers. Reserve cards for meaningful grouping or interactive surfaces.
- Keep navigation predictable: Today overview -> metric detail -> history/explanation. A metric has a canonical destination. Preserve existing back, sheet, scroll and gesture behaviour; no duplicate navigation paths without a clear reason.
- Each graph answers a stated question. Show units, time window, meaningful scales, selection and gaps. Never bridge missing samples as observations or truncate axes deceptively. Distinguish estimates, observations and reference ranges. Expose a readable textual equivalent.
- Loading, empty, partial, stale, disconnected, error and no-permission states are first-class. Stable geometry on live updates; avoid rebuilding scroll containers, jumping headers or obscuring controls.
- Support light/dark appearance, Reduce Motion, VoiceOver/TalkBack, larger text, sufficient contrast and native touch targets. Check safe areas, clipping, landscape where supported and compact iPhone sizes.

## Approval
Before a broad redesign, inventory current tokens/components and screens, capture current baseline, propose a small representative set (Today, metric detail, sleep timeline), and demonstrate real, missing and synthetic data. Synthetic prototypes must be labelled. Show interaction and accessibility states, obtain owner approval before integration, and then reuse approved components. Visual reference screenshots alone are not implementation proof. Review compiled screens on a simulator and device before calling a redesign finished.

No new brand palette, final font sizing, navigation redesign or removal of upstream Liquid Metal is approved by this policy alone.
