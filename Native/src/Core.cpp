#include "Core.h"

bool LuaApi::load(HMODULE module) {
#define BIND(member, symbol) member = (decltype(member))GetProcAddress(module, symbol); if (!member) return false;
    BIND(gettop, "lua_gettop")
    BIND(settop, "lua_settop")
    BIND(getfenv, "lua_getfenv")
    BIND(setfenv, "lua_setfenv")
    BIND(type, "lua_type")
    BIND(getfield, "lua_getfield")
    BIND(setfield, "lua_setfield")
    BIND(pushstring, "lua_pushstring")
    BIND(pushinteger, "lua_pushinteger")
    BIND(pushnumber, "lua_pushnumber")
    BIND(pushboolean, "lua_pushboolean")
    BIND(pushnil, "lua_pushnil")
    BIND(pushcclosure, "lua_pushcclosure")
    BIND(tolstring, "lua_tolstring")
    BIND(tointeger, "lua_tointeger")
    BIND(tonumber, "lua_tonumber")
    BIND(toboolean, "lua_toboolean")
    BIND(loadstring, "luaL_loadstring")
    BIND(pcallTarget, "lua_pcall")
    BIND(callTarget, "lua_call")
#undef BIND
    return true;
}
