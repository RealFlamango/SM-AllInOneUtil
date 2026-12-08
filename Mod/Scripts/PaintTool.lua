dofile("$GAME_DATA/Scripts/game/AnimationUtil.lua")
dofile("$GAME_DATA/Scripts/game/AllInOneUtil/Color.lua")
dofile("$GAME_DATA/Scripts/game/AllInOneUtil/Windows.lua")

AioPaintTool = class()

local GUI_PATH = "$GAME_DATA/AllInOneUtil/Gui/PaintPicker.gui"
local MODEL = "$GAME_DATA/AllInOneUtil/Models/PaintTool.rend"
local PREVIEW = "$GAME_DATA/AllInOneUtil/Models/PaintToolPreview.rend"
local TP_ANIMATIONS = "$GAME_DATA/Character/Char_Tools/Char_painttool/char_painttool_tp_animlist.rend"
local FP_ANIMATIONS = "$GAME_DATA/Character/Char_Tools/Char_painttool/char_painttool_fp_animlist.rend"
local CHARACTER_ANIMATIONS = "$GAME_DATA/Character/Char_Male/Animations/char_male_tp_painttool.rend"

sm.tool.preloadRenderables({ MODEL, PREVIEW, TP_ANIMATIONS, FP_ANIMATIONS, CHARACTER_ANIMATIONS })

local FRAME_WIDGETS = {
    default = "FrameDefault",
    defaultHoverCustom = "FrameDefaultCustomHover",
    custom = "FrameCustom",
    customHoverDefault = "FrameCustomDefaultHover"
}

local PALETTE = {
    "eeeeee", "f5f071", "cbf66f", "68ff88", "7eeded", "4c6fe3", "ae79f0", "ee7bf0", "f06767", "eeaf5c",
    "7f7f7f", "e2db13", "a0ea00", "19e753", "2ce6e6", "0a3ee2", "7514ed", "cf11d2", "d02525", "df7f00",
    "4a4a4a", "817c00", "577d07", "0e8031", "118787", "0f2e91", "500aa6", "720a74", "7c0000", "673b00",
    "222222", "323000", "375000", "064023", "0a4444", "0a1d5a", "35086c", "520653", "560202", "472800"
}

local function paletteIndex(hex)
    for i, value in ipairs(PALETTE) do
        if value == hex then return i end
    end
    return nil
end

local function inside(rect, x, y)
    return x >= rect[1] and x <= rect[3] and y >= rect[2] and y <= rect[4]
end

function AioPaintTool.server_onCreate(self)
    local saved = self.storage:load()
    self.sv = { colour = nil, windows = {} }
    if type(saved) == "table" then
        if AioColor.hexToRgb(saved.colour) then self.sv.colour = saved.colour end
        if type(saved.windows) == "table" then self.sv.windows = saved.windows end
    end
end

function AioPaintTool.sv_save(self)
    self.storage:save({ colour = self.sv.colour, windows = self.sv.windows })
end

function AioPaintTool.sv_restore(self, _, player)
    if self.tool:getOwner() ~= player or not self.sv then return end
    self.network:sendToClient(player, "cl_restore", { colour = self.sv.colour, windows = self.sv.windows })
end

function AioPaintTool.sv_window(self, data, player)
    if self.tool:getOwner() ~= player or type(data) ~= "table" or type(data.key) ~= "string" or type(data.x) ~= "number" or type(data.y) ~= "number" then return end
    self.sv.windows[data.key] = { x = data.x, y = data.y }
    self:sv_save()
end

function AioPaintTool.cl_restore(self, data)
    if not self.tool:isLocal() or type(data) ~= "table" then return end
    AioWindows.restore(data.windows)
    if self.menu and self.home then
        local saved = AioWindows.get("PaintPicker")
        if saved then
            self.menu.x = saved.x
            self.menu.y = saved.y
        end
    end
    if data.colour and AioColor.hexToRgb(data.colour) then self:cl_setHex(data.colour) end
end

function AioPaintTool.client_onCreate(self)
    if self.tool:isLocal() then self.network:sendToServer("sv_restore") end
    self.colour = "eeeeee"
    self.hue, self.sat, self.light = AioColor.hexToHsl(self.colour, 0)
    self.tab = "default"
    self.hover = nil
    self.equipped = false
    self.drag = nil
end

local function rectOf(widget)
    return { widget.x, widget.y, widget.x + widget.width, widget.y + widget.height }
end

function AioPaintTool.cl_widgets(self)
    if not self.menu then self.menu = sm.json.open(GUI_PATH) end
    self.widgets = {}
    local function index(widget)
        if widget.Name then self.widgets[widget.Name] = widget end
        for _, child in ipairs(widget.Childs or {}) do index(child) end
    end
    index(self.menu)
    if self.home then return end
    local w = self.widgets
    self.home = {}
    self.defaultNames = {}
    self.customNames = {}
    for name, widget in pairs(w) do
        local fixed = name:match("^Frame") or name:match("^Preload") or name == "WindowDrag" or name == "TabDefault" or name == "TabCustom" or name == "Picker"
        if not fixed and not name:match("Edge$") then
            self.home[name] = { x = widget.x, y = widget.y }
            local list = name:match("^Palette") and self.defaultNames or self.customNames
            list[#list + 1] = name
        end
    end
    self.frameX = w.FrameDefault.x
    local saved = AioWindows.get("PaintPicker")
    if saved then
        self.menu.x = saved.x
        self.menu.y = saved.y
    end
    self.layout = {
        square = rectOf(w.Square),
        ramps = { Hue = rectOf(w.Hue), Sat = rectOf(w.Sat), Light = rectOf(w.Light) },
        tabDefault = rectOf(w.TabDefault),
        tabCustom = rectOf(w.TabCustom),
        handleWidth = w.HueHandle.width,
        handleHeight = w.HueHandle.height,
        cursorSize = w.SquareCursor.width
    }
end

function AioPaintTool.cl_open(self)
    if not self.tool:isLocal() then return end
    self:cl_widgets()
    self.picker = sm.jsonGui.createGui({ isInteractive = true, needsCursor = true, hidesHotbar = false })
    self.pickerOpen = true
    self.closeKeyHeld = true
    self.closeDeadline = nil
    self.hover = nil
    self:cl_render()
end

function AioPaintTool.cl_close(self)
    if self.picker then self.picker:close() end
    self.pickerOpen = false
    self.lastClose = sm.game.getCurrentTick()
    self.network:sendToServer("sv_tint", self.colour)
end

function AioPaintTool.cl_activeFrame(self)
    if self.tab == "default" then
        return self.hover == "custom" and "defaultHoverCustom" or "default"
    end
    return self.hover == "default" and "customHoverDefault" or "custom"
end

function AioPaintTool.cl_place(self, names, visible)
    for _, name in ipairs(names) do
        local home = self.home[name]
        self.widgets[name].x = visible and home.x or -10000
        self.widgets[name].y = home.y
    end
end

function AioPaintTool.cl_render(self)
    if not self.picker or not self.widgets then return end
    local w = self.widgets
    local active = self:cl_activeFrame()
    for key, name in pairs(FRAME_WIDGETS) do
        w[name].x = key == active and self.frameX or -10000
    end
    self:cl_place(self.defaultNames, self.tab == "default")
    self:cl_place(self.customNames, self.tab == "custom")
    if self.tab == "default" then
        self:cl_renderSelection()
    else
        self:cl_renderCustom()
    end
    self.picker:render(self.menu)
end

function AioPaintTool.cl_renderSelection(self)
    local w = self.widgets
    local selected = paletteIndex(self.colour)
    if not selected then
        w.PaletteSelection.x = -10000
        return
    end
    local swatch = w[string.format("Palette%02d", selected - 1)]
    w.PaletteSelection.x = swatch.x + (swatch.width - w.PaletteSelection.width) / 2
    w.PaletteSelection.y = swatch.y + (swatch.height - w.PaletteSelection.height) / 2
end

function AioPaintTool.cl_renderCustom(self)
    local w = self.widgets
    local layout = self.layout
    local h, s, l = self.hue, self.sat, self.light
    local pureR, pureG, pureB = AioColor.hslToRgb(h, 1, 0.5)
    local midR, midG, midB = AioColor.hslToRgb(h, s, 0.5)
    local satEndR, satEndG, satEndB = AioColor.hslToRgb(h, 1, l)
    w.SquareHue.Colour = AioColor.guiColour(pureR, pureG, pureB)
    w.SatBase.Colour = AioColor.guiColour(l, l, l)
    w.SatOver.Colour = AioColor.guiColour(satEndR, satEndG, satEndB)
    w.LightLeftOver.Colour = AioColor.guiColour(midR, midG, midB)
    w.LightRightBase.Colour = AioColor.guiColour(midR, midG, midB)
    local square = layout.square
    w.SquareCursor.x = square[1] + s * (square[3] - square[1]) - layout.cursorSize / 2
    w.SquareCursor.y = square[2] + (1 - l) * (square[4] - square[2]) - layout.cursorSize / 2
    local fractions = { Hue = h / 360, Sat = s, Light = l }
    for name, rect in pairs(layout.ramps) do
        local handle = w[name .. "Handle"]
        handle.x = rect[1] + fractions[name] * (rect[3] - rect[1]) - layout.handleWidth / 2
        handle.y = (rect[2] + rect[4]) / 2 - layout.handleHeight / 2
    end
    w.HueValue.Caption = tostring(math.floor(h + 0.5) % 361)
    w.SatValue.Caption = tostring(math.floor(s * 100 + 0.5))
    w.LightValue.Caption = tostring(math.floor(l * 100 + 0.5))
    w.HexValue.Caption = self.colour:upper()
end

function AioPaintTool.cl_setHsl(self, h, s, l)
    self.hue = AioColor.clamp(h, 0, 360)
    self.sat = AioColor.clamp(s, 0, 1)
    self.light = AioColor.clamp(l, 0, 1)
    self.colour = AioColor.hslToHex(self.hue, self.sat, self.light)
    self:cl_applyTint()
    self.dirty = true
end

function AioPaintTool.cl_setHex(self, hex)
    local h, s, l = AioColor.hexToHsl(hex, self.hue)
    if not h then return false end
    self.hue, self.sat, self.light = h, s, l
    self.colour = hex
    self:cl_applyTint()
    self.dirty = true
    return true
end

function AioPaintTool.cl_applyTint(self)
    local colour = sm.color.new(self.colour .. "ff")
    self.tool:setTpColor(colour)
    if self.tool:isLocal() then self.tool:setFpColor(colour) end
end

function AioPaintTool.cl_drag(self, name, x, y)
    local left, top = self.picker:getWidgetAbsolutePosition(name)
    local right, bottom = self.picker:getWidgetAbsolutePosition(name .. "Edge")
    local u = AioColor.clamp((x - left) / math.max(right - left, 1), 0, 1)
    local v = AioColor.clamp((y - top) / math.max(bottom - top, 1), 0, 1)
    if name == "Square" then self:cl_setHsl(self.hue, u, 1 - v)
    elseif name == "Hue" then self:cl_setHsl(u * 360, self.sat, self.light)
    elseif name == "Sat" then self:cl_setHsl(self.hue, u, self.light)
    elseif name == "Light" then self:cl_setHsl(self.hue, self.sat, u) end
end

function AioPaintTool.cl_entry(self, name, text)
    local number = tonumber(text)
    if name == "HueValue" and number then self:cl_setHsl(number, self.sat, self.light)
    elseif name == "SatValue" and number then self:cl_setHsl(self.hue, number / 100, self.light)
    elseif name == "LightValue" and number then self:cl_setHsl(self.hue, self.sat, number / 100)
    elseif name == "HexValue" then
        local hex = text:gsub("#", ""):lower()
        self:cl_setHex(hex)
    end
    self.dirty = true
end

function AioPaintTool.cl_palette(self, name)
    local index = tonumber(name:match("%d+")) + 1
    if not PALETTE[index] then return end
    self:cl_setHex(PALETTE[index])
    self:cl_render()
    self:cl_close()
end

function AioPaintTool.cl_tab(self, name)
    self.tab = name == "TabCustom" and "custom" or "default"
    self.hover = nil
    self.dirty = true
end

function AioPaintTool.cl_updateHover(self)
    if not sm.aioCursor then return end
    local cursorX, cursorY, clientWidth = sm.aioCursor()
    if not cursorX then return end
    local left, top = self.picker:getWidgetAbsolutePosition("Picker")
    local right = self.picker:getWidgetAbsolutePosition("FrameEdge")
    local centre = (left + right) / 2
    local factor = centre > 1 and (clientWidth / 2) / centre or 1
    local x, y = cursorX / factor - left, cursorY / factor - top
    local hover = nil
    if self.tab == "default" and inside(self.layout.tabCustom, x, y) then hover = "custom"
    elseif self.tab == "custom" and inside(self.layout.tabDefault, x, y) then hover = "default" end
    if hover ~= self.hover then
        self.hover = hover
        self.dirty = true
    end
end

local CLOSE_KEYS = { "PreviousCreateRotation", "NextCreateRotation", "Inventory" }

function AioPaintTool.cl_entryEdit(self)
    self.lastEdit = sm.game.getCurrentTick()
end

function AioPaintTool.cl_pickerUpdate(self)
    if sm.aioBlockKeys then sm.aioBlockKeys(true) end
    self:cl_updateHover()
    if self.dirty then
        self.dirty = false
        self:cl_render()
    end
    if sm.aioBindingDown and AioWindows.closeRequested(self, CLOSE_KEYS) then self:cl_close() end
end

function AioPaintTool.client_onUpdate(self, dt)
    if self.tpAnimations then updateTpAnimations(self.tpAnimations, self.equipped, dt) end
    if self.fpAnimations and self.tool:isLocal() then updateFpAnimations(self.fpAnimations, self.equipped, dt) end
    if self.tool:isLocal() and self.pickerOpen and not pcall(self.cl_pickerUpdate, self) then
        self.pickerOpen = false
        self.picker = nil
    end
end

local MOVEMENT = {
    idle = "painttool_idle", idleRelaxed = "painttool_idle_relaxed",
    runFwd = "painttool_run_fwd", runBwd = "painttool_run_bwd",
    sprint = "painttool_sprint", sprintLeft = "painttool_sprint_left", sprintRight = "painttool_sprint_right",
    jump = "painttool_jump", jumpUp = "painttool_jump_up", jumpDown = "painttool_jump_down",
    land = "painttool_jump_land", landFwd = "painttool_jump_land_fwd", landBwd = "painttool_jump_land_bwd",
    landLeft = "painttool_jump_land_left", landRight = "painttool_jump_land_right",
    crouchIdle = "painttool_crouch_idle", crouchFwd = "painttool_crouch_fwd", crouchBwd = "painttool_crouch_bwd"
}

function AioPaintTool.cl_loadAnimations(self)
    self.tpAnimations = createTpAnimations(self.tool, {
        equip = { "painttool_pickup", { nextAnimation = "idle" } },
        unequip = { "painttool_putdown" },
        idle = { "painttool_idle", { looping = true } },
        idleRelaxed = { "painttool_idle_relaxed", { looping = true } },
        paint = { "painttool_paint", { nextAnimation = "idle" } },
        erase = { "painttool_erase", { nextAnimation = "idle" } }
    })
    for name, animation in pairs(MOVEMENT) do self.tool:setMovementAnimation(name, animation) end
    setTpAnimation(self.tpAnimations, "idle", 5.0)
    if self.tool:isLocal() then
        self.fpAnimations = createFpAnimations(self.tool, {
            equip = { "painttool_pickup", { nextAnimation = "idle" } },
            unequip = { "painttool_putdown" },
            idle = { "painttool_idle", { looping = true } },
            paint = { "painttool_paint", { nextAnimation = "idle", blendNext = 0.25 } },
            erase = { "painttool_erase", { nextAnimation = "idle", blendNext = 0.25 } }
        })
        setFpAnimation(self.fpAnimations, "idle", 0.0)
    end
end

function AioPaintTool.cl_play(self, erase)
    local name = erase and "erase" or "paint"
    if self.tpAnimations then setTpAnimation(self.tpAnimations, name, 0.1) end
    if self.tool:isLocal() and self.fpAnimations then setFpAnimation(self.fpAnimations, name, 0.08) end
end

function AioPaintTool.sv_use(self, erase, player)
    if self.tool:getOwner() ~= player then return end
    self.network:sendToClients("cl_use", erase and true or false)
end

function AioPaintTool.cl_use(self, erase)
    if self.tool:isLocal() then return end
    self:cl_play(erase)
end

function AioPaintTool.client_onEquip(self)
    self.equipped = true
    self.tool:setTpRenderables({ MODEL, TP_ANIMATIONS, CHARACTER_ANIMATIONS })
    if self.tool:isLocal() then self.tool:setFpRenderables({ MODEL, FP_ANIMATIONS }) end
    self:cl_loadAnimations()
    setTpAnimation(self.tpAnimations, "equip", 0.0001)
    if self.tool:isLocal() then swapFpAnimation(self.fpAnimations, "unequip", "equip", 0.2) end
    self:cl_applyTint()
end

function AioPaintTool.client_onUnequip(self)
    self.equipped = false
    self.drag = nil
    self:cl_hideOverlay()
    if self.picker then self.picker:close() end
    self.pickerOpen = false
    if sm.exists(self.tool) and self.tpAnimations then
        setTpAnimation(self.tpAnimations, "unequip")
        if self.tool:isLocal() and self.fpAnimations and self.fpAnimations.currentAnimation ~= "unequip" then
            swapFpAnimation(self.fpAnimations, "equip", "unequip", 0.2)
        end
    end
end

function AioPaintTool.client_onDestroy(self)
    self:cl_hideOverlay()
    if self.picker then self.picker:close() end
    self.pickerOpen = false
end

function AioPaintTool.client_onToggle(self)
    self.drag = nil
    self:cl_hideOverlay()
    if self.pickerOpen then
        self:cl_close()
    elseif not self.lastClose or sm.game.getCurrentTick() - self.lastClose > 2 then
        self:cl_open()
    end
    return true
end

function AioPaintTool.client_onReload(self)
    return false
end

function AioPaintTool.cl_hideOverlay(self)
    if self.overlayShown and sm.aioOverlay then
        sm.aioOverlay(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0)
        self.overlayShown = false
    end
end

local function floorVector(v)
    return sm.vec3.new(math.floor(v.x), math.floor(v.y), math.floor(v.z))
end

local function clampCell(value, low, high)
    local clamped = math.max(low, math.min(high, value))
    if math.abs(clamped - value) <= 1 then return clamped end
    return value
end

function AioPaintTool.cl_trace(self)
    local hit, result = sm.localPlayer.getRaycast(7.5)
    if hit and result.type == "joint" then
        local joint = result:getJoint()
        if joint and sm.exists(joint) then return { joint = joint, point = result.pointWorld } end
        return nil
    end
    if not hit or result.type ~= "body" then return nil end
    local shape = result:getShape()
    if not shape or not sm.exists(shape) then return nil end
    if not shape.isBlock then
        return { part = true, shape = shape, point = result.pointWorld, normal = result.normalWorld }
    end
    local normal = sm.vec3.closestAxis(result.normalLocal)
    local cell = floorVector(result.pointLocal * 4 - normal * 0.01)
    local low = shape:getLocalPosition()
    local size = shape:getBoundingBox() * 4
    local high = low + sm.vec3.new(math.floor(size.x + 0.5), math.floor(size.y + 0.5), math.floor(size.z + 0.5)) - sm.vec3.new(1, 1, 1)
    cell = sm.vec3.new(clampCell(cell.x, low.x, high.x), clampCell(cell.y, low.y, high.y), clampCell(cell.z, low.z, high.z))
    return { shape = shape, body = shape.body, bodyId = shape.body.id, cell = cell, normal = normal, point = result.pointWorld }
end

function AioPaintTool.cl_dragPlaneCell(self, drag)
    local body = drag.trace.body
    local rotation = body.worldRotation
    local worldNormal = rotation * drag.trace.normal
    local origin = sm.localPlayer.getRaycastStart()
    local direction = sm.localPlayer.getDirection()
    local denominator = direction:dot(worldNormal)
    if math.abs(denominator) <= 0.0001 then return nil end
    local distance = (drag.trace.point - origin):dot(worldNormal) / denominator
    if distance <= 0 or distance >= 30 then return nil end
    local local_ = sm.quat.inverse(rotation) * ((origin + direction * distance) - body:transformPoint(sm.vec3.new(0, 0, 0)))
    return floorVector(local_ * 4)
end

function AioPaintTool.cl_sample(self)
    local hit, result = sm.localPlayer.getRaycast(7.5)
    if not hit then return end
    local colour
    if result.type == "body" then
        local shape = result:getShape()
        if shape and sm.exists(shape) then colour = shape:getColor() end
    elseif result.type == "joint" then
        local joint = result:getJoint()
        if joint and sm.exists(joint) then colour = joint:getColor() end
    end
    if not colour then return end
    local hex = AioColor.rgbToHex(colour.r, colour.g, colour.b)
    self:cl_setHex(hex)
    self.network:sendToServer("sv_tint", self.colour)
    sm.gui.displayAlertText("Sampled #" .. hex:upper(), 2)
end

function AioPaintTool.cl_finishDrag(self, drag)
    if not sm.aioPaint then
        sm.gui.displayAlertText("Native bridge is not loaded; nothing was painted", 4)
        return
    end
    local t, a, b, n, p = drag.trace, drag.a, drag.b, drag.trace.normal, drag.trace.point
    local r, g, bl = tonumber(self.colour:sub(1, 2), 16), tonumber(self.colour:sub(3, 4), 16), tonumber(self.colour:sub(5, 6), 16)
    local colour = drag.erase and 0 or (4278190080 + bl * 65536 + g * 256 + r)
    local ok, message = sm.aioPaint(t.bodyId, p.x, p.y, p.z, n.x, n.y, n.z, a.x, a.y, a.z, b.x, b.y, b.z, colour)
    if not ok then
        sm.gui.displayAlertText(message or "Paint rejected", 3)
    else
        self:cl_play(drag.erase)
        self.network:sendToServer("sv_use", drag.erase)
    end
end

function AioPaintTool.cl_updateDrag(self, trace)
    local drag = self.drag
    if not sm.exists(drag.trace.body) then
        self.drag = nil
        self:cl_hideOverlay()
        return
    end
    local normal = drag.trace.normal
    local cell = self:cl_dragPlaneCell(drag)
    if cell then
        local a = drag.a
        local function limit(axisNormal, start, value)
            if axisNormal ~= 0 then return start end
            return math.max(start - 31, math.min(start + 31, value))
        end
        drag.b = sm.vec3.new(limit(normal.x, a.x, cell.x), limit(normal.y, a.y, cell.y), limit(normal.z, a.z, cell.z))
    end
    if sm.aioOverlay then
        local body = drag.trace.body
        local rotation = body.worldRotation
        local origin = body:transformPoint(sm.vec3.new(0, 0, 0))
        local a, b = drag.a, drag.b
        if sm.aioOverlay(1, a.x, a.y, a.z, b.x, b.y, b.z, rotation.x, rotation.y, rotation.z, rotation.w, origin.x, origin.y, origin.z) == true then
            self.overlayShown = true
        end
    end
end

function AioPaintTool.client_onEquippedUpdate(self, primary, secondary)
    if self.pickerOpen then
        self.drag = nil
        self:cl_hideOverlay()
        return true, true
    end
    pcall(function()
        sm.gui.setInteractionText("", sm.gui.getKeyBinding("Create", true), "Paint", sm.gui.getKeyBinding("Attack", true), "Erase", sm.gui.getKeyBinding("PreviousCreateRotation", true), "Colours", sm.gui.getKeyBinding("Camera", true), "Sample")
    end)
    local trace = self:cl_trace()
    if sm.aioPickPressed and sm.aioPickPressed() then self:cl_sample() end
    local drag = self.drag
    if drag and ((drag.erase and primary == 1) or (not drag.erase and secondary == 1)) then
        self.drag = nil
        self:cl_hideOverlay()
        return true, true
    end
    if (primary == 1 or secondary == 1) and trace and trace.joint then
        self.network:sendToServer("sv_paintJoint", { joint = trace.joint, colour = self.colour, erase = secondary == 1, point = trace.point })
        self.drag = nil
        self:cl_hideOverlay()
        return true, true
    end
    if (primary == 1 or secondary == 1) and trace and trace.part then
        self.network:sendToServer("sv_paintPart", { shape = trace.shape, colour = self.colour, erase = secondary == 1, point = trace.point, normal = trace.normal })
        self.drag = nil
        self:cl_hideOverlay()
        return true, true
    end
    if primary == 1 or secondary == 1 then
        self.drag = trace and { trace = trace, a = trace.cell, b = trace.cell, erase = secondary == 1 } or nil
    end
    drag = self.drag
    if drag then
        self:cl_updateDrag(trace)
        drag = self.drag
        if drag and ((drag.erase and secondary == 3) or (not drag.erase and primary == 3)) then
            self:cl_finishDrag(drag)
            self.drag = nil
            self:cl_hideOverlay()
        end
    elseif trace and not trace.part and not trace.joint then
        self:cl_hideOverlay()
        sm.visualization.setBlockVisualization(trace.cell, false, trace.shape)
    else
        self:cl_hideOverlay()
    end
    return true, true
end

function AioPaintTool.sv_paintPart(self, data, player)
    if type(data) ~= "table" or self.tool:getOwner() ~= player or not player.character then return end
    if not AioColor.hexToRgb(data.colour) then return end
    local shape = data.shape
    if not shape or not sm.exists(shape) or shape.isBlock or not shape.body:isPaintable() then return end
    if (shape.worldPosition - player.character.worldPosition):length() > 20 then return end
    local colour = data.erase and sm.item.getShapeDefaultColor(shape.uuid) or sm.color.new(data.colour .. "ff")
    if shape:getColor() ~= colour then shape:setColor(colour) end
    self.network:sendToClients("cl_partPainted", { position = data.point or shape.worldPosition, colour = tostring(colour):sub(1, 6), erase = data.erase })
end

function AioPaintTool.sv_paintJoint(self, data, player)
    if type(data) ~= "table" or self.tool:getOwner() ~= player or not player.character then return end
    if not AioColor.hexToRgb(data.colour) then return end
    local joint = data.joint
    if not joint or not sm.exists(joint) then return end
    local colour = sm.color.new(data.colour .. "ff")
    if data.erase then
        local ok, default = pcall(sm.item.getShapeDefaultColor, joint.uuid)
        colour = ok and default or sm.color.new("ffffffff")
    end
    joint:setColor(colour)
    self.network:sendToClients("cl_partPainted", { position = data.point or player.character.worldPosition, colour = tostring(colour):sub(1, 6), erase = data.erase })
end

function AioPaintTool.cl_partPainted(self, data)
    sm.effect.playEffect(data.erase and "Paintcharacter - Erase" or "PaintTool - Paint", data.position)
    sm.particle.createParticle("paint_smoke", data.position, sm.quat.identity(), sm.color.new(data.colour .. "ff"))
    self:cl_play(data.erase)
end

function AioPaintTool.sv_tint(self, hex, player)
    if self.tool:getOwner() ~= player or not AioColor.hexToRgb(hex) then return end
    if self.sv.colour ~= hex then
        self.sv.colour = hex
        self:sv_save()
    end
    self.network:sendToClients("cl_tint", hex)
end

function AioPaintTool.cl_tint(self, hex)
    if self.tool:isLocal() then return end
    local colour = sm.color.new(hex .. "ff")
    self.tool:setTpColor(colour)
end
