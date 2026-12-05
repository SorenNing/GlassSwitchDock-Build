# 0.1.17 — dynamic 0.1.3 performance repair

Baseline: historical commit 25cbb795c9f0f645c8a933d7e04da88454912320, tree 1077bffb9bd4a272041298abaab1b883ec8b60c5. All 158 files reconstructed to the exact Git tree before editing. Current main 0.1.16 was backed up separately; this is deliberately based on dynamic 0.1.3, not the newer static Dock.

## Pre-edit source audit

- NGWallpaperBackdrop.m captures a Dock ROI expanded by 96 points using drawViewHierarchyInRect on the main thread at screen.scale. At 3x this creates nine times the pixel area of a 1-point-per-pixel capture, followed by provider-data copying and exact comparison. UIKit hierarchy drawing must stay on the main thread; moving it to a worker is unsafe.
- NGDock.mm adds its recurring capture timer to NSRunLoopCommonModes, allowing this work during scroll/drag tracking. Layout callbacks can also schedule a main-queue capture.
- Existing source caching, exact-frame deduplication, 0.25s active / 0.5–1s idle polling, offscreen suspension, GPU-first-frame gating and event-driven engine invalidation are already useful; retain them. Theseus still has a display-link eligibility check, but no unconditional recurring GPU redraw when continuousUpdate is false. No Vendor rewrite is warranted for this minimal repair.

## Narrow changes

- Bound wallpaper input to 1 pixel per point, standard-range RGBA. Preserve the complete spatial wallpaper ROI and its 96-point refraction margin, correct point-space mapping, exact byte comparison and real Theseus Clear / Glassify Prominent Clear shader pipelines. The Metal output still uses the engine's original resolution. This reduces input fine-detail resolution; it is not a static material or flat-color substitute.
- Defer capture while the main run loop is tracking interaction, including layout-triggered requests. Use default-mode polling so timers do not compete with touch tracking; an existing valid texture stays displayed until the next poll. Initial failure still leaves the native background visible.
- Bound transient image lifetime with an autorelease pool around each scheduled update. Add capture scale/pixel dimensions and deferred-attempt diagnostics without per-frame logging.
- Version advances to 0.1.17 from the current 0.1.16; author Ning&Vadim Drobinin&Hung Phan retained. Manual-only macos-latest CI builds and strictly verifies separate arm64 rootless and genuine arm64e RootHide outputs, plus the original dynamic simulator regressions.

## Wallpaper residue repair

The audit additionally found that a still-visible cached wallpaper source was never rediscovered, failed captures retained the previous wallpaper forever, and the thumbnail validity test rejected legitimate opaque black wallpaper. These are source-level causes of stale-wallpaper persistence, not a claim that all device symptoms have been reproduced.

- Re-discover frontmost wallpaper candidates at most once per second even while the cached view remains attached; source identity changes advance sourceEpoch and invalidate exact-pixel caches.
- Expire unavailable wallpaper input after two seconds since the last successful capture (observed at the next non-tracking poll); clear the bitmap and restore native background instead of displaying old pixels indefinitely. Opaque black wallpapers are now valid.
- Reject a synchronous UIKit capture if a reentrant invalidation changed its epoch. GPU readiness is guarded by source epoch, binding identity and a presentation token; Theseus retains the submitted callback rather than looking up a newer closure on old-frame completion. Glassify re-enables one-frame proof on source replacement.
- Drop old bitmap/GPU bindings on application/scene transitions and read-only SpringBoard lock-state notifications. Hidden Docks discard their input; returning Docks must acquire a fresh frame. No lock state is modified.
- Wallpaper discovery rejects the Dock subtree and ancestors containing the Dock; it never captures a screen/window composite including the glass itself.
- New portable tests compile and execute the actual production C guards for expiry and late-result rejection. New UIKit tests cover both engines: replacing a source while the old view remains attached, stale completion after invalidation, reentrant capture invalidation, black wallpaper, spatial-input budget and failed-source expiry. Original four geometry/style cases and real-GPU changed-pixel tests remain mandatory.

## Verification boundary

Pixel-count reduction is an analytical bound, not a measured frame-time improvement. Portable tests establish source contracts only. Native CI compilation, simulator shader/readback checks and package verification are reported separately. No physical-device visual, latency, power or performance validation; no installation, injection, restart, package-feed publication or automatic build retry.
