# Exact-output Dock build contract

## Current 0.1.30 scoped override
The following historical 0.1.25–0.1.29 exact-output clauses remain the baseline except for this explicitly authorized override (Option B + 0.1.30 edge glow -40%, shadows -20%, and strict zero-visual-change stutter/thermal optimization):
- Remove all 4 background Gaussian passes, blur scratch textures/pipelines and the 25-tap rim-backdrop convolution; render directly from full-resolution sharp input in one composite pass.
- Multiply refraction displacement amplitudes (`mergeParams.w`, `chainInner.x`, `glassOuter.x`) by 0.75.
- Scale the visible `glassRimComposite` edge line/inner-glow delta by 0.6 (`-40%`, `mix(clamp(color, 0, 1), clamp(color + light * (glassVibrancy(...) - color), 0, 1), 0.6f)` when `light > 0`) in the derived shader.
- Scale both active shadow strengths by 0.8 (`-20%` vs 0.1.29): inner ring shadow (`glassShadow.x = 0.06f * 1.8f * 0.8f = 0.0864f`) and unclipped native host `CALayer` outer drop shadow (`0.10/0.14 × 1.8 × 0.8 = 0.144/0.2016`, cached `shadowPath`, alpha-linked and restored on disable/safe-mode; Metal `glassShadow.y` remains 0), while retaining the analytic AA dark rim contour (`1.8×`) before edge light/glow.
- Eliminate dead native-glass GPU shader work, per-frame Metal descriptor/merge-buffer churn, and per-layout SpringBoard main-thread KVC/selector allocations while preserving byte-exact GPU output vs an independent unoptimized oracle and all 0.1.28 theme-handoff/lifecycle semantics.
- Keep all Vendor bytes, IPC, public ABI, settings (`enabledDock`), icons, gestures and geometry unchanged. All 028->029 frontend hunks are explicitly tracked and reversible to pinned 0.1.28/0.1.25 hashes. No device install, injection, restart or software-source publication is authorized by this build.

## Historical baseline

- Scope: Theseus Clear desktop/Floating Dock only; no switch replacement or new settings.
- Frontend: SpringBoard-only CABackdropLayer bridge. Backend: backboardd-only Metal renderer.
- Visual baseline: released 0.1.25, commit e51729f3125251e4ebcd316a5bcbb5a921c2f6c1, preserved exactly in 0.1.26. In 0.1.27 the user authorizes only a 1.6 multiplier on rimGlow, specularIntensity, specularFocus, lensContour, lensLight.x, lensFall.z, glassHighlight.xyz and glassShadow.zw. Zero stays zero; mode flags and all other fields stay unchanged. Strip only that exact gain block before validating the original frozen function hashes. Do not change shader, blur resolution, other optical values, pass order, blend state, opacity, frame cadence or animation callbacks.
- All Vendor files and copyright/license notices remain unchanged. The retained 32 Swift files and two bridges are for the original renderer comparison harness, not production screenshot capture.
- Persisted key/domain/upgrade identity remain `enabledDock` / `com.ning.glassswitchdock`.
- Author and Maintainer are Ning; user-visible plugin/PreferenceLoader title is exactly 液态dock.
- Compression changes only the Debian archive representation, never installed payload bytes or signatures. Require deterministic bytes, raw USTAR equality and a real dpkg roundtrip when available.
- Portable CPU checks and simulator UIKit/Metal checks are distinct. Hardware thermal/FPS results require device verification.
