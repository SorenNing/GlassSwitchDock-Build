#import "NGHarness.h"
#import "NGWallpaperBackdrop.h"

// A deterministic wallpaper renderer: thumbnail and full-frame results can be
// controlled independently to exercise collisions and failed full captures.
@interface NGEdgeWallpaperView : UIView
@property(nonatomic) NSUInteger phase;
@property(nonatomic) BOOL fixedProbe;
@property(nonatomic) BOOL failFull;
@end
@implementation NGEdgeWallpaperView
- (BOOL)drawViewHierarchyInRect:(CGRect)rect afterScreenUpdates:(BOOL)updates {
    (void)rect; (void)updates;
    CGContextRef context=UIGraphicsGetCurrentContext();
    if (!context) return NO;
    CGAffineTransform transform=CGContextGetCTM(context);
    BOOL probe=fabs(transform.a)<0.2 && fabs(transform.d)<0.2;
    if (!probe && self.failFull) return NO;
    NSArray<UIColor *> *colors=@[UIColor.systemBlueColor,UIColor.systemOrangeColor,
        UIColor.systemPinkColor,UIColor.systemTealColor];
    UIColor *color=(probe && self.fixedProbe) ? UIColor.lightGrayColor : colors[self.phase%colors.count];
    [color setFill]; CGContextFillRect(context,self.bounds);
    return YES;
}
@end
@interface NGEdgeReplacementWallpaperView : NGEdgeWallpaperView
@end
@implementation NGEdgeReplacementWallpaperView
@end

@interface NGWallpaperScenario : NSObject
@property(nonatomic,strong) NGRecorder *recorder;
@property(nonatomic,strong) UIView *root;
@property(nonatomic,strong) SBDockView *dock;
@property(nonatomic,strong) NGWallpaperBackdrop *capture;
@property(nonatomic,strong) NGEdgeWallpaperView *wallpaper;
@property(nonatomic,strong) NGEdgeReplacementWallpaperView *replacement;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,copy) dispatch_block_t completion;
@property(nonatomic) NSUInteger caseIndex;
@property(nonatomic) NSUInteger step;
@property(nonatomic) NSUInteger savedFull;
@property(nonatomic) NSUInteger savedProbes;
@property(nonatomic) NSUInteger savedGeneration;
@property(nonatomic) CGRect savedFrame;
@property(nonatomic) CFTimeInterval lastGoodTime;
- (void)start;
- (void)advance;
@end
@implementation NGWallpaperScenario
- (void)check:(BOOL)passed name:(NSString *)name {
    NSString *identifier=[NSString stringWithFormat:@"sampler.%@.%@",NSStringFromClass(self.dock.class),name];
    [self.recorder check:passed name:identifier evidence:self.capture.diagnostics ?: @{}];
}
- (void)after:(NSTimeInterval)delay {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [self advance]; });
}
- (void)tick {
    [self.capture updateForDock:self.dock background:self.dock.backgroundView force:NO];
}
- (void)save {
    self.savedGeneration=self.capture.generation;
    self.savedFull=[self.capture.diagnostics[@"fullCaptureAttempts"] unsignedIntegerValue];
    self.savedProbes=[self.capture.diagnostics[@"probeAttempts"] unsignedIntegerValue];
}
- (void)start {
    Class cls=self.caseIndex==0 ? SBDockView.class : SBFloatingDockPlatterView.class;
    self.wallpaper=[[NGEdgeWallpaperView alloc] initWithFrame:self.root.bounds];
    self.wallpaper.fixedProbe=YES; self.wallpaper.opaque=YES; self.wallpaper.userInteractionEnabled=NO;
    [self.root insertSubview:self.wallpaper atIndex:0];
    self.dock=[[cls alloc] initWithFrame:CGRectMake(15,366,self.root.bounds.size.width-30,84)];
    [self.root addSubview:self.dock];
    self.capture=[[NGWallpaperBackdrop alloc] initWithFrame:CGRectZero];
    [self.dock insertSubview:self.capture belowSubview:self.dock.backgroundView];
    self.savedFrame=self.dock.backgroundView.frame;
    __weak NGWallpaperScenario *weak=self;
    self.timer=[NSTimer timerWithTimeInterval:0.025 repeats:YES block:^(NSTimer *timer) { (void)timer; [weak tick]; }];
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    self.step=0; [self after:0.6];
}
- (void)advance {
    NSDictionary *d=self.capture.diagnostics;
    switch (self.step++) {
        case 0:
            [self check:self.capture.hasFrame name:@"initial_frame"];
            [self save]; [self after:0.6]; return;
        case 1:
            [self check:self.capture.hasFrame && self.capture.generation==self.savedGeneration &&
                [d[@"probeAttempts"] unsignedIntegerValue]>self.savedProbes &&
                [d[@"fullCaptureAttempts"] unsignedIntegerValue]==self.savedFull name:@"stable_probe_skips_full_frame"];
            [self save]; [self after:3.4]; return;
        case 2:
            [self check:[d[@"fullCaptureAttempts"] unsignedIntegerValue]>self.savedFull &&
                self.capture.generation==self.savedGeneration name:@"periodic_full_frame_revalidation"];
            [self save]; self.wallpaper.phase=1;
            [self after:3.4]; return;
        case 3:
            [self check:self.capture.hasFrame && self.capture.generation>self.savedGeneration &&
                [d[@"fullCaptureAttempts"] unsignedIntegerValue]>self.savedFull name:@"equal_thumbnail_updates_full_frame"];
            [self save]; self.wallpaper.fixedProbe=NO; self.wallpaper.phase=2; self.wallpaper.failFull=YES;
            [self after:0.65]; return;
        case 4:
            [self check:!self.capture.hasFrame && [d[@"fullCaptureAttempts"] unsignedIntegerValue]>self.savedFull
                name:@"failed_full_capture_expires_frame"];
            [self save]; self.wallpaper.failFull=NO; [self after:0.5]; return;
        case 5:
            [self check:self.capture.hasFrame && self.capture.generation>self.savedGeneration
                name:@"failed_full_capture_retries_unchanged_probe"];
            self.replacement=[[NGEdgeReplacementWallpaperView alloc] initWithFrame:self.root.bounds];
            self.replacement.phase=3; self.replacement.opaque=YES;
            [self.root insertSubview:self.replacement aboveSubview:self.wallpaper];
            [self after:1.35]; return;
        case 6:
            [self check:self.capture.hasFrame && [d[@"sourceClass"] isEqual:NSStringFromClass(self.replacement.class)]
                name:@"rediscover_replaced_wallpaper_source"];
            [self save]; [self after:2.4]; return;
        case 7:
            [self check:self.capture.hasFrame && self.capture.generation==self.savedGeneration &&
                [d[@"sourceClass"] isEqual:NSStringFromClass(self.replacement.class)] name:@"replacement_remains_selected_across_rescans"];
            [self.replacement removeFromSuperview]; self.replacement=nil;
            [self after:0.5]; return;
        case 8:
            [self check:self.capture.hasFrame && [d[@"sourceClass"] isEqual:NSStringFromClass(self.wallpaper.class)]
                name:@"removed_replacement_recovers_old_source"];
            [self save]; self.dock.backgroundView.frame=CGRectZero;
            self.lastGoodTime=CACurrentMediaTime()-[d[@"lastSuccessAge"] doubleValue];
            [self after:0.4]; return;
        case 9:
            [self check:!self.capture.hasFrame && [d[@"fullCaptureAttempts"] unsignedIntegerValue]==self.savedFull
                name:@"empty_capture_geometry_expires_stale_frame"];
            [self check:!self.capture.hasFrame && CACurrentMediaTime()-self.lastGoodTime<0.65
                name:@"expiry_measured_from_last_success"];
            self.dock.backgroundView.frame=self.savedFrame;
            [self save]; [self after:0.45]; return;
        case 10:
            [self check:self.capture.hasFrame && self.capture.generation>self.savedGeneration
                name:@"geometry_recovery_with_identical_pixels"];
            [self save]; [self.dock removeFromSuperview];
            [self after:0.4]; return;
        case 11:
            [self check:!self.capture.hasFrame name:@"missing_window_expires_stale_frame"];
            [self.root addSubview:self.dock]; [self after:0.45]; return;
        case 12:
            [self check:self.capture.hasFrame && self.capture.generation>self.savedGeneration
                name:@"window_recovery_with_identical_pixels"];
            [self.timer invalidate]; self.timer=nil;
            [self.dock removeFromSuperview]; [self.wallpaper removeFromSuperview];
            self.dock=nil; self.capture=nil; self.wallpaper=nil;
            if (++self.caseIndex<2) { [self start]; return; }
            self.completion(); self.completion=nil; return;
    }
}
@end
void NGRunWallpaperEdgeTests(NGRecorder *recorder, UIView *root, dispatch_block_t completion) {
    NGWallpaperScenario *scenario=[NGWallpaperScenario new];
    scenario.recorder=recorder; scenario.root=root; scenario.completion=completion;
    [scenario start];
}
