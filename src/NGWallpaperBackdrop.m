#import "NGWallpaperBackdrop.h"
#import <QuartzCore/QuartzCore.h>

@interface NGWallpaperBitmapLayer : CALayer
@property(nonatomic,strong) UIImage *bitmap;
@end
@implementation NGWallpaperBitmapLayer
- (void)renderInContext:(CGContextRef)context {
    // Both original engines call this method. No screen or glass is read here.
    if (!self.bitmap) return;
    UIGraphicsPushContext(context);
    [self.bitmap drawInRect:self.bounds];
    UIGraphicsPopContext();
}
@end

static BOOL NGIsApplicationSurface(UIView *view) {
    NSString *name=NSStringFromClass(view.class);
    // SpringBoard hosts foreground app scenes as remote-content views. Keep
    // this allowlist narrow: generic Scene/UI views can contain SpringBoard UI.
    static NSArray<NSString *> *markers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ markers=@[@"SBApplicationSceneView", @"SBApplicationView",
        @"SBMainDisplaySceneView", @"FBSceneLayerView", @"SBSceneHostView",
        @"SBApplicationSceneHostView"]; });
    for (NSString *marker in markers) if ([name containsString:marker]) return YES;
    return NO;
}

static void NGCollectSourceViews(UIView *view, UIView *dock,
        NSMutableArray<UIView *> *application, NSMutableArray<UIView *> *wallpaper) {
    if (!view || view == dock || view.hidden || view.alpha <= 0.01 ||
        [view isKindOfClass:NGWallpaperBackdrop.class]) return;
    BOOL containsDock = [dock isDescendantOfView:view];
    NSString *name=NSStringFromClass(view.class);
    BOOL large=view.bounds.size.width>100 && view.bounds.size.height>100;
    if (!containsDock && large && NGIsApplicationSurface(view) && application.count<8)
        [application addObject:view];
    else if (!containsDock && large && [name containsString:@"Wallpaper"] && wallpaper.count<8)
        [wallpaper addObject:view];
    for (UIView *child in view.subviews.reverseObjectEnumerator)
        NGCollectSourceViews(child,dock,application,wallpaper);
}

static NSString *NGWallpaperProbeDigest(UIView *source, UIWindow *window, CGRect capture, BOOL *drewOut) {
    if (!source || !window || CGRectIsEmpty(capture)) return nil;
    CGRect rect=[window convertRect:capture toView:source];
    CGRect visible=CGRectIntersection(rect,source.bounds);
    if (CGRectIsEmpty(visible) || visible.size.width*visible.size.height<rect.size.width*rect.size.height*0.98) return nil;
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.opaque=NO; format.scale=1.0;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16,8) format:format];
    __block BOOL drew=NO;
    UIImage *image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextScaleCTM(ctx.CGContext,16.0/rect.size.width,8.0/rect.size.height);
        CGContextTranslateCTM(ctx.CGContext,-rect.origin.x,-rect.origin.y);
        drew=[source drawViewHierarchyInRect:source.bounds afterScreenUpdates:NO];
    }];
    if (drewOut) *drewOut=drew;
    if (!drew || !image.CGImage) return nil;
    uint8_t bytes[16*8*4]={0}; CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(bytes,16,8,8,64,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs); if (!c) return nil;
    CGContextDrawImage(c,CGRectMake(0,0,16,8),image.CGImage); CGContextRelease(c);
    uint64_t hash=14695981039346656037ULL;
    for (NSUInteger i=0;i<sizeof(bytes);i++) hash=(hash^bytes[i])*1099511628211ULL;
    return [NSString stringWithFormat:@"%llu",(unsigned long long)hash];
}

static NSDictionary *NGInspectWallpaperImage(UIImage *image) {
    uint8_t pixels[16*8*4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels,16,8,8,16*4,space,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context || !image.CGImage) { if (context) CGContextRelease(context); return @{@"valid":@NO}; }
    CGContextDrawImage(context,CGRectMake(0,0,16,8),image.CGImage); CGContextRelease(context);
    NSUInteger opaque=0, lit=0; uint64_t checksum=14695981039346656037ULL;
    for (NSUInteger i=0;i<sizeof(pixels);i++) checksum=(checksum^pixels[i])*1099511628211ULL;
    for (NSUInteger i=0;i<128;i++) {
        if (pixels[i*4+3] >= 240) opaque++;
        if (MAX(MAX(pixels[i*4],pixels[i*4+1]),pixels[i*4+2]) > 4) lit++;
    }
    return @{@"valid":@(opaque>=120 && lit>=8),@"opaqueSamples":@(opaque),@"litSamples":@(lit),
             @"checksum":[NSString stringWithFormat:@"%llu",(unsigned long long)checksum]};
}

@implementation NGWallpaperBackdrop {
    BOOL _hasFrame;
    NSUInteger _generation;
    NSDictionary *_diagnostics;
    CFTimeInterval _lastCapture;
    CFTimeInterval _lastSuccess;
    CFTimeInterval _lastFullValidation;
    CFTimeInterval _failureSince;
    NSString *_lastProbeDigest;
    NSUInteger _probeAttempts;
    NSUInteger _fullCaptureAttempts;
    __weak UIWindow *_captureWindow;
    CGRect _lastScreenRect;
    __weak UIView *_wallpaperSource;
    CFTimeInterval _lastDiscovery;
    UIGraphicsImageRenderer *_bitmapRenderer;
    CGFloat _rendererScale;
    NSData *_lastPixels;
    NSString *_lastChecksum;
    NSUInteger _attempts;
    NSUInteger _discoveries;
    NSUInteger _unchanged;
    NSUInteger _failures;
    NSTimeInterval _captureInterval;
}
+ (Class)layerClass { return NGWallpaperBitmapLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.hidden=YES; self.userInteractionEnabled=NO; self.isAccessibilityElement=NO;
        self.backgroundColor=UIColor.clearColor; self.opaque=NO;
        _captureInterval=0.25;
    }
    return self;
}
- (BOOL)hasFrame { return _hasFrame; }
- (NSUInteger)generation { return _generation; }
- (NSUInteger)captureAttempts { return _attempts; }
- (NSDictionary *)diagnostics {
    NSMutableDictionary *details=[(_diagnostics ?: @{@"valid":@NO,@"reason":@"no wallpaper frame"}) mutableCopy];
    details[@"captureAttempts"]=@(_attempts); details[@"sourceDiscoveries"]=@(_discoveries);
    details[@"unchangedFrames"]=@(_unchanged); details[@"failedAttempts"]=@(_failures);
    details[@"generation"]=@(_generation); details[@"captureInterval"]=@(self.captureInterval);
    details[@"probeAttempts"]=@(_probeAttempts); details[@"fullCaptureAttempts"]=@(_fullCaptureAttempts);
    details[@"lastSuccessAge"]=@(_lastSuccess>0 ? CACurrentMediaTime()-_lastSuccess : -1);
    details[@"valid"]=@(_hasFrame);
    details[@"sourceClass"]=_wallpaperSource ? NSStringFromClass(_wallpaperSource.class) : @"none";
    details[@"lastFullValidationAge"]=@(_lastFullValidation>0 ? CACurrentMediaTime()-_lastFullValidation : -1);
    return details;
}
- (void)setCaptureInterval:(NSTimeInterval)value {
    (void)value; // Full-size captures are conditional; the probe cadence is fixed.
    _captureInterval=0.25;
}
- (NSTimeInterval)captureInterval {
    if (_failureSince>0 && _hasFrame && _lastSuccess>0)
        return MIN(0.1,MAX(0.01,_lastSuccess+0.3-CACurrentMediaTime()));
    return _failureSince>0 ? 0.1 : _captureInterval;
}

- (BOOL)recordCaptureFailure:(NSString *)reason candidateCount:(NSUInteger)count {
    _failures++; _lastCapture=CACurrentMediaTime();
    if (_failureSince==0) _failureSince=_lastCapture;
    BOOL stale=_hasFrame && _lastSuccess>0 && _lastCapture-_lastSuccess>=0.3;
    if (stale) { _hasFrame=NO; _lastProbeDigest=nil; }
    _diagnostics=@{@"valid":@(_hasFrame),@"reason":stale ? @"Previous wallpaper expired; native Dock background restored" : reason,
        @"candidateCount":@(count),@"lastSuccessAge":@(_lastSuccess>0 ? _lastCapture-_lastSuccess : -1)};
    return _hasFrame;
}

- (BOOL)updateForDock:(UIView *)dock background:(UIView *)background force:(BOOL)force {
    UIWindow *window=dock.window;
    if (!window || !self.superview) return [self recordCaptureFailure:@"Dock capture window unavailable" candidateCount:0];
    // Validate the original geometry before padding: insetting CGRectZero by
    // -64 produces a nonempty rectangle and would accidentally capture a corner.
    if (!background || CGRectIsEmpty(background.bounds) || CGRectIsNull(background.bounds) || CGRectIsInfinite(background.bounds))
        return [self recordCaptureFailure:@"Wallpaper capture geometry unavailable" candidateCount:0];
    CGRect onScreen=[background convertRect:background.bounds toView:window];
    if (CGRectIsEmpty(onScreen) || CGRectIsNull(onScreen) || CGRectIsInfinite(onScreen))
        return [self recordCaptureFailure:@"Wallpaper screen geometry unavailable" candidateCount:0];
    CGRect capture=CGRectIntersection(CGRectInset(onScreen,-64,-64),window.bounds);
    if (CGRectIsEmpty(capture) || CGRectIsNull(capture)) return [self recordCaptureFailure:@"Wallpaper capture geometry unavailable" candidateCount:0];
    CGRect destination=[window convertRect:capture toView:self.superview];
    BOOL geometryChanged=window!=_captureWindow || !CGRectEqualToRect(capture,_lastScreenRect) || !CGRectEqualToRect(self.frame,destination);
    CFTimeInterval now=CACurrentMediaTime();
    NSMutableArray<UIView *> *applicationCandidates=[NSMutableArray array];
    NSMutableArray<UIView *> *wallpaperCandidates=[NSMutableArray array];
    UIView *cached=_wallpaperSource;
    BOOL cachedVisible=cached && cached.window && cached.window.screen==window.screen &&
        ![dock isDescendantOfView:cached];
    for (UIView *parent=cached;parent && cachedVisible;parent=parent.superview)
        cachedVisible=!parent.hidden && parent.alpha>0.01;
    BOOL cachedAvailable=cachedVisible;
    BOOL rediscover=(_lastDiscovery==0 || now-_lastDiscovery>=1.0);
    if (_lastCapture>0 && now-_lastCapture<self.captureInterval) return _hasFrame;
    (void)force;
    _lastCapture=now; _attempts++;
    if (rediscover || !cachedAvailable) {
        _lastDiscovery=now; _discoveries++;
        NSMutableOrderedSet<UIWindow *> *windows=[NSMutableOrderedSet orderedSetWithObject:window];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
            if ([scene isKindOfClass:UIWindowScene.class]) [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
        NSMutableArray<UIView *> *discoveredApplication=[NSMutableArray array];
        NSMutableArray<UIView *> *discoveredWallpaper=[NSMutableArray array];
        for (UIWindow *candidate in windows) {
            if (candidate.hidden || candidate.alpha<=0.01 || candidate.screen!=window.screen) continue;
            NGCollectSourceViews(candidate,dock,discoveredApplication,discoveredWallpaper);
        }
        [applicationCandidates addObjectsFromArray:discoveredApplication];
        [wallpaperCandidates addObjectsFromArray:discoveredWallpaper];
        // The foreground app's remote scene must outrank a still-attached
        // wallpaper view; otherwise opening any app keeps feeding wallpaper pixels.
        if (cachedAvailable && ![applicationCandidates containsObject:cached] &&
            ![wallpaperCandidates containsObject:cached]) {
            if (NGIsApplicationSurface(cached)) [applicationCandidates addObject:cached];
            else [wallpaperCandidates addObject:cached];
        }
    } else if (cachedAvailable) {
        if (NGIsApplicationSurface(cached)) [applicationCandidates addObject:cached];
        else [wallpaperCandidates addObject:cached];
    }
    NSMutableOrderedSet<UIView *> *orderedCandidates=[NSMutableOrderedSet orderedSet];
    [orderedCandidates addObjectsFromArray:applicationCandidates];
    [orderedCandidates addObjectsFromArray:wallpaperCandidates];
    NSArray<UIView *> *candidates=orderedCandidates.array;
    // Hashes are committed only with a successful full frame. A failed refresh
    // must keep retrying even when the new thumbnail remains unchanged.
    CGFloat scale=window.screen.scale;
    if (!_bitmapRenderer || !CGSizeEqualToSize(_bitmapRenderer.format.bounds.size,capture.size) || _rendererScale!=scale) {
        UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
        format.opaque=NO; format.scale=scale;
        _bitmapRenderer=[[UIGraphicsImageRenderer alloc] initWithSize:capture.size format:format];
        _rendererScale=scale;
    }
    for (UIView *source in candidates) {
        CGRect rect=[window convertRect:capture toView:source];
        CGRect visible=CGRectIntersection(rect,source.bounds);
        if (CGRectIsEmpty(rect) || CGRectIsNull(visible) || visible.size.width*visible.size.height<rect.size.width*rect.size.height*0.98) {
            if (source==cached) _wallpaperSource=nil;
            continue;
        }
        BOOL probeDrew=NO; _probeAttempts++;
        NSString *probe=NGWallpaperProbeDigest(source,window,capture,&probeDrew);
        if (_hasFrame && !geometryChanged && source==cached && probeDrew && probe.length &&
            [probe isEqualToString:_lastProbeDigest] && now-_lastFullValidation<3.0) {
            _unchanged++; _failureSince=0; _lastSuccess=CACurrentMediaTime();
            _lastCapture=_lastSuccess;
            return YES;
        }
        __block BOOL drew=NO; _fullCaptureAttempts++;
        UIImage *image=[_bitmapRenderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            CGContextScaleCTM(ctx.CGContext,capture.size.width/rect.size.width,capture.size.height/rect.size.height);
            CGContextTranslateCTM(ctx.CGContext,-rect.origin.x,-rect.origin.y);
            drew=[source drawViewHierarchyInRect:source.bounds afterScreenUpdates:NO];
        }];
        NSDictionary *inspection=NGInspectWallpaperImage(image);
        if (!drew || ![inspection[@"valid"] boolValue]) {
            if (source==cached) _wallpaperSource=nil;
            continue;
        }
        _wallpaperSource=source;
        // Confirm whether a requested full refresh actually changed the bitmap.
        NSData *pixels=CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(image.CGImage)));
        BOOL same=_hasFrame && !geometryChanged && _lastPixels && [_lastChecksum isEqual:inspection[@"checksum"]] &&
            pixels && [pixels isEqualToData:_lastPixels];
        _lastProbeDigest=probeDrew ? probe : nil;
        _lastSuccess=CACurrentMediaTime(); _failureSince=0; _lastFullValidation=_lastSuccess;
        if (same) { _unchanged++; _lastCapture=_lastSuccess; return YES; }
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (!CGRectEqualToRect(self.frame,destination)) self.frame=destination;
        ((NGWallpaperBitmapLayer *)self.layer).bitmap=image;
        [CATransaction commit];
        _lastPixels=pixels; _lastChecksum=inspection[@"checksum"];
        _captureWindow=window; _lastScreenRect=capture;
        _generation++; _hasFrame=YES;
        NSMutableDictionary *details=[inspection mutableCopy]; details[@"sourceClass"]=NSStringFromClass(source.class);
        details[@"captureRect"]=NSStringFromCGRect(capture); details[@"generation"]=@(_generation);
        details[@"method"]=@"cached foreground application scene; wallpaper fallback";
        details[@"lastCaptureMilliseconds"]=@((CACurrentMediaTime()-now)*1000.0); _diagnostics=details;
        _lastCapture=CACurrentMediaTime();
        return YES;
    }
    // Allow a brief transition gap, then hide the stale glass. Retry at 100ms
    // while unavailable so a replaced source is rediscovered promptly.
    return [self recordCaptureFailure:_hasFrame ? @"Transient capture failure; short grace period" : @"No valid wallpaper frame; native background retained"
                       candidateCount:candidates.count];
}
@end
