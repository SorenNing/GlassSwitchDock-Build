#import "NGHarness.h"
#import <objc/runtime.h>
extern void NGTestInstallDockHooks(void);

void NGRunHookTests(NGRecorder *r,UIView *root,dispatch_block_t completion) {
    IMP nativeView=class_getMethodImplementation(UIView.class,@selector(layoutSubviews));
    IMP nativeSwitch=class_getMethodImplementation(UISwitch.class,@selector(layoutSubviews));
    NGTestInstallDockHooks();
    IMP dock=class_getMethodImplementation(SBDockView.class,@selector(layoutSubviews));
    IMP floating=class_getMethodImplementation(SBFloatingDockPlatterView.class,@selector(layoutSubviews));
    for (NSUInteger i=0;i<10;i++) NGTestInstallDockHooks();
    [r check:dock==class_getMethodImplementation(SBDockView.class,@selector(layoutSubviews)) &&
        floating==class_getMethodImplementation(SBFloatingDockPlatterView.class,@selector(layoutSubviews))
        name:@"hooks.install_once_per_method" evidence:@{@"attempts":@11}];
    [r check:nativeView==class_getMethodImplementation(UIView.class,@selector(layoutSubviews)) &&
        nativeSwitch==class_getMethodImplementation(UISwitch.class,@selector(layoutSubviews)) &&
        !NSClassFromString(@"NGTheseusSwitch") && !NSClassFromString(@"GLSSwitch")
        name:@"hooks.no_global_uiview_or_switch_hook" evidence:@{@"scope":@"only two Dock classes"}];
    NGWritePreferences(YES,0);
    SBDockView *view=[[SBDockView alloc] initWithFrame:CGRectMake(15,366,root.bounds.size.width-30,84)];
    [root addSubview:view];
    SBFloatingDockPlatterView *platter=[[SBFloatingDockPlatterView alloc] initWithFrame:CGRectMake(15,480,root.bounds.size.width-30,84)];
    [root addSubview:platter];
    [view setNeedsLayout]; [view layoutIfNeeded];
    [platter setNeedsLayout]; [platter layoutIfNeeded];
    // No direct NGRefreshDock call: this must enter through the installed window/layout hook.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.15*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        [r check:NGDockDiagnostics(view).count>0 name:@"hooks.window_layout_reaches_binding" evidence:NGDockDiagnostics(view)];
        [r check:![SBFloatingDockPlatterView isSubclassOfClass:SBDockView.class] &&
            NGDockDiagnostics(platter).count>0 name:@"hooks.independent_floating_window_layout_reaches_binding"
            evidence:NGDockDiagnostics(platter)];
        NGRemoveDock(view); [view removeFromSuperview];
        NGRemoveDock(platter); [platter removeFromSuperview]; completion();
    });
}
