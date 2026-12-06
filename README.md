# 液态dock

Author / Maintainer: **Ning**. Package identity remains `com.ning.glassswitchdock` for in-place upgrades.

Desktop Dock and Floating Dock retain the released 0.1.25 Theseus Clear appearance. SpringBoard owns the icons, gestures and layout. The sole setting remains **启用 Dock 玻璃**, enabled by default.

Production renders through a custom CABackdropLayer filter and the compositor's live GPU source texture. No UIKit screenshots, CPU pixel readback, polling timers or frame-rate throttling are added.

## 0.1.26 — exact-output CPU optimizations

- Lock-free atomic route lookup for system Gaussian-filter traffic; unrelated filters immediately pass through.
- Four-entry, raw-float-bit keyed cache for unchanged glass uniforms and blur specifications. No cached background frames, no rounded geometry keys, no stale animation samples.
- Same-format Metal pipelines bypass per-frame Objective-C dictionary lookups. Device/library changes invalidate the cache.
- Shader, optical equations, texture formats, sampling resolutions, all five passes, blend/clear settings and animation hooks are frozen against released 0.1.25.
- Debian payload uses lossless XZ 9-extreme with a bounded dictionary. No signed executable or image is stripped or removed for compression. Original third-party copyright/license files remain intact.

`tools/test-local.py` executes the production CPU byte-equivalence and concurrent-route regressions. macOS CI separately compiles both genuine arm64/arm64e packages, runs the UIKit/Metal harness and strict Apple signature verification. Neither substitutes for device thermal/FPS measurements.
