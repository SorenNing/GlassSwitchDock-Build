# Dock-only verification

Portable verification checks Dock-only source boundaries, retained Theseus source hashes, one preference key, resource integration and native report validation. `tests/run-simulator.sh` is a local macOS/Xcode UIKit simulator harness; it exercises the Theseus Metal renderer, Dock lifecycle, live backdrop updates and icon interaction. No switch tests or Glassify resources are included. Simulator results are not hardware proof.
