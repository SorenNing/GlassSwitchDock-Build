# Dock-only build contract

- Scope: Theseus Clear desktop Dock glass only. No Glassify, UISwitch replacement, switch hooks or switch-specific test code.
- Build source set: 32 retained Theseus Swift implementation files plus two project Swift bridges; only the original Theseus Metal resource is packaged.
- Vendor manifest covers the retained Theseus subset and verifies hashes. The removed Switch vendor source is not compiled; the original slider feather constant was inlined to remove that source dependency.
- Preferences contain exactly one persisted key: `enabledDock`; one PreferenceLoader entry remains.
- Simulator harness retains Theseus Metal resource, Dock rendering, wallpaper capture, lifecycle and icon hit-testing checks.
- Native build/simulator requires macOS/Xcode. Portable checks are not hardware proof.
