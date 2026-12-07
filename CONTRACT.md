# Exact-output Dock build contract

## Current 0.1.29 scoped override
The following historical 0.1.25–0.1.28 exact-output clauses remain the baseline except for this explicitly authorized override: no background Gaussian or 25-tap rim averaging, full-resolution sharp input, refraction displacement amplitude ×0.75, and current dark-edge/shadow contribution ×1.8. Keep the existing 1.6 bright/highlight parameters, zero-valued shadows, Vendor bytes, frontend/theme handoff, IPC, public ABI, settings, icons, gestures and geometry unchanged. Remove blur scratch/pipelines rather than merely setting blur intensity to zero. A separate fixed-028 oracle, 12 native GPU comparisons, high-frequency contrast and native dark-edge negative control are mandatory; original theme and health checks remain mandatory. This supersedes only the old blur/output-baseline assertions that conflict with the new optical request. No device install, injection, restart or software-source publication is authorized by this build.

## Historical baseline

- Scope: Theseus Clear desktop/Floating Dock only; no switch replacement or new settings.
- Frontend: SpringBoard-only CABackdropLayer bridge. Backend: backboardd-only Metal renderer.
- Visual baseline: released 0.1.25, commit e51729f3125251e4ebcd316a5bcbb5a921c2f6c1, preserved exactly in 0.1.26. In 0.1.27 the user authorizes only a 1.6 multiplier on rimGlow, specularIntensity, specularFocus, lensContour, lensLight.x, lensFall.z, glassHighlight.xyz and glassShadow.zw. Zero stays zero; mode flags and all other fields stay unchanged. Strip only that exact gain block before validating the original frozen function hashes. Do not change shader, blur resolution, other optical values, pass order, blend state, opacity, frame cadence or animation callbacks.
- All Vendor files and copyright/license notices remain unchanged. The retained 32 Swift files and two bridges are for the original renderer comparison harness, not production screenshot capture.
- Persisted key/domain/upgrade identity remain `enabledDock` / `com.ning.glassswitchdock`.
- Author and Maintainer are Ning; user-visible plugin/PreferenceLoader title is exactly 液态dock.
- Compression changes only the Debian archive representation, never installed payload bytes or signatures. Require deterministic bytes, raw USTAR equality and a real dpkg roundtrip when available.
- Portable CPU checks and simulator UIKit/Metal checks are distinct. Hardware thermal/FPS results require device verification.
