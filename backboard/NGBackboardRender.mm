#import "NGBackboardRender.h"
#import "NGTheseusClearRenderer.h"
#import "NGDockIPC.h"
#import "NGDockAppearance.h"
#import <os/lock.h>
#include <atomic>
#include <notify.h>
#include <string.h>

namespace {

static NGBackboardRenderBindings gBindings{};
static bool gConfigured = false;
static os_unfair_lock gNotifyLock = OS_UNFAIR_LOCK_INIT;
static std::atomic<int> gStateTokens[2]{{-1}, {-1}};
static std::atomic<bool> gHasPackedGeometry[2]{{false}, {false}};
static std::atomic<uint64_t> gPackedGeometry[2]{{0}, {0}};

struct RenderCall {
    void *self;
    void *filter;
    uintptr_t opaque2;
    void *context;
    float opacity;
    void *surface;
    float scale;
    uintptr_t flags;
    uintptr_t tail0;
    uintptr_t tail1;
    uintptr_t tail2;
    bool legacy;
    double opaqueD2;
};

template <typename T>
static T ReadField(const void *base, ptrdiff_t offset) {
    T value{};
    if (base && offset >= 0) memcpy(&value, (const char *)base + offset, sizeof(T));
    return value;
}

static inline void *ReadObjCPtr(const void *base, ptrdiff_t offset) {
    if (!base || offset < 0) return nullptr;
    uintptr_t raw = ReadField<uintptr_t>(base, offset);
    return (raw < 0x10000u) ? nullptr : (void *)raw;
}

static bool DimensionMatches(NSUInteger source, NSUInteger destination) {
    if (source < 2 || destination < 2) return false;
    return destination >= source
        ? ((destination - source <= 192) && (destination <= source * 2))
        : (source - destination <= 64);
}

static NGDockGeometryState ReadDockGeometry(bool isFloating) {
    NGDockGeometryState empty = {0.0f, 0.0f, 0.0f, 3.0f, false, false, false};
    int slot = isFloating ? 1 : 0;
    int token = gStateTokens[slot].load(std::memory_order_acquire);
    if (__builtin_expect(token < 0, 0)) {
        static const char *const kSlotNames[2] = { NG_DOCK_STATE_SLOT_DOCK, NG_DOCK_STATE_SLOT_FLOATING };
        os_unfair_lock_lock(&gNotifyLock);
        token = gStateTokens[slot].load(std::memory_order_relaxed);
        if (token < 0) {
            int registered = -1;
            if (notify_register_check(kSlotNames[slot], &registered) == NOTIFY_STATUS_OK && registered >= 0) {
                gHasPackedGeometry[slot].store(false, std::memory_order_relaxed);
                gStateTokens[slot].store(registered, std::memory_order_release);
                token = registered;
            }
        }
        os_unfair_lock_unlock(&gNotifyLock);
    }
    if (token < 0) return empty;
    int changed = 0;
    if (gHasPackedGeometry[slot].load(std::memory_order_acquire) &&
        notify_check(token, &changed) == NOTIFY_STATUS_OK &&
        changed == 0) {
        return NGDockUnpackGeometryState(gPackedGeometry[slot].load(std::memory_order_relaxed));
    }

    uint64_t packed = 0;
    if (notify_get_state(token, &packed) != NOTIFY_STATUS_OK) return empty;
    gPackedGeometry[slot].store(packed, std::memory_order_relaxed);
    gHasPackedGeometry[slot].store(true, std::memory_order_release);
    return NGDockUnpackGeometryState(packed);
}

static void RunStockPass(const RenderCall &a) {
    if (a.legacy && gBindings.previousRender14) {
        gBindings.previousRender14(a.self, a.filter, a.opaque2, a.context, a.opacity,
                                   a.surface, 0.0f, a.opaqueD2, a.tail0, a.tail1, a.tail2);
    } else if (gBindings.previousRender13) {
        gBindings.previousRender13(a.self, a.filter, a.opaque2, a.context, a.opacity,
                                   a.surface, 0.0f, a.flags, a.tail0, a.tail1, a.tail2);
    }
}

static void ExecuteRender(const RenderCall &a) {
    if (!gConfigured) {
        RunStockPass(a);
        return;
    }
    const NGBackboardRenderLayout &layout = gBindings.layout;
    if (layout.commandBufferOffset < 0 || layout.sourceTextureOffset < 0 ||
        layout.destinationTextureOffset < 0 || layout.contextDestinationOffset < 0) {
        RunStockPass(a);
        return;
    }

    uint32_t atom = a.filter ? ReadField<uint32_t>(a.filter, layout.filterAtomOffset) : 0;
    NGBackboardRoute route{};
    if (!gBindings.lookupRoute || !gBindings.lookupRoute(atom, &route)) {
        RunStockPass(a);
        return;
    }

    void *initialCmdPtr = ReadObjCPtr(a.context, layout.commandBufferOffset);
    void *sourcePtr = ReadObjCPtr(a.surface, layout.sourceTextureOffset);
    if (!initialCmdPtr || !sourcePtr) {
        RunStockPass(a);
        return;
    }

    // Run stock pass at scale=0 to let QuartzCore allocate and bind the destination surface.
    RunStockPass(a);

    void *destSurface = ReadField<void *>(a.context, layout.contextDestinationOffset);
    if ((uintptr_t)destSurface < 0x10000u) return;
    __unsafe_unretained id<MTLTexture> destination = (__bridge id<MTLTexture>)ReadObjCPtr(destSurface, layout.destinationTextureOffset);
    __unsafe_unretained id<MTLTexture> source = (__bridge id<MTLTexture>)sourcePtr;
    __unsafe_unretained id<MTLCommandBuffer> command = (__bridge id<MTLCommandBuffer>)ReadObjCPtr(a.context, layout.commandBufferOffset);
    id<MTLDevice> device = source.device;
    if (!destination || !command || !device) return;
    if (destination.device != device) return;
    if (!DimensionMatches(source.width, destination.width) ||
        !DimensionMatches(source.height, destination.height)) return;
    if (!(destination.usage & MTLTextureUsageRenderTarget)) return;
    if (!gBindings.stopEncoders) return;

    gBindings.stopEncoders(a.context);
    command = (__bridge id<MTLCommandBuffer>)ReadObjCPtr(a.context, layout.commandBufferOffset);
    if (!command) return;

    NGDockGeometryState geometry = ReadDockGeometry(route.isFloating);
    bool isDark = NGDockRenderDark(geometry.valid, geometry.isDark, route.isDark);
    NGTheseusRenderToDestination(device, nil, command, source, destination, &geometry, isDark);
}

} // namespace

NGBackboardRenderLayout NGBackboardLayoutForOS(unsigned major, ptrdiff_t commandBufferOffset) {
    NGBackboardRenderLayout layout{};
    layout.filterAtomOffset = major < 15 ? 0x14 : 0x18;
    layout.sourceTextureOffset = major < 17 ? 0x58 : 0x60;
    layout.destinationTextureOffset = layout.sourceTextureOffset;
    layout.contextDestinationOffset = major == 16 ? 0x110 : ((major >= 18 || major == 15) ? 0x108 : 0xf8);
    layout.commandBufferOffset = commandBufferOffset;
    return layout;
}

bool NGBackboardRenderConfigure(const NGBackboardRenderBindings *bindings) {
    if (!bindings || !bindings->lookupRoute || !bindings->stopEncoders) return false;
    if (!bindings->previousRender13 && !bindings->previousRender14) return false;
    if (bindings->layout.filterAtomOffset < 0 ||
        bindings->layout.sourceTextureOffset < 0 ||
        bindings->layout.destinationTextureOffset < 0 ||
        bindings->layout.contextDestinationOffset < 0 ||
        bindings->layout.commandBufferOffset < 0) return false;
    gBindings = *bindings;
    gConfigured = true;
    return true;
}

void NGBackboardRender13(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, uintptr_t flags,
                         uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8) {
    @autoreleasepool {
        ExecuteRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                       flags, opaque6, opaque7, opaque8, false, 0.0});
    }
}

void NGBackboardRender14(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, double opaqueD2,
                         uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7) {
    @autoreleasepool {
        ExecuteRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                       0, opaque5, opaque6, opaque7, true, opaqueD2});
    }
}

void NGBackboardRenderShutdown(void) {
    gConfigured = false;
    os_unfair_lock_lock(&gNotifyLock);
    for (int i = 0; i < 2; ++i) {
        int token = gStateTokens[i].exchange(-1, std::memory_order_acq_rel);
        if (token >= 0) notify_cancel(token);
        gHasPackedGeometry[i].store(false, std::memory_order_release);
        gPackedGeometry[i].store(0, std::memory_order_relaxed);
    }
    os_unfair_lock_unlock(&gNotifyLock);
    NGTheseusRendererShutdown();
    memset(&gBindings, 0, sizeof(gBindings));
}
