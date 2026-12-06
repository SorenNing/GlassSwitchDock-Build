# Exact-output Dock build contract

- Scope: Theseus Clear desktop/Floating Dock only; no switch replacement or new settings.
- Frontend: SpringBoard-only CABackdropLayer bridge. Backend: backboardd-only Metal renderer.
- Visual baseline: released 0.1.25, commit e51729f3125251e4ebcd316a5bcbb5a921c2f6c1, preserved exactly in 0.1.26. In 0.1.27 the user authorizes only a 1.6 multiplier on rimGlow, specularIntensity, specularFocus, lensContour, lensLight.x, lensFall.z, glassHighlight.xyz and glassShadow.zw. Zero stays zero; mode flags and all other fields stay unchanged. Strip only that exact gain block before validating the original frozen function hashes. Do not change shader, blur resolution, other optical values, pass order, blend state, opacity, frame cadence or animation callbacks.
- All Vendor files and copyright/license notices remain unchanged. The retained 32 Swift files and two bridges are for the original renderer comparison harness, not production screenshot capture.
- Persisted key/domain/upgrade identity remain `enabledDock` / `com.ning.glassswitchdock`.
- Author and Maintainer are Ning; user-visible plugin/PreferenceLoader title is exactly 液态dock.
- Compression changes only the Debian archive representation, never installed payload bytes or signatures. Require deterministic bytes, raw USTAR equality and a real dpkg roundtrip when available.
- Portable CPU checks and simulator UIKit/Metal checks are distinct. Hardware thermal/FPS results require device verification.
