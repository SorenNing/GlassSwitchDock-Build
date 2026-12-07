# 液态dock

Author / Maintainer: **Ning**. Package identity remains `com.ning.glassswitchdock` for in-place upgrades.

Desktop Dock and Floating Dock use Theseus Clear with the explicitly requested 0.1.27 lighting adjustment below. SpringBoard owns the icons, gestures and layout. The sole setting remains **启用 Dock 玻璃**, enabled by default.

## 0.1.29 — sharp background, reduced refraction and stronger dark edges

The user authorizes these changes relative to released 0.1.28: remove all background Gaussian passes and the 25-tap rim-backdrop average; render directly from the full-resolution sharp source with one composite pass and no blur scratch textures. Refraction displacement (`mergeParams.w`, `chainInner.x`, `glassOuter.x`) is multiplied by **0.75**. Current dark-edge/shadow contributions (`lensContour`, `lensFall.z`, the native negative colour delta, ring/drop-shadow amplitude) are multiplied by **1.8**; existing zero shadow amplitudes remain zero. Bright-edge and highlight parameters retain the existing 1.6 lighting gain, and Vendor files remain byte-for-byte unchanged. Uniform-cache identity/layout and the public parameter ABI are retained, but obsolete Gaussian pipeline/scratch allocation work is removed.

No frontend, Dock lifecycle/theme handoff, IPC, icons, gestures, preferences or geometry changes are authorized. CI must compare 12 actual-GPU scenes against a separate fixed-028 full-resolution oracle, preserve high-frequency background contrast, detect a real native dark-edge difference against an undimmed shader, and retain all 0.1.28 theme-handoff assertions. Portable checks are not device-performance or SpringBoard visual proof.

## 0.1.28 — appearance-transition handoff

Keep the live glass view and installed filter while the native Dock material is replaced. Dark/light rendering now reads the appearance bit already published with geometry, rather than replacing the filter route. A bounded one-second guard ignores only the outgoing native background crossfade during an actual appearance event; Dock/ancestor hiding still applies, and a weak, generation-checked one-shot completion applies the latest requested background alpha. No display-link, periodic polling or frame snapshot is added. The 0.1.27 optical renderer, shader, +60% fields, sampling and GPU passes are byte-for-byte unchanged. UIKit fixture regressions cover continuous alpha/layer identity and legitimate hiding, not a recording of a real SpringBoard transition; device verification remains necessary.

## 0.1.27 — requested lighting/shadow parameters +60%

Multiply only the 11 previously listed scalar fields by 1.6: rim glow, specular intensity/focus, contour, lens light amount, lens fall strength, highlight brightness/saturation/offset and shadow sigma/extent. Both light/dark modes use the same multiplier. Zero-valued ring shadow remains zero. Blur, refraction, geometry, opacity, shader bytes, GPU passes, frame cadence, animation and performance optimizations are unchanged. The change intentionally alters the lighting; this version is not pixel-identical to unmodified 0.1.26. CPU tests compare all 1152 uniform bytes to an independently adjusted frozen baseline; GPU tests compare against a test-only expected renderer with the same explicit adjustment.

Production renders through a custom CABackdropLayer filter and the compositor's live GPU source texture. No UIKit screenshots, CPU pixel readback, polling timers or frame-rate throttling are added.

## 0.1.26 — exact-output CPU optimizations

- Lock-free atomic route lookup for system Gaussian-filter traffic; unrelated filters immediately pass through.
- Four-entry, raw-float-bit keyed cache for unchanged glass uniforms and blur specifications. No cached background frames, no rounded geometry keys, no stale animation samples.
- Same-format Metal pipelines bypass per-frame Objective-C dictionary lookups. Device/library changes invalidate the cache.
- Shader, optical equations, texture formats, sampling resolutions, all five passes, blend/clear settings and animation hooks are frozen against released 0.1.25.
- Debian payload uses lossless XZ 9-extreme with a bounded dictionary. No signed executable or image is stripped or removed for compression. Original third-party copyright/license files remain intact.

`tools/test-local.py` executes the production CPU byte-equivalence and concurrent-route regressions. macOS CI separately compiles both genuine arm64/arm64e packages, runs the UIKit/Metal harness and strict Apple signature verification. Neither substitutes for device thermal/FPS measurements.
