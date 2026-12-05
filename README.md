# GlassSwitchDock — Dock only

This package now does one thing: replace the desktop Dock background with **Theseus Clear** liquid glass. The Glassify material, its sources/resources, all switch replacements and their runtime hooks have been removed. Native iOS switches remain untouched.

The sole setting is **启用 Dock 玻璃** (enabled by default). The package identifier remains `com.ning.glassswitchdock` for upgrade compatibility; the obsolete `enabledSwitch` and `dockStyle` preferences are no longer read or written.

System Dock icons, position, launching, dragging and hit-testing remain system-owned. Portable tests verify the application-scene-first source order; actual SpringBoard scene capture requires device verification. The Dock never captures itself, and the wallpaper source remains a fallback when the application surface is unavailable.
