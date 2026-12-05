#import <notify.h>

static BOOL gNGDockAppPaused;
static BOOL gNGDockLocked;
static void NGDockResetAll(void);
static void NGDockObserveLifecycle(void) {
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
            UIApplicationDidBecomeActiveNotification, UISceneWillDeactivateNotification, UISceneDidActivateNotification]) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if ([note.name isEqualToString:UIApplicationWillResignActiveNotification] ||
                [note.name isEqualToString:UIApplicationDidEnterBackgroundNotification]) gNGDockAppPaused=YES;
            else if ([note.name isEqualToString:UIApplicationDidBecomeActiveNotification]) gNGDockAppPaused=NO;
            NGDockResetAll();
        }];
    }
#ifndef NG_TESTING
    // Read lock state only. Never signal/restart SpringBoard or alter lock state.
    static int lockToken;
    if (notify_register_dispatch("com.apple.springboard.lockstate", &lockToken, dispatch_get_main_queue(), ^(int token) {
        uint64_t locked=0;
        if (notify_get_state(token,&locked)==NOTIFY_STATUS_OK) {
            gNGDockLocked=locked!=0; NGDockResetAll();
        }
    })==NOTIFY_STATUS_OK) {
        uint64_t locked=0;
        if (notify_get_state(lockToken,&locked)==NOTIFY_STATUS_OK) gNGDockLocked=locked!=0;
    }
#endif
}
