#import "NGHarness.h"
#import "NGWallpaperBackdrop.h"

@interface NGSwapWallpaperView : NGPatternView
@property(nonatomic) BOOL black;
@end
@implementation NGSwapWallpaperView
- (void)drawRect:(CGRect)rect {
    if (self.black) { [UIColor.blackColor setFill]; UIRectFill(self.bounds); }
    else [super drawRect:rect];
}
@end
static void NGWallpaperAfter(NSTimeInterval seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),block);
}
static void NGRunWallpaperCase(NGRecorder *r, UIView *root, NSInteger style, dispatch_block_t completion) {
    if (style>=2) { completion(); return; }
    NSString *prefix=[NSString stringWithFormat:@"wallpaper.%ld.",(long)style];
    NGWritePreferences(YES,style);
    NGSwapWallpaperView *old=[[NGSwapWallpaperView alloc] initWithFrame:root.bounds];
    old.opaque=YES; [root insertSubview:old atIndex:0]; [old setNeedsDisplay];
    // Reverse traversal sees these eight invalid transition views before old.
    NSMutableArray<UIView *> *badCandidates=[NSMutableArray array];
    for (NSUInteger i=0;i<8;i++) {
        NGSwapWallpaperView *bad=[[NGSwapWallpaperView alloc] initWithFrame:CGRectMake(0,0,120,120)];
        bad.opaque=YES; [root addSubview:bad]; [bad setNeedsDisplay]; [badCandidates addObject:bad];
    }
    SBDockView *dock=[[SBDockView alloc] initWithFrame:CGRectMake(15,366,root.bounds.size.width-30,84)];
    [root addSubview:dock]; CGFloat nativeAlpha=dock.backgroundView.alpha; NGRefreshFixtureDock(dock);
    NGWallpaperAfter(1.2, ^{
        NGWallpaperBackdrop *capture=nil; UIView *material=nil;
        for (UIView *v in NGDescendants(dock)) {
            if ([v isKindOfClass:NGWallpaperBackdrop.class]) capture=(id)v;
            if ([NSStringFromClass(v.class) isEqualToString:@"NGClearDockView"] || [v isKindOfClass:GLSGlassView.class]) material=v;
        }
        [r check:badCandidates.count==8 && capture.hasFrame &&
            [capture.diagnostics[@"valid"] boolValue]
            name:[prefix stringByAppendingString:@"eight_invalid_candidates_do_not_starve_valid_source"]
            evidence:capture.diagnostics ?: @{}];
        for (UIView *bad in badCandidates) [bad removeFromSuperview];
        NSDictionary *before=capture.diagnostics; NSUInteger epoch=capture.sourceEpoch;
        dispatch_block_t stale=style==0 ? [[material valueForKey:@"onReady"] copy] : nil;
        NGSwapWallpaperView *replacement=[[NGSwapWallpaperView alloc] initWithFrame:root.bounds];
        replacement.phase=1; replacement.opaque=YES;
        [root insertSubview:replacement aboveSubview:old]; [replacement setNeedsDisplay];
        NGWallpaperAfter(1.6, ^{
            [r check:capture.hasFrame && capture.sourceEpoch>epoch && ![before[@"checksum"] isEqual:capture.diagnostics[@"checksum"]]
                name:[prefix stringByAppendingString:@"replacement_beats_attached_old_source"] evidence:@{@"before":before ?: @{},@"after":capture.diagnostics ?: @{}}];
            [r check:[capture.diagnostics[@"captureScale"] doubleValue]<=1.0 && [capture.diagnostics[@"pixelWidth"] unsignedIntegerValue]>16
                name:[prefix stringByAppendingString:@"spatial_input_resolution_budget"] evidence:capture.diagnostics ?: @{}];
            old.hidden=YES; replacement.hidden=YES; [capture invalidateSource]; NGRefreshFixtureDock(dock);
            NGWallpaperAfter(0.15, ^{
                if (stale) stale();
                [r check:!capture.hasFrame && ![NGDockDiagnostics(dock)[@"ready"] boolValue] && fabs(dock.backgroundView.alpha-nativeAlpha)<0.001
                    name:[prefix stringByAppendingString:@"invalidated_old_completion_cannot_reveal"] evidence:NGDockDiagnostics(dock)];
                replacement.hidden=NO;
                __weak NGWallpaperBackdrop *weakCapture=capture;
                capture.captureWillPublish=^{ [weakCapture invalidateSource]; };
                [capture invalidateSource];
                BOOL accepted=[capture updateForDock:dock background:dock.backgroundView force:YES];
                [r check:!accepted && !capture.hasFrame name:[prefix stringByAppendingString:@"reentrant_late_capture_rejected"] evidence:capture.diagnostics ?: @{}];
                capture.captureWillPublish=nil; replacement.black=YES; [replacement setNeedsDisplay]; NGRefreshFixtureDock(dock);
                NGWallpaperAfter(1.3, ^{
                    [r check:capture.hasFrame && [capture.diagnostics[@"valid"] boolValue] && [capture.diagnostics[@"litSamples"] unsignedIntegerValue]==0
                        name:[prefix stringByAppendingString:@"black_wallpaper_replaces_old_pixels"] evidence:capture.diagnostics ?: @{}];
                    replacement.hidden=YES;
                    NGWallpaperAfter(2.6, ^{
                        NGRefreshFixtureDock(dock);
                        NGWallpaperAfter(0.1, ^{
                            [r check:!capture.hasFrame && ![NGDockDiagnostics(dock)[@"ready"] boolValue] && fabs(dock.backgroundView.alpha-nativeAlpha)<0.001
                                name:[prefix stringByAppendingString:@"failed_source_expires_to_native"] evidence:NGDockDiagnostics(dock)];
                            NGRemoveDock(dock); [dock removeFromSuperview]; [old removeFromSuperview]; [replacement removeFromSuperview];
                            NGRunWallpaperCase(r,root,style+1,completion);
                        });
                    });
                });
            });
        });
    });
}
void NGRunWallpaperTests(NGRecorder *r, UIView *root, dispatch_block_t completion) {
    NGRunWallpaperCase(r,root,0,completion);
}
