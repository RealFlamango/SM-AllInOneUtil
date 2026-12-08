#include "Core.h"
#include <stdio.h>
#include <string.h>
#include "MiddleClick.h"
#include "Keybinds.h"

namespace {

const uintptr_t kSandboxRva = 0x1a71630;
const uintptr_t kPlayerRva = 0x1a710a0;

int side() {
    __try {
        uintptr_t sb = *(uintptr_t*)(gameBase + kSandboxRva);
        if (!sb || !*(char*)(sb + 0x59)) return 0;
        if (*(char*)(sb + 0x5a) == 1) return *(char*)(sb + 0x344) ? 2 : 0;
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

uintptr_t inventory() {
    __try {
        uintptr_t p = *(uintptr_t*)(gameBase + kPlayerRva);
        return p ? *(uintptr_t*)(p + 0x3e8) : 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return 0; }
}

int currentFlat() {
    __try {
        uintptr_t inv = inventory();
        if (!inv) return -1;
        unsigned c = *(unsigned*)(inv + 0x34), r = *(unsigned*)(inv + 0x38);
        return (c < 10 && r < 3) ? (int)(c + r * 10) : -1;
    } __except (EXCEPTION_EXECUTE_HANDLER) { return -1; }
}

void selectFlat(int f) {
    __try {
        uintptr_t inv = inventory();
        if (!inv || f < 0 || f >= 30) return;
        *(int*)(inv + 0x28) = f % 10;
        *(int*)(inv + 0x2c) = f / 10;
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
}

const char* kClientChunk =
    "local _,cur=...\n"
    "local ok,hb=pcall(sm.localPlayer.getHotbar) if not ok or not hb then return end\n"
    "local size=hb:getSize()\n"
    "local function empty(i) local it=hb:getItem(i) return (not it) or (not it.quantity) or it.quantity<=0 end\n"
    "local heldPlaceable=true\n"
    "if not empty(cur) then\n"
    " local held=hb:getItem(cur).uuid\n"
    " local text=tostring(held)\n"
    " if text=='c60b9627-fc2b-4319-97c5-05921cb976c6' or text=='cfda03be-4be8-4c55-9bda-ad02c35ca431' then return end\n"
    " heldPlaceable=sm.item.isBlock(held) or sm.item.isPart(held)\n"
    "end\n"
    "local ok2,hit,res=pcall(sm.localPlayer.getRaycast,200) if not ok2 or not hit then return end\n"
    "local uuid\n"
    "if res.type=='body' then local s=res:getShape() if s then uuid=s.uuid end\n"
    "elseif res.type=='joint' then local j=res:getJoint() if j then uuid=j.uuid end end\n"
    "if not uuid then return end\n"
    "local want=tostring(uuid)\n"
    "for i=0,size-1 do if not empty(i) and tostring(hb:getItem(i).uuid)==want then return 'S',i,'' end end\n"
    "local free\n"
    "if empty(cur) then free=cur else\n"
    " local rows=math.max(1,math.floor(size/10))\n"
    " local row,col=math.floor(cur/10),cur%10\n"
    " for k=1,9 do local i=row*10+(col+k)%10 if i<size and empty(i) then free=i break end end\n"
    " if not free then\n"
    "  for r=1,rows-1 do\n"
    "   local rr=(row+r)%rows\n"
    "   for c=0,9 do local i=rr*10+c if i<size and empty(i) then free=i break end end\n"
    "   if free then break end\n"
    "  end\n"
    " end\n"
    "end\n"
    "if not free then if heldPlaceable then free=cur else return end end\n"
    "return 'A',free,want";

const char* kServerChunk =
    "local uuid,slot=...\n"
    "local p=sm.player.getAllPlayers()[1] if not p then return end\n"
    "local hb=p:getHotbar() if not hb then return end\n"
    "sm.container.beginTransaction()\n"
    "sm.container.setItem(hb,slot,sm.uuid.new(uuid),1)\n"
    "sm.container.endTransaction()";

const char* kConnectEnter =
    "local text=...\n"
    "local slot=tonumber(text)\n"
    "local p=sm.player.getAllPlayers()[1] if not p or not slot then return end\n"
    "local hb=p:getHotbar() if not hb then return end\n"
    "local it=hb:getItem(slot)\n"
    "if not it or tostring(it.uuid)~='e0316917-1d3d-4292-8181-59eb6d1badbe' then return end\n"
    "sm.container.beginTransaction()\n"
    "sm.container.setItem(hb,slot,sm.uuid.new('8c7efc37-cd7c-4262-976e-39585f8527bf'),1)\n"
    "sm.container.endTransaction()\n"
    "return 'S',slot,''";

const char* kConnectLeave =
    "local text=...\n"
    "local slot=tonumber(text)\n"
    "local p=sm.player.getAllPlayers()[1] if not p or not slot then return end\n"
    "local hb=p:getHotbar() if not hb then return end\n"
    "local it=hb:getItem(slot)\n"
    "if not it or tostring(it.uuid)~='8c7efc37-cd7c-4262-976e-39585f8527bf' then return end\n"
    "sm.container.beginTransaction()\n"
    "sm.container.setItem(hb,slot,sm.uuid.new('e0316917-1d3d-4292-8181-59eb6d1badbe'),1)\n"
    "sm.container.endTransaction()";

const char* kConnectLook =
    "local hit,res=sm.localPlayer.getRaycast(7.5)\n"
    "if not hit then return 'L',0,'' end\n"
    "if res.type=='joint' then return 'I',0,'' end\n"
    "if res.type=='body' then\n"
    " local s=res:getShape()\n"
    " if s and sm.exists(s) and s.interactable then return 'I',0,'' end\n"
    "end\n"
    "return 'L',0,''";


int connectPhase = 0;
int connectSlot = -1;
bool connectUseHeld = true;

volatile bool pending = false;
char pendingUuid[64];
int pendingSlot;

struct Out { char mode; int slot; char uuid[64]; };

bool runChunk(void* L, int nargs, const char* code, const char* arg1, int arg2, Out* out) {
    int top = lua.gettop(L);
    bool ok = false;
    if (lua.loadstring(L, code) == 0) {
        if (top >= nargs + 1 && lua.type(L, -nargs - 2) == 6) {
            lua.getfenv(L, -nargs - 2);
            if (lua.type(L, -1) == 5) lua.setfenv(L, -2);
            else lua.settop(L, lua.gettop(L) - 1);
        }
        lua.pushstring(L, arg1);
        lua.pushinteger(L, arg2);
        if (originalPcall(L, 2, 3, 0) == 0) {
            if (out && lua.type(L, -3) == 4) {
                const char* m = lua.tolstring(L, -3, 0);
                const char* u = lua.tolstring(L, -1, 0);
                if (m && m[0] && u) {
                    out->mode = m[0];
                    out->slot = (int)lua.tointeger(L, -2);
                    strncpy_s(out->uuid, 64, u, _TRUNCATE);
                    ok = true;
                }
            } else if (!out) ok = true;
        } else {
            const char* e = lua.tolstring(L, -1, 0);
            if (e) {
                char b[300];
                _snprintf_s(b, _TRUNCATE, "Lua error: %s", e);
                logLine(b);
            }
        }
    }
    lua.settop(L, top);
    return ok;
}

bool mouseEdge() {
    static ULONGLONG last = 0;
    static bool was = false;
    ULONGLONG now = GetTickCount64();
    if (now - last < 8) return false;
    last = now;
    DWORD pid = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &pid);
    bool down = pid == GetCurrentProcessId() && (GetAsyncKeyState(VK_MBUTTON) & 0x8000) != 0;
    bool edge = down && !was;
    was = down;
    return edge;
}

}

void middleClickTick(void* L, int nargs) {
    static bool busy = false;
    if (busy) return;
    busy = true;
    int s = side();
    if (s == 2 && connectPhase == 1) {
        char text[32];
        _snprintf_s(text, _TRUNCATE, "%d", connectSlot);
        Out o = {};
        if (runChunk(L, nargs, kConnectEnter, text, 0, &o) && o.mode == 'S') {
            connectPhase = 2;
            connectUseHeld = true;
            logLine("Connect mode: entered.");
        } else {
            connectPhase = 0;
            logLine("Connect mode: no free slot.");
        }
    } else if (s == 2 && connectPhase == 3) {
        char text[32];
        _snprintf_s(text, _TRUNCATE, "%d", connectSlot);
        runChunk(L, nargs, kConnectLeave, text, 0, 0);
        connectPhase = 0;
        logLine("Connect mode: left.");
    } else if (s == 1 && connectPhase == 2) {
        if (currentFlat() != connectSlot) {
            connectPhase = 3;
        } else {
            bool down = bindingDown("Use");
            if (down && !connectUseHeld) {
                Out o = {};
                if (runChunk(L, nargs, kConnectLook, "", 0, &o) && o.mode == 'L') connectPhase = 3;
            }
            connectUseHeld = down;
        }
    }
    if (s == 2 && pending) {
        pending = false;
        runChunk(L, nargs, kServerChunk, pendingUuid, pendingSlot, 0);
        logLine("Server: slot written.");
    } else if (s == 1 && !pending && mouseEdge()) {
        int cur = currentFlat();
        Out o = {};
        if (cur >= 0 && runChunk(L, nargs, kClientChunk, "", cur, &o)) {
            char b[100];
            if (o.mode == 'S') {
                selectFlat(o.slot);
                _snprintf_s(b, _TRUNCATE, "Selected existing item at slot %d.", o.slot);
                logLine(b);
            } else if (o.mode == 'A') {
                strcpy_s(pendingUuid, o.uuid);
                pendingSlot = o.slot;
                pending = true;
                selectFlat(o.slot);
                _snprintf_s(b, _TRUNCATE, "Queued new item for slot %d.", o.slot);
                logLine(b);
            }
        }
    }
    busy = false;
}

int apiCurrentSlot(void* L) {
    lua.pushnumber(L, (double)currentFlat());
    return 1;
}

int apiConnectEnter(void* L) {
    if (connectPhase == 0) {
        connectSlot = (int)lua.tonumber(L, 1);
        connectPhase = 1;
    }
    return 0;
}
