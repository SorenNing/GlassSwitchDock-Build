#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

// Loader paths may be physical RootHide, /var/jb, or virtual/rootful paths.
// A zero-length prefix is a recognized filesystem root, NEVER a relative path.
static inline bool NGResourcePrefixLength(const char *path, size_t *length) {
    if (!path || path[0]!='/' || !length) return false;
    const char *suffixes[]={
        "/Library/MobileSubstrate/DynamicLibraries/GlassSwitchDock.dylib",
        "/usr/lib/TweakInject/GlassSwitchDock.dylib",
        "/Library/PreferenceBundles/GlassSwitchDockPrefs.bundle/GlassSwitchDockPrefs"
    };
    size_t size=strlen(path);
    for (size_t i=0;i<sizeof(suffixes)/sizeof(suffixes[0]);i++) {
        size_t suffixSize=strlen(suffixes[i]);
        if (size>=suffixSize && strcmp(path+size-suffixSize,suffixes[i])==0) {
            *length=size-suffixSize; return true;
        }
    }
    return false;
}
