#import "Bridge.h"
static BOOL gNGDockEnabled=YES;
static NSInteger gNGDockStyle=0;
void NGPreferencesReload(void) {
    NSDictionary *data=NGReadPreferences(); id dk=data[@"enabledDock"];
    gNGDockEnabled=[dk isKindOfClass:NSNumber.class] ? [dk boolValue] : YES;
    gNGDockStyle=[data[@"dockStyle"] integerValue]==1 ? 1 : 0;
}
BOOL NGDockEnabled(void) { return gNGDockEnabled; }
NSInteger NGDockStyle(void) { return gNGDockStyle; }
void NGRefreshAll(void) { NGRefreshDocks(); }
