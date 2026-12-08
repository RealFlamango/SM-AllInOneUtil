#include "Core.h"
#include <stdio.h>
#include <MinHook.h>
#include "Input.h"
#include "MiddleClick.h"
#include "PaintBridge.h"

LuaApi lua;
uintptr_t gameBase;
int (*originalPcall)(void*, int, int, int) = nullptr;

namespace {

HMODULE moduleHandle;
wchar_t logPath[MAX_PATH];
void (*originalCall)(void*, int, int) = nullptr;

int hookedPcall(void* L, int a, int b, int c) {
    middleClickTick(L, a);
    registerLuaApi(L, a);
    return originalPcall(L, a, b, c);
}

void hookedCall(void* L, int a, int b) {
    middleClickTick(L, a);
    registerLuaApi(L, a);
    originalCall(L, a, b);
}

DWORD WINAPI start(void*) {
    wchar_t path[MAX_PATH];
    GetModuleFileNameW(moduleHandle, path, MAX_PATH);
    wchar_t* slash = wcsrchr(path, L'\\');
    if (!slash) return 0;
    wcscpy_s(slash + 1, MAX_PATH - (slash + 1 - path), L"AllInOneUtil.log");
    wcscpy_s(logPath, path);
    gameBase = (uintptr_t)GetModuleHandleW(0);
    auto nt = (IMAGE_NT_HEADERS64*)(gameBase + ((IMAGE_DOS_HEADER*)gameBase)->e_lfanew);
    if (nt->FileHeader.TimeDateStamp != 1794831492 || nt->OptionalHeader.SizeOfImage != 29540352) {
        logLine("Unsupported executable; disabled.");
        return 0;
    }
    HMODULE luaModule = GetModuleHandleW(L"lua51.dll");
    if (!luaModule || !lua.load(luaModule)) {
        logLine("Lua runtime not available.");
        return 0;
    }
    if (MH_Initialize() != MH_OK) {
        logLine("MinHook init failed.");
        return 0;
    }
    if (MH_CreateHook(lua.pcallTarget, hookedPcall, (void**)&originalPcall) != MH_OK ||
        MH_CreateHook(lua.callTarget, hookedCall, (void**)&originalCall) != MH_OK) {
        logLine("Lua hooks failed.");
        return 0;
    }
    if (!installPaintBridge()) logLine("Paint bridge unavailable.");
    if (!installInputHook()) logLine("Input hook unavailable.");
    bool enabled = MH_EnableHook(lua.pcallTarget) == MH_OK && MH_EnableHook(lua.callTarget) == MH_OK;
    if (enabled) logLine("AllInOneUtil loaded on 1.0.7a.903.");
    return 0;
}

}

void logLine(const char* text) {
    FILE* f = nullptr;
    _wfopen_s(&f, logPath, L"a");
    if (f) {
        fprintf(f, "%s\n", text);
        fclose(f);
    }
}

BOOL WINAPI DllMain(HMODULE handle, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        moduleHandle = handle;
        DisableThreadLibraryCalls(handle);
        HANDLE thread = CreateThread(0, 0, start, 0, 0, 0);
        if (thread) CloseHandle(thread);
    }
    return TRUE;
}
