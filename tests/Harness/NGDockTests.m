#import "NGHarness.h"
#import "NGWallpaperBackdrop.h"

static UIView *NGMaterial(UIView *root, NSInteger style) {
    for (UIView *view in NGDescendants(root)) {
        NSString *name = NSStringFromClass(view.class);
        if ([name isEqualToString:@"NGClearDockView"]) return view;

    }
    return nil;
}
static NSUInteger NGMaterialCount(UIView *root) {
    NSUInteger count = 0;
    for (UIView *view in NGDescendants(root))
        if ([NSStringFromClass(view.class) isEqualToString:@"NGClearDockView"]) count++;
    return count;
}
static NSDictionary *NGFrame(UIView *material, NSInteger style, NSString *path) {
    return [NGTheseusProbe snapshot:material path:path];
}
static NSString *NGDockID(Class cls, NSInteger style, NSString *name) {
    return [NSString stringWithFormat:@"dock.%@.%@.%@", NSStringFromClass(cls), @"theseusClear", name];
}
static void NGCheckDockOptics(NGRecorder *r, SBDockView *dock, Class cls, NSInteger style, UIView *material) {
            [r check:material && NGMaterialCount(dock) == 1 name:NGDockID(cls,style,@"actual_original_material")
               evidence:@{@"class": material ? NSStringFromClass(material.class) : @"missing", @"count": @(NGMaterialCount(dock))}];
            if (!material) return;
            if (style == 0) {
                NSDictionary *config = [NGTheseusProbe inspectClear:material];
                [r check:[config[@"matchesClearExceptSideBandBias"] boolValue] && [config[@"captureMethod"] isEqual:config[@"captureBackendExpected"]]
                       name:NGDockID(cls,style,@"clear_optics_with_neutral_side_band") evidence:config];
                [r check:[config[@"originalBandBias"] doubleValue]<0 && [config[@"dockBandBias"] doubleValue]==0
                     name:NGDockID(cls,style,@"side_band_darkening_removed") evidence:config];
                BOOL capsule = [config[@"continuousCapsule"] boolValue];
                CGFloat radius = [config[@"cornerRadius"] doubleValue];
                BOOL expectedCapsule = radius >= MIN(material.bounds.size.width,material.bounds.size.height)/2-0.5;
                [r check:capsule == expectedCapsule && radius > 0 && radius <= MIN(material.bounds.size.width,material.bounds.size.height)/2
                       name:NGDockID(cls,style,@"container_geometry_only") evidence:config];
                [r check:[config[@"rendererPresent"] boolValue] && ![config[@"fallbackActive"] boolValue] && [config[@"isRendering"] boolValue]
                       name:NGDockID(cls,style,@"actual_metal_backend_no_fallback") evidence:config];

            }
            BOOL noContent = ![material isKindOfClass:UIControl.class];
            for (UIView *view in NGDescendants(material))
                if ([view isKindOfClass:UILabel.class] || [view isKindOfClass:UISlider.class] || [view isKindOfClass:UIControl.class] ||
                    [NSStringFromClass(view.class) containsString:@"Slider"]) noContent = NO;
            [r check:noContent && !material.userInteractionEnabled && !material.isAccessibilityElement
                   name:NGDockID(cls,style,@"material_has_no_labels_sliders_or_touch_interception")
               evidence:@{@"subviewClasses": [[NGDescendants(material) valueForKey:@"class"] description],
                          @"interactive": @(material.userInteractionEnabled), @"accessibility": @(material.isAccessibilityElement)}];
            UIView *hit = [dock hitTest:[dock.icon convertPoint:CGPointMake(26,26) toView:dock] withEvent:nil];
            [r check:hit == dock.icon || [hit isDescendantOfView:dock.icon] name:NGDockID(cls,style,@"dock_icon_hit_test_preserved")
               evidence:@{@"hitClass": hit ? NSStringFromClass(hit.class) : @"nil"}];
}

// Simulates a wallpaper drawn by the render server: layer.render alone is blank,
// while the normal on-screen hierarchy has the pattern backing contents.
@interface NGServerWallpaperLayer : CALayer
@end
@implementation NGServerWallpaperLayer
- (void)renderInContext:(CGContextRef)context { }
@end
@interface NGFixtureWallpaperView : NGPatternView
@end
@implementation NGFixtureWallpaperView
+ (Class)layerClass { return NGServerWallpaperLayer.class; }
@end

static void NGAfter(NSTimeInterval seconds, dispatch_block_t action) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),action);
}
static void NGWaitForDockFrame(SBDockView *dock, NSInteger style, NSString *path, NSString *previousChecksum,
                               CFTimeInterval deadline, void (^completion)(NSDictionary *)) {
    UIView *material=NGMaterial(dock,style);
    NSDictionary *frame=NGFrame(material,style,path);
    BOOL ready=[frame[@"ready"] boolValue] && [frame[@"wrotePNG"] boolValue];
    BOOL changed=!previousChecksum || ![previousChecksum isEqual:frame[@"checksum"]];
    if ((ready && changed) || CACurrentMediaTime()>=deadline) { completion(frame); return; }
    // Yield the main queue so the original renderer can publish its GPU snapshot.
    NGAfter(0.1, ^{ NGWaitForDockFrame(dock,style,path,previousChecksum,deadline,completion); });
}
static void NGCheckWallpaperRecovery(NGRecorder *r, SBDockView *dock, NGFixtureWallpaperView *wallpaper,
                                     NGWallpaperBackdrop *capture, Class cls, NSInteger style, CGFloat alpha,
                                     dispatch_block_t completion) {
    NSUInteger before=capture.generation;
    // Recover the identical pixels too: expiry must force a new generation.
    wallpaper.hidden=NO; [wallpaper setNeedsDisplay];
    NGRefreshFixtureDock(dock);
    NSString *name=[NGDockID(cls,style,@"gpu_recovered") stringByAppendingPathExtension:@"png"];
    NGAfter(0.8, ^{
        NGWaitForDockFrame(dock,style,[r.output stringByAppendingPathComponent:name],nil,CACurrentMediaTime()+5.0, ^(NSDictionary *frame) {
            UIView *material=NGMaterial(dock,style);
            [r check:capture.hasFrame && capture.generation>before && dock.backgroundView.alpha==0 &&
                fabs(material.alpha-alpha)<0.001 && [frame[@"ready"] boolValue]
                name:NGDockID(cls,style,@"wallpaper_recovery_restores_glass")
                evidence:@{@"generationBefore":@(before),@"capture":capture.diagnostics,@"frame":frame}];
            completion();
        });
    });
}
static void NGRunDockCase(NGRecorder *r, UIView *root, NSUInteger index, dispatch_block_t completion) {
    if (index>=2) { completion(); return; }
    Class cls=index==0 ? SBDockView.class : SBFloatingDockPlatterView.class;
    NSInteger style=0;
    NGFixtureWallpaperView *wallpaper=[[NGFixtureWallpaperView alloc] initWithFrame:root.bounds];
    wallpaper.userInteractionEnabled=NO; wallpaper.opaque=YES;
    [root insertSubview:wallpaper atIndex:0]; [wallpaper setNeedsDisplay];
    SBDockView *dock=[[cls alloc] initWithFrame:CGRectMake(15,366,root.bounds.size.width-30,84)];
    [root addSubview:dock];
    CGFloat alpha=dock.backgroundView.alpha; BOOL interaction=dock.backgroundView.userInteractionEnabled;
    NGWritePreferences(YES);
    NGAfter(0.15, ^{
        NGRefreshFixtureDock(dock);
        NGAfter(0.9, ^{
            UIView *material=NGMaterial(dock,style);
            NGCheckDockOptics(r,dock,cls,style,material);
            NGWallpaperBackdrop *capture=nil;
            for (UIView *v in NGDescendants(dock)) if ([v isKindOfClass:NGWallpaperBackdrop.class]) capture=(id)v;
            [r check:capture.hasFrame && [capture.diagnostics[@"valid"] boolValue]
                 name:NGDockID(cls,style,@"wallpaper_only_valid_frame") evidence:capture.diagnostics];
            // Prove that this wallpaper cannot be obtained through layer.render.
            UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16,16)];
            UIImage *empty=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                [wallpaper.layer renderInContext:ctx.CGContext];
            }];
            [r check:empty!=nil && [wallpaper.layer isKindOfClass:NGServerWallpaperLayer.class]
                 name:NGDockID(cls,style,@"server_wallpaper_fixture") evidence:@{@"layerClass":NSStringFromClass(wallpaper.layer.class)}];
            NSString *firstName=[NGDockID(cls,style,@"gpu_a") stringByAppendingPathExtension:@"png"];
            NGWaitForDockFrame(dock,style,[r.output stringByAppendingPathComponent:firstName],nil,CACurrentMediaTime()+8.0, ^(NSDictionary *first) {
            NSDictionary *firstCapture=[capture.diagnostics copy];
            wallpaper.phase++; [wallpaper setNeedsDisplay];
            NGAfter(0.15, ^{
                NGRefreshFixtureDock(dock);
                NGAfter(0.9, ^{
                    NSString *secondName=[NGDockID(cls,style,@"gpu_b") stringByAppendingPathExtension:@"png"];
                    NGWaitForDockFrame(dock,style,[r.output stringByAppendingPathComponent:secondName],first[@"checksum"],CACurrentMediaTime()+8.0, ^(NSDictionary *second) {
                    BOOL pixels=[first[@"ready"] boolValue] && [second[@"ready"] boolValue] &&
                        [first[@"wrotePNG"] boolValue] && [second[@"wrotePNG"] boolValue] &&
                        ![first[@"checksum"] isEqual:second[@"checksum"]];
                    [r check:pixels name:NGDockID(cls,style,@"backdrop_change_changes_real_gpu_pixels")
                         evidence:@{@"before":first,@"after":second,@"files":@[firstName,secondName],
                                    @"wallpaperBefore":firstCapture ?: @{},@"wallpaperAfter":capture.diagnostics ?: @{}}];
                    [r capture:root name:NGDockID(cls,style,@"render")];
                    NSDictionary *beforeBudget=NGDockDiagnostics(dock);
                    NSUInteger beforeAttempts=capture.captureAttempts;
                    NSUInteger beforeGeneration=capture.generation;
                    // Even explicit legacy force calls cannot bypass the capture budget.
                    for (NSUInteger i=0;i<100;i++) [capture updateForDock:dock background:dock.backgroundView force:YES];
                    [r check:capture.captureAttempts-beforeAttempts<=1 && capture.generation==beforeGeneration
                        name:NGDockID(cls,style,@"layout_burst_capture_budget")
                        evidence:@{@"attemptsBefore":@(beforeAttempts),@"attemptsAfter":@(capture.captureAttempts),@"generationBefore":@(beforeGeneration),@"generationAfter":@(capture.generation)}];
                    for (NSUInteger i=0;i<100;i++) NGRefreshFixtureDock(dock);
                    [r check:NGMaterialCount(dock)==1 name:NGDockID(cls,style,@"refresh_idempotent") evidence:@{@"count":@(NGMaterialCount(dock))}];
                    NGAfter(0.7, ^{
                        NSDictionary *afterBudget=NGDockDiagnostics(dock);
                        [r check:[beforeBudget[@"renderRequests"] isEqual:afterBudget[@"renderRequests"]] &&
                            [afterBudget[@"wallpaper"][@"sourceDiscoveries"] unsignedIntegerValue] <= [beforeBudget[@"wallpaper"][@"sourceDiscoveries"] unsignedIntegerValue]+1
                            name:NGDockID(cls,style,@"unchanged_pixels_skip_gpu_and_bound_discovery") evidence:@{@"before":beforeBudget,@"after":afterBudget}];
                        [r check:[afterBudget[@"wallpaper"][@"fullCaptureAttempts"] unsignedIntegerValue] <= [beforeBudget[@"wallpaper"][@"fullCaptureAttempts"] unsignedIntegerValue]+1 &&
                            [afterBudget[@"wallpaper"][@"probeAttempts"] unsignedIntegerValue]>[beforeBudget[@"wallpaper"][@"probeAttempts"] unsignedIntegerValue]
                            name:NGDockID(cls,style,@"unchanged_wallpaper_bounds_full_captures") evidence:@{@"before":beforeBudget,@"after":afterBudget}];
                        wallpaper.hidden=YES;
                        NGRefreshFixtureDock(dock);
                        NGAfter(0.7, ^{
                            NGRefreshFixtureDock(dock);
                            [r check:!capture.hasFrame && fabs(dock.backgroundView.alpha-alpha)<0.001 && material.alpha==0
                                name:NGDockID(cls,style,@"expired_wallpaper_restores_native_background")
                                evidence:@{@"backgroundAlpha":@(dock.backgroundView.alpha),@"glassAlpha":@(material.alpha),@"capture":capture.diagnostics ?: @{}}];
                            // A new dock with no successful wallpaper must still retain native.
                            SBDockView *empty=[[cls alloc] initWithFrame:CGRectMake(15,480,root.bounds.size.width-30,84)];
                            [root addSubview:empty]; CGFloat nativeAlpha=empty.backgroundView.alpha;
                            NGRefreshFixtureDock(empty);
                            NGAfter(0.1, ^{
                                [r check:fabs(empty.backgroundView.alpha-nativeAlpha)<0.001 && NGMaterial(empty,style).alpha==0
                                    name:NGDockID(cls,style,@"initial_failure_retains_native_background")
                                    evidence:@{@"alpha":@(empty.backgroundView.alpha),@"nativeAlpha":@(nativeAlpha)}];
                                NGRemoveDock(empty); [empty removeFromSuperview];
                                NGCheckWallpaperRecovery(r,dock,wallpaper,capture,cls,style,alpha, ^{
                                NSUInteger hiddenAttempts=capture.captureAttempts;
                                dock.hidden=YES;
                                for (NSUInteger i=0;i<30;i++) NGRefreshFixtureDock(dock);
                                NGAfter(0.1, ^{
                                    NSDictionary *hidden=NGDockDiagnostics(dock);
                                    [r check:[hidden[@"suspended"] boolValue] && capture.captureAttempts==hiddenAttempts
                                        name:NGDockID(cls,style,@"hidden_dock_skips_wallpaper_capture") evidence:hidden];
                                    NGWritePreferences(NO); NGRefreshFixtureDock(dock);
                                    [r check:NGMaterialCount(dock)==0 && fabs(dock.backgroundView.alpha-alpha)<0.001 && dock.backgroundView.userInteractionEnabled==interaction name:[NSString stringWithFormat:@"dock.%@.disable_restores_background",NSStringFromClass(cls)] evidence:@{@"count":@(NGMaterialCount(dock)),@"alpha":@(dock.backgroundView.alpha),@"interaction":@(dock.backgroundView.userInteractionEnabled)}];
                                    NGRemoveDock(dock); [dock removeFromSuperview]; [wallpaper removeFromSuperview];
                                    NGRunDockCase(r,root,index+1,completion);
                                });
                                });
                            });
                        });
                    });
                    });
                });
            });
            });
        });
    });
}
void NGRunDockTests(NGRecorder *r, UIView *root, dispatch_block_t completion) {
    NGRunDockCase(r,root,0,completion);
}
