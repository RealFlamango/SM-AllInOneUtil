#include "Core.h"
#include <MinHook.h>
#include "Input.h"
#include "Keybinds.h"

namespace {

volatile LONG scrollAccumulated = 0;
volatile ULONGLONG scrollRequestedAt = 0;
volatile ULONGLONG blockRequestedAt = 0;
volatile ULONGLONG blockUseRequestedAt = 0;

using RawInputFn = UINT(WINAPI*)(HRAWINPUT, UINT, LPVOID, PUINT, UINT);
RawInputFn originalRawInput = nullptr;
void* rawInputTarget = nullptr;

bool gameFocused() {
    DWORD pid = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &pid);
    return pid == GetCurrentProcessId();
}

UINT WINAPI hookedRawInput(HRAWINPUT handle, UINT command, LPVOID data, PUINT size, UINT headerSize) {
    UINT result = originalRawInput(handle, command, data, size, headerSize);
    if (!data || command != RID_INPUT || result == (UINT)-1) return result;
    RAWINPUT* input = (RAWINPUT*)data;
    if (input->header.dwType == RIM_TYPEKEYBOARD) {
        ULONGLONG now = GetTickCount64();
        int key = input->data.keyboard.VKey;
        bool blocked = false;
        if (now - blockRequestedAt < 250 && (bindingHasKey("Inventory", key) || bindingHasKey("Use", key))) blocked = true;
        if (now - blockUseRequestedAt < 250 && bindingHasKey("Use", key)) blocked = true;
        if (blocked) {
            input->data.keyboard.VKey = 0;
            input->data.keyboard.MakeCode = 0;
        }
        return result;
    }
    if (GetTickCount64() - scrollRequestedAt >= 250) return result;
    if (input->header.dwType != RIM_TYPEMOUSE) return result;
    if (!(input->data.mouse.usButtonFlags & RI_MOUSE_WHEEL)) return result;
    if (!gameFocused() || !bindingDown("Sprint")) return result;
    InterlockedAdd(&scrollAccumulated, (short)input->data.mouse.usButtonData);
    input->data.mouse.usButtonFlags &= ~RI_MOUSE_WHEEL;
    input->data.mouse.usButtonData = 0;
    return result;
}

}

bool installInputHook() {
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    void* target = user32 ? (void*)GetProcAddress(user32, "GetRawInputData") : nullptr;
    if (!target) return false;
    rawInputTarget = target;
    return MH_CreateHook(target, hookedRawInput, (void**)&originalRawInput) == MH_OK;
}

void enableInputHook() {
    if (rawInputTarget) MH_EnableHook(rawInputTarget);
}

int apiBindingDown(void* L) {
    const char* action = lua.tolstring(L, 1, 0);
    lua.pushboolean(L, gameFocused() && action && bindingDown(action));
    return 1;
}

int apiPickPressed(void* L) {
    static bool wasDown = false;
    bool down = gameFocused() && (GetAsyncKeyState(VK_MBUTTON) & 0x8000) != 0;
    bool pressed = down && !wasDown;
    wasDown = down;
    lua.pushboolean(L, pressed);
    return 1;
}

int apiBlockKeys(void* L) {
    static bool hookEnabled = false;
    if (!hookEnabled) {
        hookEnabled = true;
        enableInputHook();
    }
    if (lua.toboolean(L, 1)) blockRequestedAt = GetTickCount64();
    else blockUseRequestedAt = GetTickCount64();
    return 0;
}

int apiScroll(void* L) {
    static bool hookEnabled = false;
    if (!hookEnabled) {
        hookEnabled = true;
        enableInputHook();
    }
    scrollRequestedAt = GetTickCount64();
    LONG total = InterlockedExchange(&scrollAccumulated, 0);
    LONG remainder = total % WHEEL_DELTA;
    if (remainder) InterlockedAdd(&scrollAccumulated, remainder);
    lua.pushnumber(L, (double)(total / WHEEL_DELTA));
    return 1;
}

int apiCursor(void* L) {
    HWND window = GetForegroundWindow();
    DWORD pid = 0;
    GetWindowThreadProcessId(window, &pid);
    POINT point;
    RECT client;
    if (pid != GetCurrentProcessId() || !GetCursorPos(&point) || !ScreenToClient(window, &point) || !GetClientRect(window, &client)) {
        lua.pushnil(L);
        return 1;
    }
    lua.pushnumber(L, point.x);
    lua.pushnumber(L, point.y);
    lua.pushnumber(L, client.right - client.left);
    lua.pushnumber(L, client.bottom - client.top);
    return 4;
}
