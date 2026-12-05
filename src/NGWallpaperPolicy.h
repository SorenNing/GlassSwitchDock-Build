#pragma once
#include <stdbool.h>
#include <stdint.h>

static inline bool NGWallpaperFrameExpired(bool hasFrame, bool sameWindow, double lastSuccess, double now) {
    return hasFrame && (!sameWindow || now-lastSuccess>2.0);
}
static inline bool NGWallpaperCanPublish(uint64_t capturedEpoch, uint64_t currentEpoch, bool attached, bool sourceAttached) {
    return capturedEpoch==currentEpoch && attached && sourceAttached;
}
static inline bool NGDockFrameCurrent(uint64_t token, uint64_t currentToken, uint64_t sourceEpoch, uint64_t currentSourceEpoch, bool hasFrame) {
    return token==currentToken && sourceEpoch==currentSourceEpoch && hasFrame;
}
