#import "Bridge.h"
#import <objc/runtime.h>
#import <dlfcn.h>

// Declarations precede every use. No UIKit-wide method or control is hooked.
typedef void (*NGHookFunction)(Class, SEL, IMP, IMP *);
static NGHookFunction gNGHook;
static void (*gDockLayout)(id,SEL), (*gDockWindow)(id,SEL);
static void (*gFloatingLayout)(id,SEL), (*gFloatingWindow)(id,SEL);
void NGDockLogStage(NGDockStage stage, Class dockClass, NSInteger style, NSUInteger flags) {
    if (!NSThread.isMainThread || stage>=NGDockStageCount) return;
    static uint64_t seen[128];
    static NSUInteger count;
    NSUInteger kind=[dockClass isSubclassOfClass:NSClassFromString(@"SBFloatingDockPlatterView")] ? 1 :
        [dockClass isSubclassOfClass:NSClassFromString(@"SBDockView")] ? 0 : 2;
    NSUInteger slot=kind*2+(style==1 ? 1 : 0);
    uint64_t key=((uint64_t)stage<<48)|((uint64_t)slot<<40)|(flags&0xffffffffu);
    for (NSUInteger i=0;i<count;i++) if (seen[i]==key) return;
    if (count>=128) return;
    seen[count++]=key;
    static NSString *const names[]={@"loaded",@"hook-pending",@"hook-ready",@"hook-called",
        @"mount-enter",@"mount-rejected",@"resources-missing",@"renderer-missing",@"mounted",
        @"suspended",@"source-pending",@"source-ready",@"gpu-waiting",@"gpu-ready",@"restored",
        @"discovery",@"capture-failed",@"bridge-state"};
    // No paths, image hashes/pixels, capture rectangles, or arbitrary object dumps.
    NSLog(@"[GlassDynamicDock] diagnostic=presentation-v2 stage=%@ dock=%lu style=%ld flags=%lu",
        names[stage],(unsigned long)kind,(long)style,(unsigned long)flags);
}
static void NGDockLayout(UIView *s,SEL c) { if (gDockLayout) gDockLayout(s,c); NGDockLogStage(NGDockStageHookCalled,s.class,NGDockStyle(),0); NGRefreshDock(s); }
static void NGDockWindow(UIView *s,SEL c) { if (gDockWindow) gDockWindow(s,c); NGDockLogStage(NGDockStageHookCalled,s.class,NGDockStyle(),0); NGRefreshDock(s); }
static void NGFloatingLayout(UIView *s,SEL c) { if (gFloatingLayout) gFloatingLayout(s,c); NGDockLogStage(NGDockStageHookCalled,s.class,NGDockStyle(),0); NGRefreshDock(s); }
static void NGFloatingWindow(UIView *s,SEL c) { if (gFloatingWindow) gFloatingWindow(s,c); NGDockLogStage(NGDockStageHookCalled,s.class,NGDockStyle(),0); NGRefreshDock(s); }
static BOOL NGIsSpringBoard(void) {
    NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
    return [bundle isEqualToString:@"com.apple.springboard"] ||
        (!bundle.length && [NSProcessInfo.processInfo.processName isEqualToString:@"SpringBoard"]);
}
static void NGInstallMethod(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !gNGHook || !replacement || !original || *original) return;
    Method method=class_getInstanceMethod(cls,sel); if (!method) return;
    // Materialize an inherited method locally; never replace UIView's method.
    class_addMethod(cls,sel,method_getImplementation(method),method_getTypeEncoding(method));
    gNGHook(cls,sel,replacement,original);
}
void NGInstallDockHooks(void) {
#ifndef NG_TESTING
    if (!NGIsSpringBoard()) return;
#endif
    if (!gNGHook) {
        gNGHook=(NGHookFunction)dlsym(RTLD_DEFAULT,"MSHookMessageEx");
        NSMutableArray<NSString *> *paths=[NSMutableArray array];
        NSString *prefix=NGInstallPrefix();
        if (prefix.length) [paths addObject:[prefix stringByAppendingPathComponent:@"usr/lib/libsubstrate.dylib"]];
        [paths addObjectsFromArray:@[@"/usr/lib/libsubstrate.dylib",@"/var/jb/usr/lib/libsubstrate.dylib",
            @"/usr/lib/libellekit.dylib",@"/var/jb/usr/lib/libellekit.dylib"]];
        for (NSString *path in paths) {
            if (gNGHook) break;
            void *handle=dlopen(path.UTF8String,RTLD_NOW|RTLD_LOCAL);
            if (handle) gNGHook=(NGHookFunction)dlsym(handle,"MSHookMessageEx");
        }
    }
    Class dock=NSClassFromString(@"SBDockView");
    NGInstallMethod(dock,@selector(layoutSubviews),(IMP)NGDockLayout,(IMP *)&gDockLayout);
    NGInstallMethod(dock,@selector(didMoveToWindow),(IMP)NGDockWindow,(IMP *)&gDockWindow);
    Class floating=NSClassFromString(@"SBFloatingDockPlatterView");
    NGInstallMethod(floating,@selector(layoutSubviews),(IMP)NGFloatingLayout,(IMP *)&gFloatingLayout);
    NGInstallMethod(floating,@selector(didMoveToWindow),(IMP)NGFloatingWindow,(IMP *)&gFloatingWindow);
    NGDockLogStage(gDockLayout && gDockWindow ? NGDockStageHookReady : NGDockStageHookPending,
        dock,NGDockStyle(),(gNGHook ? 1u : 0u)|(gDockLayout ? 2u : 0u)|(gDockWindow ? 4u : 0u));
    NGDockLogStage(gFloatingLayout && gFloatingWindow ? NGDockStageHookReady : NGDockStageHookPending,
        floating,NGDockStyle(),(gNGHook ? 1u : 0u)|(gFloatingLayout ? 2u : 0u)|(gFloatingWindow ? 4u : 0u));
}
#ifdef NG_TESTING
static void NGTestHook(Class cls,SEL sel,IMP replacement,IMP *original) {
    Method method=class_getInstanceMethod(cls,sel);
    *original=class_replaceMethod(cls,sel,replacement,method_getTypeEncoding(method));
}
void NGTestInstallDockHooks(void) { gNGHook=NGTestHook; NGInstallDockHooks(); }
#endif
static void NGChanged(CFNotificationCenterRef center,void *observer,CFStringRef name,const void *object,CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{ NGPreferencesReload(); NGRefreshAll(); });
}
#ifndef NG_TESTING
static void NGFindExistingDocks(UIView *view,NSUInteger *budget) {
    if (!view || !*budget) return; (*budget)--;
    if ([view isKindOfClass:NSClassFromString(@"SBDockView")] || [view isKindOfClass:NSClassFromString(@"SBFloatingDockPlatterView")]) NGRefreshDock(view);
    for (UIView *child in view.subviews) NGFindExistingDocks(child,budget);
}
#endif
#ifndef NG_TESTING
__attribute__((constructor)) static void NGInitialize(void) {
    if (!NGIsSpringBoard()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            NGPreferencesReload();
            NGDockLogStage(NGDockStageLoaded,Nil,NGDockStyle(),
                (NGDockEnabled() ? 1u : 0u)|(NGInstallPrefix()!=nil ? 2u : 0u)|(NGBundleResources()!=nil ? 4u : 0u));
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,NGChanged,
                CFSTR("com.ning.glassswitchdock/changed"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            // Retry missing classes/runtime only; individual original IMP guards prevent duplicate hooks.
            for (NSUInteger attempt=0;attempt<4;attempt++) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(attempt*2*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                    NGInstallDockHooks(); NSUInteger budget=2000;
                    for (UIWindow *window in UIApplication.sharedApplication.windows) NGFindExistingDocks(window,&budget);
                });
            }
        });
    });
}
#endif
