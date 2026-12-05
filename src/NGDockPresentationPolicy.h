#pragma once
#include <stdbool.h>

// Binary-exact, nonzero prewarm opacity. CALayer stores opacity as float;
// decimal 0.001 rounds ABOVE the <=0.001 native-retention contract.
static inline double NGDockPendingAlpha(void) { return 1.0 / 2048.0; }

// A first frame is not a completed presentation. Retry even when the input
// bitmap is unchanged (e.g. renderer stopped before its first GPU callback).
static inline bool NGDockNeedsRender(bool changed, bool dirty, bool ready, bool waiting) {
    return changed || dirty || (!ready && !waiting);
}
