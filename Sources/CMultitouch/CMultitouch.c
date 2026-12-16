#include "CMultitouch.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdbool.h>

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, MMMTTouch *, int, double, int);

static CFMutableArrayRef (*p_MTDeviceCreateList)(void);
static void (*p_MTRegisterContactFrameCallback)(MTDeviceRef, MTContactCallback);
static void (*p_MTUnregisterContactFrameCallback)(MTDeviceRef, MTContactCallback);
static int32_t (*p_MTDeviceStart)(MTDeviceRef, int);
static int32_t (*p_MTDeviceStop)(MTDeviceRef);
static bool (*p_MTDeviceIsBuiltIn)(MTDeviceRef);
static int32_t (*p_MTDeviceGetSensorSurfaceDimensions)(MTDeviceRef, int *, int *);

#define MM_MAX_DEVICES 8
// Superfícies menores que isso (em mm) são de mouse, não de trackpad.
#define MM_MIN_TRACKPAD_WIDTH_MM 80.0f

static MTDeviceRef g_devices[MM_MAX_DEVICES];
static float g_width[MM_MAX_DEVICES];
static float g_height[MM_MAX_DEVICES];
static int g_deviceCount = 0;
static CFMutableArrayRef g_list = NULL;
static MMFrameCallback g_callback = NULL;
static bool g_loaded = false;

int mm_mt_load(void) {
    if (g_loaded) return 0;
    void *h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                     RTLD_NOW);
    if (!h) return -1;
    p_MTDeviceCreateList = dlsym(h, "MTDeviceCreateList");
    p_MTRegisterContactFrameCallback = dlsym(h, "MTRegisterContactFrameCallback");
    p_MTUnregisterContactFrameCallback = dlsym(h, "MTUnregisterContactFrameCallback");
    p_MTDeviceStart = dlsym(h, "MTDeviceStart");
    p_MTDeviceStop = dlsym(h, "MTDeviceStop");
    p_MTDeviceIsBuiltIn = dlsym(h, "MTDeviceIsBuiltIn");
    p_MTDeviceGetSensorSurfaceDimensions = dlsym(h, "MTDeviceGetSensorSurfaceDimensions");
    if (!p_MTDeviceCreateList || !p_MTRegisterContactFrameCallback || !p_MTDeviceStart) {
        return -2;
    }
    g_loaded = true;
    return 0;
}

static int frame_callback(MTDeviceRef device, MMMTTouch *touches, int count, double timestamp, int frame) {
    (void)frame;
    MMFrameCallback cb = g_callback;
    if (!cb) return 0;
    for (int i = 0; i < g_deviceCount; i++) {
        if (g_devices[i] == device) {
            cb(i, touches, count, timestamp, g_width[i], g_height[i]);
            return 0;
        }
    }
    return 0;
}

int mm_mt_start(MMFrameCallback callback) {
    if (mm_mt_load() != 0) return -1;
    mm_mt_stop();
    g_callback = callback;
    g_list = p_MTDeviceCreateList();
    if (!g_list) return 0;
    CFIndex n = CFArrayGetCount(g_list);
    for (CFIndex i = 0; i < n && g_deviceCount < MM_MAX_DEVICES; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(g_list, i);
        int w = 0, h = 0; // centésimos de mm
        if (p_MTDeviceGetSensorSurfaceDimensions) p_MTDeviceGetSensorSurfaceDimensions(dev, &w, &h);
        float wmm = w > 0 ? w / 100.0f : 0;
        float hmm = h > 0 ? h / 100.0f : 0;
        bool builtIn = p_MTDeviceIsBuiltIn ? p_MTDeviceIsBuiltIn(dev) : false;
        if (!builtIn && wmm > 0 && wmm < MM_MIN_TRACKPAD_WIDTH_MM) continue;
        if (wmm <= 0) { wmm = 130.0f; hmm = 80.0f; }
        g_devices[g_deviceCount] = dev;
        g_width[g_deviceCount] = wmm;
        g_height[g_deviceCount] = hmm;
        g_deviceCount++;
        p_MTRegisterContactFrameCallback(dev, frame_callback);
        p_MTDeviceStart(dev, 0);
    }
    return g_deviceCount;
}

void mm_mt_stop(void) {
    for (int i = 0; i < g_deviceCount; i++) {
        if (p_MTUnregisterContactFrameCallback) p_MTUnregisterContactFrameCallback(g_devices[i], frame_callback);
        if (p_MTDeviceStop) p_MTDeviceStop(g_devices[i]);
    }
    g_deviceCount = 0;
    if (g_list) { CFRelease(g_list); g_list = NULL; }
}
