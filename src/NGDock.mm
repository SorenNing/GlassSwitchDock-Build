#import "Bridge.h"
#import "NGDockIPC.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <unistd.h>
#include <math.h>

static char kNGDockBindingKey;
static int gNGReadyNotifyToken = -1;
static int gNGStateTokens[2] = {-1, -1};
static uint64_t gNGPublishedStates[2] = {0ULL, 0ULL};
static BOOL gNGRefreshVariant = NO;

#ifdef NG_TESTING
static BOOL gNGHasTestReadyOverride = NO;
static uint64_t gNGTestReadyState = NG_DOCK_READY_IDENTITY_HOOKED;

void NGSetTestBackboardReadyState(uint64_t state) {
    gNGHasTestReadyOverride = YES;
    gNGTestReadyState = state;
    NGDockHandleBackboardStateChange();
}
#endif

static NSHashTable<UIView *> *NGSeenDocks(void) {
    static NSHashTable *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ seen = [NSHashTable weakObjectsHashTable]; });
    return seen;
}

uint64_t NGBackboardReadyState(void) {
#ifdef NG_TESTING
    if (gNGHasTestReadyOverride) return gNGTestReadyState;
    return NG_DOCK_READY_IDENTITY_HOOKED;
#else
    if (gNGReadyNotifyToken < 0) {
        int token = -1;
        if (notify_register_check(NG_DOCK_BACKBOARD_READY_STATE, &token) == NOTIFY_STATUS_OK) {
            gNGReadyNotifyToken = token;
        }
    }
    if (gNGReadyNotifyToken < 0) return NG_DOCK_READY_OFF;
    uint64_t state = NG_DOCK_READY_OFF;
    if (notify_get_state(gNGReadyNotifyToken, &state) != NOTIFY_STATUS_OK) return NG_DOCK_READY_OFF;
    return state;
#endif
}

static void NGPublishDockGeometry(BOOL isFloating, uint64_t packed) {
    int slot = isFloating ? 1 : 0;
    if (gNGPublishedStates[slot] == packed && gNGStateTokens[slot] >= 0) return;
    static const char *const kSlotNames[2] = { NG_DOCK_STATE_SLOT_DOCK, NG_DOCK_STATE_SLOT_FLOATING };
    if (gNGStateTokens[slot] < 0) {
        int token = -1;
        if (notify_register_check(kSlotNames[slot], &token) == NOTIFY_STATUS_OK) {
            gNGStateTokens[slot] = token;
        }
    }
    if (gNGStateTokens[slot] >= 0) {
        notify_set_state(gNGStateTokens[slot], packed);
        gNGPublishedStates[slot] = packed;
    }
}

static UIView *NGDockBackground(UIView *dock) {
    SEL getter = NSSelectorFromString(@"backgroundView");
    if ([dock respondsToSelector:getter]) {
        NSMethodSignature *signature = [dock methodSignatureForSelector:getter];
        if (signature.numberOfArguments == 2 && signature.methodReturnType[0] == '@') {
            id object = ((id(*)(id, SEL))objc_msgSend)(dock, getter);
            if ([object isKindOfClass:UIView.class] && object != dock) return object;
        }
    }
    for (NSString *name in @[@"_backgroundView", @"_backgroundMaterialView", @"_platterView"]) {
        Ivar ivar = class_getInstanceVariable(dock.class, name.UTF8String);
        if (ivar && ivar_getTypeEncoding(ivar)[0] == '@') {
            id object = object_getIvar(dock, ivar);
            if ([object isKindOfClass:UIView.class] && object != dock) return object;
        }
    }
    return nil;
}

@interface NGDockBackdropView : UIView
@property(nonatomic, copy, readonly) NSString *appliedFilterType;
@property(nonatomic, readonly) BOOL filterAttached;
- (BOOL)applyFilterType:(NSString *)filterType useProbeRadius:(BOOL)useProbeRadius force:(BOOL)force;
@end

@implementation NGDockBackdropView {
    NSString *_groupName;
    NSString *_appliedFilterType;
    BOOL _backdropConfigured;
    BOOL _filterAttached;
    BOOL _appliedProbeRadius;
}

+ (Class)layerClass {
    return NSClassFromString(@"CABackdropLayer") ?: CALayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        static uint32_t counter = 0;
        static uint32_t salt = 0;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ salt = arc4random(); });
        uint32_t identifier = __atomic_add_fetch(&counter, 1u, __ATOMIC_ACQ_REL);
        _groupName = [NSString stringWithFormat:@"com.ning.glassswitchdock.p%d.%08x.g%u",
                      (int)getpid(), salt, identifier];
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.accessibilityIdentifier = @"NGDockGlass";
    }
    return self;
}

- (NSString *)appliedFilterType { return _appliedFilterType; }
- (BOOL)filterAttached { return _filterAttached; }

- (void)configureBackdropLayerIfNeeded {
    if (_backdropConfigured) return;
    CALayer *layer = self.layer;
    Class backdropClass = NSClassFromString(@"CABackdropLayer");
    if (!backdropClass || ![layer isKindOfClass:backdropClass]) return;
    @try {
        [layer setValue:@NO forKey:@"layerUsesCoreImageFilters"];
        [layer setValue:@NO forKey:@"windowServerAware"];
        [layer setValue:_groupName forKey:@"groupName"];
        [layer setValue:@"com.ning.glassswitchdock.glass" forKey:@"groupNamespace"];
        [layer setValue:@YES forKey:@"ignoresScreenClip"];
        [layer setValue:@(1.0) forKey:@"scale"];
        _backdropConfigured = YES;
    } @catch (__unused NSException *exception) {
        _backdropConfigured = NO;
    }
}

- (BOOL)applyFilterType:(NSString *)filterType useProbeRadius:(BOOL)useProbeRadius force:(BOOL)force {
    if (!filterType.length) return NO;
    [self configureBackdropLayerIfNeeded];
    Class backdropClass = NSClassFromString(@"CABackdropLayer");
    if (!backdropClass || ![self.layer isKindOfClass:backdropClass]) return NO;
    if (!force && _filterAttached && [_appliedFilterType isEqualToString:filterType] &&
        _appliedProbeRadius == useProbeRadius && self.layer.filters.count == 1) {
        return YES;
    }
    Class filterClass = NSClassFromString(@"CAFilter");
    if (!filterClass) return NO;
    id filter = nil;
    @try {
        SEL sel = NSSelectorFromString(@"filterWithType:");
        if ([filterClass respondsToSelector:sel]) {
            filter = ((id(*)(id, SEL, id))objc_msgSend)(filterClass, sel, filterType);
        }
        if (filter && useProbeRadius) {
            [filter setValue:@(0.01) forKey:@"inputRadius"];
        }
    } @catch (__unused NSException *exception) {
        filter = nil;
    }
    if (!filter) {
#ifdef NG_TESTING
        _appliedFilterType = [filterType copy];
        _appliedProbeRadius = useProbeRadius;
        _filterAttached = YES;
        return YES;
#else
        _filterAttached = NO;
        return NO;
#endif
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.filters = @[filter];
    [CATransaction commit];
    _appliedFilterType = [filterType copy];
    _appliedProbeRadius = useProbeRadius;
    _filterAttached = YES;
    return YES;
}
@end

@interface NGDockBinding : NSObject
@property(nonatomic, weak) UIView *dock;
@property(nonatomic, weak) UIView *background;
@property(nonatomic, strong) NGDockBackdropView *backdropView;
@property(nonatomic) CGFloat backgroundAlpha;
@property(nonatomic) BOOL backgroundHidden;
@property(nonatomic) CGFloat radius;
@property(nonatomic) BOOL isFloating;
@property(nonatomic) BOOL continuousCapsule;
@property(nonatomic) uint64_t lastPackedState;
@property(nonatomic) BOOL active;
@end
@implementation NGDockBinding
@end

static NSString *NGFilterNameForDock(BOOL isFloating, BOOL isDark, BOOL refreshVariant) {
    NSString *base;
    if (isFloating) {
        base = isDark ? @NG_DOCK_FILTER_FLOATING_DARK : @NG_DOCK_FILTER_FLOATING_LIGHT;
    } else {
        base = isDark ? @NG_DOCK_FILTER_DOCK_DARK : @NG_DOCK_FILTER_DOCK_LIGHT;
    }
    return refreshVariant ? [base stringByAppendingString:@".v1"] : base;
}

static void NGDockRestore(NGDockBinding *binding) {
    if (!binding) return;
    binding.active = NO;
    UIView *dock = binding.dock;
    CGFloat restoreAlpha = binding.backgroundAlpha;
    BOOL restoreHidden = binding.backgroundHidden;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        binding.backdropView.hidden = YES;
        binding.backdropView.alpha = 0.0;
        [binding.backdropView removeFromSuperview];
        if (binding.background) {
            binding.background.hidden = restoreHidden;
            binding.background.alpha = restoreAlpha;
        }
        if (dock) {
            SEL setBgAlpha = NSSelectorFromString(@"setBackgroundAlpha:");
            if ([dock respondsToSelector:setBgAlpha]) {
                NSMethodSignature *sig = [dock methodSignatureForSelector:setBgAlpha];
                if (sig.numberOfArguments == 3 &&
                    ([sig getArgumentTypeAtIndex:2][0] == 'd' || [sig getArgumentTypeAtIndex:2][0] == 'f')) {
                    ((void(*)(id, SEL, CGFloat))objc_msgSend)(dock, setBgAlpha, restoreAlpha);
                }
            }
        }
        [CATransaction commit];
    }];
}

void NGRemoveDock(UIView *dock) {
    if (!dock) return;
    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    objc_setAssociatedObject(dock, &kNGDockBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NGDockRestore(binding);
}

static void NGDockApplyVisibility(NGDockBinding *binding, BOOL active) {
    binding.active = active;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        UIView *host = binding.background.superview;
        if (host && binding.backdropView.superview != host) {
            [binding.backdropView removeFromSuperview];
            [host insertSubview:binding.backdropView belowSubview:binding.background];
        } else if (host) {
            NSArray<UIView *> *siblings = host.subviews;
            NSUInteger nativeIdx = [siblings indexOfObjectIdenticalTo:binding.background];
            NSUInteger glassIdx = [siblings indexOfObjectIdenticalTo:binding.backdropView];
            if (nativeIdx != NSNotFound && glassIdx != NSNotFound && glassIdx > nativeIdx) {
                [host insertSubview:binding.backdropView belowSubview:binding.background];
            }
        }
        CGFloat nativeAlpha = active ? 0.0 : binding.backgroundAlpha;
        BOOL nativeHidden = active ? YES : binding.backgroundHidden;
        CGFloat glassAlpha = active ? binding.backgroundAlpha : 0.0;
        BOOL glassHidden = active ? binding.backgroundHidden : YES;
        if (binding.background.hidden != nativeHidden) binding.background.hidden = nativeHidden;
        if (binding.background.alpha != nativeAlpha) binding.background.alpha = nativeAlpha;
        if (binding.backdropView.hidden != glassHidden) binding.backdropView.hidden = glassHidden;
        if (binding.backdropView.alpha != glassAlpha) binding.backdropView.alpha = glassAlpha;
        [CATransaction commit];
    }];
}

BOOL NGDockHandleBackgroundAlpha(UIView *dock, CGFloat alpha) {
    if (!NSThread.isMainThread || ![dock isKindOfClass:UIView.class]) return NO;
    CGFloat clamped = fmin(fmax(alpha, 0.0), 1.0);
    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (!binding) {
        NGRefreshDock(dock);
        binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    }
    if (!binding || !binding.active) return NO;
    binding.backgroundAlpha = clamped;
    if (binding.background) {
        if (!binding.background.hidden) binding.background.hidden = YES;
        if (binding.background.alpha != 0.0) binding.background.alpha = 0.0;
    }
    if (binding.backdropView) {
        if (binding.backdropView.hidden != binding.backgroundHidden) {
            binding.backdropView.hidden = binding.backgroundHidden;
        }
        if (binding.backdropView.alpha != clamped) {
            binding.backdropView.alpha = clamped;
        }
    }
    return YES;
}

void NGRefreshDock(UIView *dock) {
    if (!NSThread.isMainThread || ![dock isKindOfClass:UIView.class]) return;
    [NGSeenDocks() addObject:dock];
    uint64_t readyState = NGBackboardReadyState();
    if (!NGDockEnabled() || !dock.window || readyState == NG_DOCK_READY_OFF) {
        NGRemoveDock(dock);
        return;
    }
    UIView *background = NGDockBackground(dock);
    if (!background.superview || ![background isDescendantOfView:dock] || CGRectIsEmpty(background.bounds)) {
        NGRemoveDock(dock);
        return;
    }

    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (binding && binding.background != background) {
        NGRemoveDock(dock);
        binding = nil;
    }
    if (!binding) {
        binding = [NGDockBinding new];
        binding.dock = dock;
        binding.background = background;
        binding.backgroundAlpha = (background.alpha > 0.01) ? background.alpha : 1.0;
        binding.backgroundHidden = background.hidden;
        binding.isFloating = [NSStringFromClass(dock.class) containsString:@"Floating"];
        CGRect frame = [background convertRect:background.bounds toView:background.superview];
        binding.backdropView = [[NGDockBackdropView alloc] initWithFrame:frame];
        binding.backdropView.alpha = 0.0;
        binding.backdropView.hidden = YES;
        objc_setAssociatedObject(dock, &kNGDockBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [background.superview insertSubview:binding.backdropView belowSubview:background];
    } else if (!binding.active) {
        binding.backgroundHidden = background.hidden;
        if (background.alpha > 0.01) binding.backgroundAlpha = background.alpha;
    }

    CGRect frame = [background convertRect:background.bounds toView:background.superview];
    CGFloat w = CGRectGetWidth(background.bounds);
    CGFloat h = CGRectGetHeight(background.bounds);
    CGFloat shortSide = MIN(w, h);
    CGFloat radius = background.layer.cornerRadius;
    if (radius <= 0.0) {
        for (UIView *child in background.subviews) radius = MAX(radius, child.layer.cornerRadius);
    }
    if (radius <= 0.0) radius = dock.layer.cornerRadius;
    if (radius <= 0.0) radius = shortSide * 0.5;
    radius = MIN(MAX(radius, 0.01), shortSide * 0.5);
    BOOL continuousCapsule = (radius >= shortSide * 0.5 - 0.5);
    BOOL isDark = (dock.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    CGFloat screenScale = dock.window.screen.scale > 0.0 ? dock.window.screen.scale : UIScreen.mainScreen.scale;

    uint64_t packed = NGDockPackGeometryState((float)w, (float)h, (float)radius,
                                              (float)screenScale, isDark, continuousCapsule);
    NGPublishDockGeometry(binding.isFloating, packed);

    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (!CGRectEqualToRect(binding.backdropView.frame, frame)) {
            binding.backdropView.frame = frame;
        }
        binding.backdropView.layer.cornerRadius = radius;
        binding.backdropView.layer.cornerCurve = continuousCapsule ? kCACornerCurveContinuous : kCACornerCurveCircular;
        binding.backdropView.layer.masksToBounds = YES;
        [CATransaction commit];
    }];

    binding.radius = radius;
    binding.continuousCapsule = continuousCapsule;
    binding.lastPackedState = packed;

    NSString *filterName = NGFilterNameForDock(binding.isFloating, isDark, gNGRefreshVariant);
    BOOL useProbeRadius = (readyState == NG_DOCK_READY_PROBE_FALLBACK);
    BOOL attached = [binding.backdropView applyFilterType:filterName
                                           useProbeRadius:useProbeRadius
                                                    force:NO];
    NGDockApplyVisibility(binding, attached);
}

void NGRefreshDocks(void) {
    for (UIView *dock in NGSeenDocks().allObjects) {
        NGRefreshDock(dock);
    }
}

void NGDockHandleBackboardStateChange(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ NGDockHandleBackboardStateChange(); });
        return;
    }
    gNGRefreshVariant = !gNGRefreshVariant;
    gNGPublishedStates[0] = 0ULL;
    gNGPublishedStates[1] = 0ULL;
    NGRefreshDocks();
}

#ifdef NG_TESTING
NSDictionary *NGDockDiagnostics(UIView *dock) {
    NGDockBinding *b = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (!b) return @{@"mode": @"backboard-cabackdrop", @"bound": @NO, @"hasWallpaperCapture": @NO};
    BOOL belowNative = NO;
    UIView *host = b.background.superview;
    if (host && b.backdropView.superview == host) {
        NSArray<UIView *> *siblings = host.subviews;
        NSUInteger nativeIdx = [siblings indexOfObjectIdenticalTo:b.background];
        NSUInteger glassIdx = [siblings indexOfObjectIdenticalTo:b.backdropView];
        belowNative = (nativeIdx != NSNotFound && glassIdx != NSNotFound && glassIdx < nativeIdx);
    }
    return @{
        @"mode": @"backboard-cabackdrop",
        @"bound": @YES,
        @"active": @(b.active),
        @"hasWallpaperCapture": @NO,
        @"isFloating": @(b.isFloating),
        @"radius": @(b.radius),
        @"continuousCapsule": @(b.continuousCapsule),
        @"packedState": @(b.lastPackedState),
        @"filterType": b.backdropView.appliedFilterType ?: @"",
        @"filterAttached": @(b.backdropView.filterAttached),
        @"nativeAlpha": @(b.background.alpha),
        @"nativeHidden": @(b.background.hidden),
        @"glassAlpha": @(b.backdropView.alpha),
        @"glassHidden": @(b.backdropView.hidden),
        @"backdropBelowNative": @(belowNative),
        @"readyState": @(NGBackboardReadyState()),
    };
}
#endif
