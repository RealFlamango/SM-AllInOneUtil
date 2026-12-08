#include "Core.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <MinHook.h>
#include "Input.h"
#include "MiddleClick.h"
#include "PaintBridge.h"

namespace {

const uintptr_t kApplyRva = 0x42ab10;
const uintptr_t kConstructRva = 0x4232c0;
const uintptr_t kUpdateRva = 0x425b20;
const uintptr_t kVtableRva = 0x14dcac0;
const uintptr_t kModeRva = 0x19d1570;
const uintptr_t kOverlayRendererRva = 0x1a71078;
const uintptr_t kOverlayMatrixRva = 0x24e700;
const uintptr_t kOverlayQuatRva = 0x24f1e0;
const uintptr_t kOverlayConstRva = 0x19d1b38;
const uintptr_t kOverlayScaleRva = 0x177d654;
const uintptr_t kOverlayHalfRva = 0x177d784;

struct Region {
    int body;
    int type;
    float hit[3];
    int normal[3];
    int a[3];
    int b[3];
    int pad[2];
};
static_assert(sizeof(Region) == 64, "Region layout");

using ApplyFn = uintptr_t (*)(void*, Region*, uint32_t);
using ConstructFn = void* (*)(void*);
using UpdateFn = void (*)(void*, float);

ApplyFn originalApply = nullptr;
ConstructFn originalConstruct = nullptr;
UpdateFn originalUpdate = nullptr;
void* paintContext = nullptr;

bool contextValid() {
    __try {
        return paintContext && *(uintptr_t*)paintContext == gameBase + kVtableRva;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}

uintptr_t hookedApply(void* context, Region* region, uint32_t colour) {
    paintContext = context;
    return originalApply(context, region, colour);
}

void* hookedConstruct(void* object) {
    void* result = originalConstruct(object);
    paintContext = object;
    return result;
}

void hookedUpdate(void* object, float dt) {
    originalUpdate(object, dt);
    paintContext = object;
}

bool contextHooksEnabled = false;

void enableContextHooks() {
    if (contextHooksEnabled) return;
    contextHooksEnabled = true;
    MH_EnableHook((void*)(gameBase + kApplyRva));
    MH_EnableHook((void*)(gameBase + kConstructRva));
    MH_EnableHook((void*)(gameBase + kUpdateRva));
}

int reply(void* L, bool ok, const char* message) {
    lua.pushboolean(L, ok);
    lua.pushstring(L, message);
    return 2;
}

bool readNumbers(void* L, int count, double* out) {
    if (lua.gettop(L) != count) return false;
    for (int i = 0; i < count; i++) {
        if (lua.type(L, i + 1) != kLuaNumber) return false;
        out[i] = lua.tonumber(L, i + 1);
        if (!isfinite(out[i])) return false;
    }
    return true;
}

int apiPaint(void* L) {
    double v[14];
    if (!readNumbers(L, 14, v)) return reply(L, false, "Expected 14 numeric arguments");
    int mode = *(int*)(gameBase + kModeRva);
    int submode = *(int*)(gameBase + kModeRva + 4);
    bool needsTool = mode == 14 || (mode == 15 && submode == 3);
    if (needsTool && !contextValid()) {
        enableContextHooks();
        return reply(L, false, "Paint once with the normal paint tool, then try again");
    }
    Region region = {};
    region.body = (int)v[0];
    region.type = 1;
    int axes = 0;
    for (int i = 0; i < 3; i++) {
        region.hit[i] = (float)v[1 + i];
        region.normal[i] = (int)v[4 + i];
        if (abs(region.normal[i]) > 1) return reply(L, false, "Invalid face");
        axes += abs(region.normal[i]);
        region.a[i] = (int)v[7 + i];
        region.b[i] = (int)v[10 + i];
        if (abs(region.a[i]) > 4096 || abs(region.b[i]) > 4096 || abs(region.a[i] - region.b[i]) > 31) return reply(L, false, "Selection too large");
    }
    if (axes != 1) return reply(L, false, "Face must be axis aligned");
    uint32_t colour = (uint32_t)v[13];
    if (colour != 0 && (colour >> 24) != 255) return reply(L, false, "Colour must be opaque or zero");
    uintptr_t result = originalApply(contextValid() ? paintContext : nullptr, &region, colour);
    return reply(L, (result & 255) != 0, "Region processed");
}

int apiOverlay(void* L) {
    double v[14];
    if (!readNumbers(L, 14, v)) return reply(L, false, "Expected 14 numeric arguments");
    __try {
        uintptr_t renderer = *(uintptr_t*)(gameBase + kOverlayRendererRva);
        if (!renderer) return reply(L, false, "Renderer not ready");
        char* slot = (char*)renderer + 0x208;
        if (v[0] == 0) {
            *(int*)slot = 0;
            return reply(L, true, "Overlay hidden");
        }
        int a[3], b[3], size[3], low[3];
        int* extra = (int*)(gameBase + kOverlayConstRva);
        for (int i = 0; i < 3; i++) {
            a[i] = (int)v[1 + i];
            b[i] = (int)v[4 + i];
            if (abs(a[i]) > 4096 || abs(b[i]) > 4096) return reply(L, false, "Cell out of range");
            size[i] = abs(b[i] - a[i]) + extra[i];
            low[i] = a[i] < b[i] ? a[i] : b[i];
        }
        float scale = *(float*)(gameBase + kOverlayScaleRva);
        float half = *(float*)(gameBase + kOverlayHalfRva);
        float local[3];
        for (int i = 0; i < 3; i++) local[i] = ((float)low[i] + (float)size[i] * half) * scale;
        float qx = (float)v[7], qy = (float)v[8], qz = (float)v[9], qw = (float)v[10];
        float t[3] = { (float)v[11], (float)v[12], (float)v[13] };
        float R[3][3] = {
            { 1 - 2 * (qy * qy + qz * qz), 2 * (qx * qy - qz * qw), 2 * (qx * qz + qy * qw) },
            { 2 * (qx * qy + qz * qw), 1 - 2 * (qx * qx + qz * qz), 2 * (qy * qz - qx * qw) },
            { 2 * (qx * qz - qy * qw), 2 * (qy * qz + qx * qw), 1 - 2 * (qx * qx + qy * qy) }
        };
        float position[3];
        for (int i = 0; i < 3; i++) position[i] = R[i][0] * local[0] + R[i][1] * local[1] + R[i][2] * local[2] + t[i];
        float* P = ((float* (*)())(gameBase + kOverlayMatrixRva))();
        float m[16] = {};
        for (int r = 0; r < 3; r++)
            for (int c = 0; c < 3; c++)
                m[r * 4 + c] = P[0 * 4 + c] * R[r][0] + P[1 * 4 + c] * R[r][1] + P[2 * 4 + c] * R[r][2];
        m[12] = position[0];
        m[13] = position[1];
        m[14] = position[2];
        m[15] = 1;
        float q[4];
        ((void (*)(float*, float*))(gameBase + kOverlayQuatRva))(m, q);
        *(int*)(slot + 4) = size[0];
        *(int*)(slot + 8) = size[1];
        *(int*)(slot + 12) = size[2];
        *(float*)(slot + 0x10) = position[0];
        *(float*)(slot + 0x14) = position[1];
        *(float*)(slot + 0x18) = position[2];
        memcpy(slot + 0x1c, q, 16);
        *(int*)slot = 1;
        return reply(L, true, "Overlay shown");
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return reply(L, false, "Overlay access fault");
    }
}

struct Entry {
    const char* name;
    int (*function)(void*);
};

const Entry kEntries[] = {
    { "aioPaint", apiPaint },
    { "aioOverlay", apiOverlay },
    { "aioPickPressed", apiPickPressed },
    { "aioBindingDown", apiBindingDown },
    { "aioScroll", apiScroll },
    { "aioBlockKeys", apiBlockKeys },
    { "aioCurrentSlot", apiCurrentSlot },
    { "aioConnectEnter", apiConnectEnter },
    { "aioCursor", apiCursor },
};

void installEntries(void* L) {
    if (lua.type(L, -1) != kLuaTable) return;
    lua.getfield(L, -1, "aioConnectEnter");
    bool missing = lua.type(L, -1) != kLuaFunction;
    lua.settop(L, lua.gettop(L) - 1);
    if (!missing) return;
    for (const Entry& entry : kEntries) {
        lua.pushcclosure(L, entry.function, 0);
        lua.setfield(L, -2, entry.name);
    }
}

}

bool installPaintBridge() {
    const unsigned char expected[] = { 0x48, 0x89, 0x5c, 0x24, 0x20, 0x55, 0x56, 0x57 };
    if (memcmp((void*)(gameBase + kApplyRva), expected, sizeof(expected)) != 0) return false;
    if (MH_CreateHook((void*)(gameBase + kApplyRva), hookedApply, (void**)&originalApply) != MH_OK) return false;
    if (MH_CreateHook((void*)(gameBase + kConstructRva), hookedConstruct, (void**)&originalConstruct) != MH_OK) return false;
    if (MH_CreateHook((void*)(gameBase + kUpdateRva), hookedUpdate, (void**)&originalUpdate) != MH_OK) return false;
    return true;
}

void registerLuaApi(void* L, int nargs) {
    int top = lua.gettop(L);
    if (top >= nargs + 1 && lua.type(L, -nargs - 1) == kLuaFunction) {
        lua.getfenv(L, -nargs - 1);
        if (lua.type(L, -1) == kLuaTable) {
            lua.getfield(L, -1, "sm");
            installEntries(L);
        }
        lua.settop(L, top);
    }
    lua.getfield(L, kLuaGlobals, "sm");
    installEntries(L);
    lua.settop(L, top);
}
