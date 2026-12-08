#pragma once
#include <windows.h>
#include <stddef.h>
#include <stdint.h>

struct LuaApi {
    int (*gettop)(void*);
    void (*settop)(void*, int);
    void (*getfenv)(void*, int);
    int (*setfenv)(void*, int);
    int (*type)(void*, int);
    void (*getfield)(void*, int, const char*);
    void (*setfield)(void*, int, const char*);
    void (*pushstring)(void*, const char*);
    void (*pushinteger)(void*, ptrdiff_t);
    void (*pushnumber)(void*, double);
    void (*pushboolean)(void*, int);
    void (*pushnil)(void*);
    void (*pushcclosure)(void*, int (*)(void*), int);
    const char* (*tolstring)(void*, int, size_t*);
    ptrdiff_t (*tointeger)(void*, int);
    double (*tonumber)(void*, int);
    int (*toboolean)(void*, int);
    int (*loadstring)(void*, const char*);
    void* pcallTarget;
    void* callTarget;
    bool load(HMODULE lua);
};

constexpr int kLuaGlobals = -10002;
constexpr int kLuaTable = 5;
constexpr int kLuaFunction = 6;
constexpr int kLuaNumber = 3;

extern LuaApi lua;
extern uintptr_t gameBase;
extern int (*originalPcall)(void*, int, int, int);
void logLine(const char* text);
