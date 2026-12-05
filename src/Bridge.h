#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSBundle * _Nullable NGBundleResources(void);
FOUNDATION_EXPORT NSBundle * _Nullable NGBundleGlassify(void);
FOUNDATION_EXPORT NSArray<NSString *> *NGPreferencePaths(void);
FOUNDATION_EXPORT NSDictionary *NGReadPreferences(void);
FOUNDATION_EXPORT NSString * _Nullable NGInstallPrefix(void);
FOUNDATION_EXPORT void NGInstallDockHooks(void);
FOUNDATION_EXPORT BOOL NGStorePreference(NSString *key, id value);
FOUNDATION_EXPORT void NGPreferencesReload(void);
FOUNDATION_EXPORT BOOL NGDockEnabled(void);
FOUNDATION_EXPORT NSInteger NGDockStyle(void);
FOUNDATION_EXPORT void NGRefreshDock(UIView *dock);
FOUNDATION_EXPORT void NGRefreshDocks(void);
FOUNDATION_EXPORT void NGRemoveDock(UIView *dock);
FOUNDATION_EXPORT void NGRefreshAll(void);
// Shared, privacy-safe phase logger: deduplicated by stage/kind/style/flags,
// with a hard cap of 128 records per process. Main queue only.
typedef NS_ENUM(NSUInteger, NGDockStage) {
    NGDockStageLoaded, NGDockStageHookPending, NGDockStageHookReady,
    NGDockStageHookCalled, NGDockStageMountEnter, NGDockStageMountRejected,
    NGDockStageResourcesMissing, NGDockStageRendererMissing, NGDockStageMounted,
    NGDockStageSuspended, NGDockStageSourcePending, NGDockStageSourceReady,
    NGDockStageGPUWaiting, NGDockStageGPUReady, NGDockStageRestored,
    NGDockStageDiscovery, NGDockStageCaptureFailed, NGDockStageBridgeState,
    NGDockStageCount
};
FOUNDATION_EXPORT void NGDockLogStage(NGDockStage stage, Class _Nullable dockClass, NSInteger style, NSUInteger flags);
#ifdef NG_TESTING
FOUNDATION_EXPORT NSDictionary *NGDockDiagnostics(UIView *dock);
#endif

@protocol NGGlassComponent <NSObject>
@property(nonatomic,copy,nullable) void (^onReady)(void);
- (void)configureWithRadius:(CGFloat)radius source:(UIView *)source excluded:(NSArray<UIView *> *)excluded;
- (void)invalidateBackdrop;
- (void)setRenderingActive:(BOOL)active;
@end
NS_ASSUME_NONNULL_END
