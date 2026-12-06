#import "Bridge.h"
#import "NGDockIPC.h"
#import <objc/runtime.h>
#import <dlfcn.h>

typedef void (*NGHookFunction)(Class, SEL, IMP, IMP *);
static NGHookFunction gNGHook;
static void (*gDockLayout)(id, SEL);
static void (*gDockWindow)(id, SEL);
static void (*gDockTraits)(id, SEL, UITraitCollection *);
static void (*gDockSetBackgroundAlpha)(id, SEL, CGFloat);
static void (*gDockContrast)(id, SEL, id);
static void (*gDockSetBackgroundView)(id, SEL, id);
static void (*gFloatingLayout)(id, SEL);
static void (*gFloatingWindow)(id, SEL);
static void (*gFloatingTraits)(id, SEL, UITraitCollection *);
static void (*gFloatingSetBackgroundView)(id, SEL, id);

static void NGDockLayout(UIView *s, SEL c) {
    if (gDockLayout) gDockLayout(s, c);
    NGRefreshDock(s);
}
static void NGDockWindow(UIView *s, SEL c) {
    if (gDockWindow) gDockWindow(s, c);
    NGRefreshDock(s);
}
static void NGDockTraits(UIView *s, SEL c, UITraitCollection *prev) {
    if (gDockTraits) gDockTraits(s, c, prev);
    NGRefreshDock(s);
}
static void NGDockSetBackgroundAlpha(UIView *s, SEL c, CGFloat alpha) {
    if (NGDockHandleBackgroundAlpha(s, alpha)) {
        if (gDockSetBackgroundAlpha) gDockSetBackgroundAlpha(s, c, 0.0);
        NGRefreshDock(s);
        return;
    }
    if (gDockSetBackgroundAlpha) gDockSetBackgroundAlpha(s, c, alpha);
}
static void NGDockContrast(UIView *s, SEL c, id arg) {
    if (gDockContrast) gDockContrast(s, c, arg);
    NGRefreshDock(s);
}
static void NGDockSetBackgroundView(UIView *s, SEL c, id view) {
    if (gDockSetBackgroundView) gDockSetBackgroundView(s, c, view);
    NGRefreshDock(s);
}
static void NGFloatingLayout(UIView *s, SEL c) {
    if (gFloatingLayout) gFloatingLayout(s, c);
    NGRefreshDock(s);
}
static void NGFloatingWindow(UIView *s, SEL c) {
    if (gFloatingWindow) gFloatingWindow(s, c);
    NGRefreshDock(s);
}
static void NGFloatingTraits(UIView *s, SEL c, UITraitCollection *prev) {
    if (gFloatingTraits) gFloatingTraits(s, c, prev);
    NGRefreshDock(s);
}
static void NGFloatingSetBackgroundView(UIView *s, SEL c, id view) {
    if (gFloatingSetBackgroundView) gFloatingSetBackgroundView(s, c, view);
    NGRefreshDock(s);
}

static BOOL NGIsSpringBoard(void) {
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
    return [bundle isEqualToString:@"com.apple.springboard"] ||
           (!bundle.length && [NSProcessInfo.processInfo.processName isEqualToString:@"SpringBoard"]);
}

static void NGInstallMethod(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !gNGHook || !replacement || !original || *original) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    class_addMethod(cls, sel, method_getImplementation(method), method_getTypeEncoding(method));
    gNGHook(cls, sel, replacement, original);
}

static void NGResolveHookBackend(void) {
    if (gNGHook) return;
    gNGHook = (NGHookFunction)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
    if (gNGHook) return;
    const char *(*jbrootFn)(const char *) = (const char *(*)(const char *))dlsym(RTLD_DEFAULT, "jbroot");
    NSArray<NSString *> *paths = @[
        @"/usr/lib/libellekit.dylib",
        @"/usr/lib/libsubstrate.dylib",
        @"/var/jb/usr/lib/libellekit.dylib",
        @"/var/jb/usr/lib/libsubstrate.dylib",
        @"/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
    ];
    for (NSString *path in paths) {
        const char *resolved = jbrootFn ? jbrootFn(path.UTF8String) : path.UTF8String;
        if (!resolved) continue;
        void *handle = dlopen(resolved, RTLD_NOW | RTLD_LOCAL);
        if (handle) gNGHook = (NGHookFunction)dlsym(handle, "MSHookMessageEx");
        if (gNGHook) return;
    }
}

static void NGInstallDockHooks(void) {
    NGResolveHookBackend();
    Class dock = NSClassFromString(@"SBDockView");
    NGInstallMethod(dock, @selector(layoutSubviews), (IMP)NGDockLayout, (IMP *)&gDockLayout);
    NGInstallMethod(dock, @selector(didMoveToWindow), (IMP)NGDockWindow, (IMP *)&gDockWindow);
    NGInstallMethod(dock, @selector(traitCollectionDidChange:), (IMP)NGDockTraits, (IMP *)&gDockTraits);
    NGInstallMethod(dock, NSSelectorFromString(@"setBackgroundAlpha:"), (IMP)NGDockSetBackgroundAlpha, (IMP *)&gDockSetBackgroundAlpha);
    NGInstallMethod(dock, NSSelectorFromString(@"_backgroundContrastDidChange:"), (IMP)NGDockContrast, (IMP *)&gDockContrast);
    NGInstallMethod(dock, NSSelectorFromString(@"setBackgroundView:"), (IMP)NGDockSetBackgroundView, (IMP *)&gDockSetBackgroundView);

    Class floating = NSClassFromString(@"SBFloatingDockPlatterView");
    NGInstallMethod(floating, @selector(layoutSubviews), (IMP)NGFloatingLayout, (IMP *)&gFloatingLayout);
    NGInstallMethod(floating, @selector(didMoveToWindow), (IMP)NGFloatingWindow, (IMP *)&gFloatingWindow);
    NGInstallMethod(floating, @selector(traitCollectionDidChange:), (IMP)NGFloatingTraits, (IMP *)&gFloatingTraits);
    NGInstallMethod(floating, NSSelectorFromString(@"setBackgroundView:"), (IMP)NGFloatingSetBackgroundView, (IMP *)&gFloatingSetBackgroundView);
}

static void NGPrefsChangedCallback(CFNotificationCenterRef center, void *observer,
                                   CFStringRef name, const void *object, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NGPreferencesReload();
        NGRefreshAll();
    });
}

static void NGBackboardStateCallback(CFNotificationCenterRef center, void *observer,
                                     CFStringRef name, const void *object, CFDictionaryRef info) {
    NGDockHandleBackboardStateChange();
}

#ifndef NG_TESTING
static void NGFindExistingDocks(UIView *view, NSUInteger *budget) {
    if (!view || !*budget) return;
    (*budget)--;
    Class dockCls = NSClassFromString(@"SBDockView");
    Class floatingCls = NSClassFromString(@"SBFloatingDockPlatterView");
    if ((dockCls && [view isKindOfClass:dockCls]) ||
        (floatingCls && [view isKindOfClass:floatingCls])) {
        NGRefreshDock(view);
    }
    for (UIView *child in view.subviews) NGFindExistingDocks(child, budget);
}

static void NGScanAllWindows(void) {
    NSUInteger budget = 2400;
    NSMutableOrderedSet<UIWindow *> *windows = [NSMutableOrderedSet orderedSet];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class]) {
            [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
    }
    [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
    for (UIWindow *window in windows) {
        NGFindExistingDocks(window, &budget);
    }
}

__attribute__((constructor)) static void NGInitialize(void) {
    if (!NGIsSpringBoard()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            NGPreferencesReload();
            CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
            CFNotificationCenterAddObserver(darwin, NULL, NGPrefsChangedCallback,
                                            CFSTR(NG_DOCK_PREFS_CHANGED_NOTIFY), NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, NGBackboardStateCallback,
                                            CFSTR(NG_DOCK_BACKBOARD_READY_NOTIFY), NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, NGBackboardStateCallback,
                                            CFSTR(NG_DOCK_BACKBOARD_SAFEMODE_NOTIFY), NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            static const int64_t kDelaysSec[] = {0, 1, 3, 6};
            for (NSUInteger i = 0; i < 4; ++i) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kDelaysSec[i] * NSEC_PER_SEC),
                               dispatch_get_main_queue(), ^{
                    NGInstallDockHooks();
                    NGScanAllWindows();
                });
            }
        });
    });
}
#endif
