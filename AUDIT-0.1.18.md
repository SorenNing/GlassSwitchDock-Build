# GlassDynamicDock 0.1.18 — scope and evidence

Author: Ning; original rendering authors: Vadim Drobinin (Theseus), Hung Phan (Glassify).

This is the pure-Dock successor inside the explicitly authorized user-owned SorenNing/GlassSwitchDock-Build repository. Package ID, dylib filenames and resource paths deliberately retain GlassSwitchDock compatibility so upgrading replaces the old injected binary instead of co-installing duplicate hooks. Display name is GlassDynamicDock. No upstream repository is changed.

## Baseline and bounded historical review
- Remote main before this change: 8b6767d9dbb86b95a072dd274bf5c82f4b656c93, tree 869eed2f177e06c01177de4673ca5e8c05e72bb0.
- 0.1.17 dynamic optics came from historical 0.1.3 commit 25cbb795c9f0f645c8a933d7e04da88454912320. That source archive and the local dock-only release 46090275401 were inspected. The latter binary contains Theseus but not GLSGlassView; it is not a drop-in source for the requested dual-engine product. GlassPlatterDock was not adopted.
- Run 47482746911 FAILED its final gate: both packages compiled/strict-verified, but the simulator timed out before a final report. It is not a passed regression and has not been rerun.

## Audited reachability and candidate repairs
1. Injection/process: replace broad com.apple.UIKit filter with exact com.apple.springboard. Constructor and installer independently enforce SpringBoard, with process-name fallback only if bundle ID is absent. No global UIView/control hook.
2. Hook installation: original-IMP guard per method, inherited methods materialized on the target class, declarations precede use, bounded four startup attempts for missing classes/runtime, bounded discovery for already-existing Dock views. RootHide hook-library fallback uses actual resolved install prefix, not only /var/jb.
3. Dock geometry/restoration: getter and known object ivars only, descendant/nonempty geometry checks, stale binding removal restores native alpha. Native background remains until matching-source readiness; removed background restores instead of leaving stale hidden state.
4. Visibility: SpringBoard app-inactive lifecycle is not treated as permanent desktop invisibility. Real hierarchy/lock state controls suspension. Prewarm uses a nearly transparent drawable below native instead of an alpha-zero surface; native hides only after matching GPU callback/fence. Reordering happens only if actual z-order is wrong, avoiding layout feedback.
5. Wallpaper: retain local renderer through capture; reject capture reentry and invalidated epochs. Prefer live layer pixels with hierarchy fallback for render-server-only wallpapers; bound discovery and expensive hierarchy attempts. Preserve spatial images and full refraction margin; no solid-color/static substitution. Re-discover newer attached wallpaper, expire failed inputs after two seconds, clear invalidated image and prevent old completions from revealing it. Copy bitmap into presentation-layer copies.
6. GPU: preserve original Theseus and Glassify optical pipelines; Theseus uses layer capture of our spatial bitmap on simulator and device. Remove the bogus no-Metal onReady shortcut. Existing epoch/token fences remain. Glassify first-frame readiness retains actual texture proof and completed blit, then drops production readback. Metal command success and private SpringBoard behavior still require runtime evidence; static checks are not device proof.
7. Resources/ABI: runtime paths resolve from actual dylib location; two original metallibs remain. Keep explicit RootHide runtime dependency and real arm64e target, not relabelled arm64. Final package verifier checks strict native signatures, exact filter, removed switch tokens, subtype and paths.

## Removal and provenance
Delete NGSwitch runtime/bridge/protocol/settings/hook/test code. Only enabledDock and dockStyle persist in settings. Original Vendor distributions stay byte-identical for license/provenance, but TheseusSwitch.swift, TheseusSlider.swift and GLSSwitch.mm are excluded from compilation. Final binary verification rejects compiled switch functionality. No fallback material or GlassPlatter implementation replaces dynamic refraction.

## Regression and limits
Portable contracts and production/test Objective-C syntax checks are preflight only. The actual-source simulator must test both original rendering engines, real changing GPU pixels, native restoration, wallpaper replacement/black/expiry/late completion, capture budget, hidden suspension and actual idempotent Dock hook entry. A synthetic substrate adapter tests installer mechanics, not real device substrate. Raw report.json plus PNG evidence is independently validated by the final gate; continue-on-error step success is insufficient. Incremental progress.json is diagnostic only, never a pass report.

Only read-only device access was used: current CrashReporter listing contains no matching 0.1.17 SpringBoard failure log; /var/jb/Library/MobileSubstrate/DynamicLibraries does not exist at that conventional path. No randomized-root or running-process evidence was obtained. Therefore the above are source-confirmed defects/candidate remedies, NOT confirmed causes of the user's real-device failure or measured FPS improvements.

One manually dispatched macos-latest run is authorized after exact remote-main/blob/archive verification. No automatic dispatch retry or rerun on failure, no installation/injection/restart, no software-source upload. If compilation/regression fails, deliver that failure and request fresh authorization for any later build.
