#import "Bridge.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import "NGWallpaperBackdrop.h"

static char kNGDockBindingKey;
static NSHashTable<UIView *> *NGSeenDocks(void) {
    static NSHashTable *seen; static dispatch_once_t once;
    dispatch_once(&once, ^{ seen = [NSHashTable weakObjectsHashTable]; }); return seen;
}

static UIView *NGDockBackground(UIView *dock) {
    SEL getter = NSSelectorFromString(@"backgroundView");
    if ([dock respondsToSelector:getter]) {
        NSMethodSignature *signature = [dock methodSignatureForSelector:getter];
        if (signature.numberOfArguments == 2 && signature.methodReturnType[0] == '@') {
            id object = ((id(*)(id,SEL))objc_msgSend)(dock,getter);
            if ([object isKindOfClass:UIView.class] && object != dock) return object;
        }
    }
    for (NSString *name in @[@"_backgroundView", @"_backgroundMaterialView"]) {
        Ivar ivar = class_getInstanceVariable(dock.class,name.UTF8String);
        if (ivar && ivar_getTypeEncoding(ivar)[0] == '@') {
            id object = object_getIvar(dock,ivar);
            if ([object isKindOfClass:UIView.class] && object != dock) return object;
        }
    }
    return nil;
}

@interface NGDockBinding : NSObject
@property(nonatomic,weak) UIView *dock;
@property(nonatomic,weak) UIView *background;
@property(nonatomic,strong) UIView *glass;
@property(nonatomic,strong) NGWallpaperBackdrop *wallpaper;
@property(nonatomic) CGFloat radius;
@property(nonatomic) CGFloat backgroundAlpha;
@property(nonatomic) BOOL ready;
@property(nonatomic) BOOL updating;
@property(nonatomic) BOOL queued;
@property(nonatomic) BOOL dirty;
@property(nonatomic) BOOL suspended;
@property(nonatomic) NSUInteger renderedGeneration;
@property(nonatomic) NSUInteger renderRequests;
@property(nonatomic) NSUInteger idlePolls;
@property(nonatomic) NSUInteger lastPollAttempts;
@property(nonatomic,strong) UITraitCollection *lastTraits;
@property(nonatomic,strong) NSTimer *timer;
@end
@implementation NGDockBinding
- (void)dealloc { [_timer invalidate]; }
@end

static void NGDockRestore(NGDockBinding *binding) {
    if (!binding) return;
    [binding.timer invalidate]; binding.timer = nil;
    [(id<NGGlassComponent>)binding.glass setRenderingActive:NO];
    [binding.glass removeFromSuperview];
    [binding.wallpaper removeFromSuperview];
    binding.background.alpha = binding.backgroundAlpha;
}

void NGRemoveDock(UIView *dock) {
    NGDockBinding *binding = objc_getAssociatedObject(dock,&kNGDockBindingKey);
    NGDockRestore(binding);
    objc_setAssociatedObject(dock,&kNGDockBindingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL NGDockVisible(NGDockBinding *binding) {
    UIView *dock=binding.dock;
    if (!dock.window || binding.background.hidden || dock.window.hidden) return NO;
    for (UIView *v=dock;v;v=v.superview) {
        CALayer *shown=v.layer.presentationLayer ?: v.layer;
        if (v.hidden || shown.opacity<=0.01) return NO;
    }
    CGRect rect=[dock convertRect:dock.bounds toView:dock.window];
    return !CGRectIsEmpty(CGRectIntersection(rect,dock.window.bounds));
}

static void NGDockSetVisibility(NGDockBinding *binding, BOOL ready) {
    [UIView performWithoutAnimation:^{
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        CGFloat nativeAlpha=ready ? 0 : binding.backgroundAlpha;
        CGFloat glassAlpha=ready ? binding.backgroundAlpha : 0;
        if (binding.background.alpha!=nativeAlpha) binding.background.alpha=nativeAlpha;
        if (binding.glass.alpha!=glassAlpha) binding.glass.alpha=glassAlpha;
        [CATransaction commit];
    }];
}

static void NGDockMarkReady(NGDockBinding *binding) {
    if (!binding || !binding.wallpaper.hasFrame || !NGDockVisible(binding) || !NGDockEnabled()) return;
    if (objc_getAssociatedObject(binding.dock,&kNGDockBindingKey)!=binding) return;
    binding.ready=YES;
    NGDockSetVisibility(binding,YES);
}

static void NGDockUpdateBackdrop(NGDockBinding *binding, BOOL force) {
    if (!binding || binding.updating || objc_getAssociatedObject(binding.dock,&kNGDockBindingKey)!=binding) return;
    binding.updating=YES;
    @try {
        if (!NGDockVisible(binding)) {
            if (!binding.suspended) {
                binding.suspended=YES;
                [(id<NGGlassComponent>)binding.glass setRenderingActive:NO];
            }
            return;
        }
        if (binding.suspended) { binding.suspended=NO; binding.dirty=YES; binding.idlePolls=0; binding.wallpaper.captureInterval=0.25; }
        if (![binding.wallpaper updateForDock:binding.dock background:binding.background force:force]) {
            if (!binding.wallpaper.hasFrame) {
                binding.ready=NO;
                [(id<NGGlassComponent>)binding.glass setRenderingActive:NO];
                NGDockSetVisibility(binding,NO);
            }
            return;
        }
        NSUInteger generation=binding.wallpaper.generation;
        BOOL changed=generation!=binding.renderedGeneration;
        BOOL geometryChanged=binding.dirty;
        if (!changed && !geometryChanged) return;
        binding.idlePolls=0; binding.wallpaper.captureInterval=0.25;
        binding.renderedGeneration=generation; binding.lastPollAttempts=binding.wallpaper.captureAttempts;
        binding.dirty=NO; binding.renderRequests++;
        {
            id<NGGlassComponent> component=(id)binding.glass;
            if (geometryChanged) [component configureWithRadius:binding.radius source:binding.wallpaper excluded:@[]];
            [component setRenderingActive:YES];
            [component invalidateBackdrop];

        }
    } @finally { binding.updating=NO; }
}

static void NGDockArmPoll(NGDockBinding *binding) {
    if (!binding || binding.timer || !binding.dock.window) return;
    NSTimeInterval interval=binding.suspended ? 1.0 : binding.wallpaper.captureInterval;
    __weak NGDockBinding *weak=binding;
    binding.timer=[NSTimer timerWithTimeInterval:interval repeats:NO block:^(NSTimer *timer) {
        NGDockBinding *b=weak;
        if (!b) return;
        b.timer=nil;
        if (!b.dock.window || objc_getAssociatedObject(b.dock,&kNGDockBindingKey)!=b) return;
        if (!NGDockEnabled()) { NGRefreshDock(b.dock); return; }
        NGDockUpdateBackdrop(b,NO);
        NGDockArmPoll(b);
    }];
    binding.timer.tolerance=interval*0.05;
    [NSRunLoop.mainRunLoop addTimer:binding.timer forMode:NSRunLoopCommonModes];
}

static void NGDockSchedule(NGDockBinding *binding) {
    if (!binding || binding.queued) return;
    binding.queued=YES;
    __weak NGDockBinding *weak=binding;
    dispatch_async(dispatch_get_main_queue(), ^{
        NGDockBinding *b=weak;
        if (!b || objc_getAssociatedObject(b.dock,&kNGDockBindingKey)!=b) return;
        b.queued=NO;
        NGDockUpdateBackdrop(b,NO);
        NGDockArmPoll(b);
    });
}

#ifdef NG_TESTING
NSDictionary *NGDockDiagnostics(UIView *dock) {
    NGDockBinding *b=objc_getAssociatedObject(dock,&kNGDockBindingKey);
    if (!b) return @{};
    return @{@"renderRequests":@(b.renderRequests),@"ready":@(b.ready),@"suspended":@(b.suspended),
        @"queued":@(b.queued),@"wallpaper":b.wallpaper.diagnostics ?: @{}};
}
#endif

void NGRefreshDock(UIView *dock) {
    if (!NSThread.isMainThread || ![dock isKindOfClass:UIView.class]) return;
    [NGSeenDocks() addObject:dock];
    if (!NGDockEnabled() || !dock.window) { NGRemoveDock(dock); return; }
    UIView *background = NGDockBackground(dock);
    if (!background.superview || ![background isDescendantOfView:dock] || CGRectIsEmpty(background.bounds)) return;
    NGDockBinding *binding = objc_getAssociatedObject(dock,&kNGDockBindingKey);
    if (binding.updating) return;
    if (binding && binding.background != background) { NGRemoveDock(dock); binding = nil; }
    if (!binding) {
        if (!NGBundleResources()) return;
        binding = [NGDockBinding new]; binding.dock = dock; binding.background = background;
        binding.backgroundAlpha = background.alpha; binding.dirty=YES;
        CGRect frame = [background convertRect:background.bounds toView:background.superview];
        binding.wallpaper=[[NGWallpaperBackdrop alloc] initWithFrame:CGRectZero];
        [background.superview insertSubview:binding.wallpaper belowSubview:background];
        {
            Class cls = NSClassFromString(@"NGClearDockView");
            if (!cls) { [binding.wallpaper removeFromSuperview]; return; }
            binding.glass = [[cls alloc] initWithFrame:frame];
            [(id<NGGlassComponent>)binding.glass setRenderingActive:NO];
            __weak NGDockBinding *weak = binding;
            [(id<NGGlassComponent>)binding.glass setOnReady:^{ NGDockMarkReady(weak); }];

        }
        binding.glass.accessibilityIdentifier = @"NGDockGlass";
        binding.glass.isAccessibilityElement = NO;
        binding.glass.userInteractionEnabled = NO;
        objc_setAssociatedObject(dock,&kNGDockBindingKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        binding.glass.alpha=0;
        [background.superview insertSubview:binding.glass aboveSubview:background];

    }
    UIView *glass = binding.glass;
    if (glass.superview != background.superview) { [glass removeFromSuperview]; [background.superview insertSubview:glass aboveSubview:background]; }
    CGRect frame=[background convertRect:background.bounds toView:background.superview];
    if (!CGRectEqualToRect(glass.frame,frame)) { glass.frame=frame; binding.dirty=YES; }
    if (!binding.lastTraits || [glass.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:binding.lastTraits]) {
        binding.lastTraits=glass.traitCollection; binding.dirty=YES;
    }
    CGFloat radius = background.layer.cornerRadius;
    if (radius <= 0) {
        for (UIView *child in background.subviews) radius = MAX(radius,child.layer.cornerRadius);
    }
    if (radius <= 0) radius = MIN(CGRectGetWidth(background.bounds),CGRectGetHeight(background.bounds))/2;
    radius = MIN(radius,MIN(CGRectGetWidth(background.bounds),CGRectGetHeight(background.bounds))/2);
    if (binding.radius!=radius) { binding.radius=radius; binding.dirty=YES; }
    glass.hidden=background.hidden;
    if (binding.wallpaper.superview!=background.superview) {
        [binding.wallpaper removeFromSuperview];
        [background.superview insertSubview:binding.wallpaper belowSubview:background];
    }
    if (binding.dirty) {
        binding.wallpaper.captureInterval=0.25; binding.idlePolls=0;
        [binding.timer invalidate]; binding.timer=nil;
    }
    if (binding.ready) NGDockSetVisibility(binding,YES);
    NGDockSchedule(binding);
}

void NGRefreshDocks(void) {
    for (UIView *dock in NGSeenDocks().allObjects) NGRefreshDock(dock);
}
