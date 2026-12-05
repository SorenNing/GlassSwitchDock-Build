#import "Bridge.h"
#import <objc/runtime.h>
#import <dlfcn.h>

typedef void (*NGHookFunction)(Class, SEL, IMP, IMP *);
static NGHookFunction gNGHook;
static void (*gDockLayout)(id,SEL), (*gDockWindow)(id,SEL);
static void (*gFloatingLayout)(id,SEL), (*gFloatingWindow)(id,SEL);

static void NGDockLayout(UIView *s,SEL c) { if (gDockLayout) gDockLayout(s,c); NGRefreshDock(s); }
static void NGDockWindow(UIView *s,SEL c) { if (gDockWindow) gDockWindow(s,c); NGRefreshDock(s); }
static void NGFloatingLayout(UIView *s,SEL c) { if (gFloatingLayout) gFloatingLayout(s,c); NGRefreshDock(s); }
static void NGFloatingWindow(UIView *s,SEL c) { if (gFloatingWindow) gFloatingWindow(s,c); NGRefreshDock(s); }

static void NGInstallMethod(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !gNGHook || !replacement || !original || *original) return;
    Method method = class_getInstanceMethod(cls,sel); if (!method) return;
    class_addMethod(cls,sel,method_getImplementation(method),method_getTypeEncoding(method));
    gNGHook(cls,sel,replacement,original);
}

static void NGChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{ NGPreferencesReload(); NGRefreshAll(); });
}

#ifndef NG_TESTING
__attribute__((constructor)) static void NGInitialize(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NGPreferencesReload();
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,NGChanged,
            CFSTR("com.ning.glassswitchdock/changed"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
        gNGHook = (NGHookFunction)dlsym(RTLD_DEFAULT,"MSHookMessageEx");
        if (!gNGHook) {
            for (NSString *path in @[@"/usr/lib/libsubstrate.dylib",@"/var/jb/usr/lib/libsubstrate.dylib"]) {
                void *handle=dlopen(path.UTF8String,RTLD_NOW|RTLD_LOCAL);
                if (handle) gNGHook=(NGHookFunction)dlsym(handle,"MSHookMessageEx");
                if (gNGHook) break;
            }
        }
        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) {
            Class dock=NSClassFromString(@"SBDockView");
            NGInstallMethod(dock,@selector(layoutSubviews),(IMP)NGDockLayout,(IMP *)&gDockLayout);
            NGInstallMethod(dock,@selector(didMoveToWindow),(IMP)NGDockWindow,(IMP *)&gDockWindow);
            Class floating=NSClassFromString(@"SBFloatingDockPlatterView");
            NGInstallMethod(floating,@selector(layoutSubviews),(IMP)NGFloatingLayout,(IMP *)&gFloatingLayout);
            NGInstallMethod(floating,@selector(didMoveToWindow),(IMP)NGFloatingWindow,(IMP *)&gFloatingWindow);
        }
    });
}
#endif
