dofile("$GAME_DATA/Scripts/game/AnimationUtil.lua")
dofile("$GAME_DATA/Scripts/game/AllInOneUtil/Windows.lua")
dofile("$GAME_DATA/Scripts/game/AllInOneUtil/Blueprint.lua")

AioBlockEditor = class()

AioFlyState = AioFlyState or {}

local prettyJson, highlightJson, stripColours = AioBlueprint.prettyJson, AioBlueprint.highlightJson, AioBlueprint.stripColours
local roundedEqual, locateChild, locateJoint = AioBlueprint.roundedEqual, AioBlueprint.locateChild, AioBlueprint.locateJoint

local GUI_PATH = "$GAME_DATA/AllInOneUtil/Gui/BlockEditor.gui"
local AXIS_UNITS = { x = sm.vec3.new(1, 0, 0), y = sm.vec3.new(0, 1, 0), z = sm.vec3.new(0, 0, 1) }
local AXIS_LENGTH = 1.0
local AXIS_BLOCK = sm.uuid.new("628b2d61-5ceb-43e9-8334-a4135566df7a")
local AXIS_COLOURS = { x = sm.color.new("e03030ff"), y = sm.color.new("30c030ff"), z = sm.color.new("3060f0ff") }
local AXIS_DIM = { x = sm.color.new("6a1f1fff"), y = sm.color.new("1f5c1fff"), z = sm.color.new("1f3280ff") }
local AXIS_THICKNESS = 0.025
local MODEL = "$GAME_DATA/AllInOneUtil/Models/BlockEditor.rend"
local PREVIEW = "$GAME_DATA/AllInOneUtil/Models/BlockEditorPreview.rend"
local TP_ANIMATIONS = "$GAME_DATA/Character/Char_Tools/Char_connecttool/char_connecttool_tp_animlist.rend"
local FP_ANIMATIONS = "$GAME_DATA/Character/Char_Tools/Char_connecttool/char_connecttool_fp_animlist.rend"
local CHARACTER_ANIMATIONS = "$GAME_DATA/Character/Char_Male/Animations/char_male_tp_connecttool.rend"
sm.tool.preloadRenderables({ MODEL, PREVIEW, TP_ANIMATIONS, FP_ANIMATIONS, CHARACTER_ANIMATIONS })


local DRAG_PANELS = {
    EditorDrag = { "EditorPanel", "BlockEditor" },
    MoveDrag = { "MovePanel", "BlockMove" },
    SizeDrag = { "SizePanel", "BlockSize" }
}

local FLY_LEVELS = { 1, 1.5, 3, 5, 7, 10 }
local FLY_BASE = 2.5
local FLY_SPRINT_RATIO = 2.65

local function axisVector(code)
    local unit = { sm.vec3.new(1, 0, 0), sm.vec3.new(0, 1, 0), sm.vec3.new(0, 0, 1) }
    local vector = unit[math.abs(code)]
    return code < 0 and vector * -1 or vector
end

local function loadWidgets(path)
    local menu = sm.json.open(path)
    local widgets = {}
    local function index(widget)
        if widget.Name then widgets[widget.Name] = widget end
        for _, child in ipairs(widget.Childs or {}) do index(child) end
    end
    index(menu)
    return menu, widgets
end

local function jointFrame(joint)
    local shape = joint:getShapeA()
    local body = shape.body
    local ok, origin = pcall(function() return body:transformPoint((joint:getLocalPosition() + sm.vec3.new(0.5, 0.5, 0.5)) * 0.25) end)
    return ok and origin or shape.worldPosition, body.worldRotation
end

local function jointPlacement(joint)
    local origin, bodyRotation = jointFrame(joint)
    local okPosition, position = pcall(function() return joint:getWorldPosition() end)
    local okRotation, rotation = pcall(function() return joint:getWorldRotation() end)
    if not okRotation or not rotation then
        okRotation, rotation = pcall(function() return bodyRotation * joint:getLocalRotation() end)
    end
    local ok, size = pcall(sm.item.getShapeSize, joint.uuid)
    local offset = ok and size and (size - sm.vec3.new(1, 1, 1)) * 0.125 or sm.vec3.zero()
    local finalRotation = okRotation and rotation or bodyRotation
    return (okPosition and position or origin) + finalRotation * offset, finalRotation
end

local UNIT_SCALE = sm.vec3.new(0.25, 0.25, 0.25)

local function highlightScale(target, kind)
    if kind == "joint" then return UNIT_SCALE end
    if target.isBlock or sm.item.isBlock(target.uuid) then return target:getBoundingBox() end
    local ok, size = pcall(sm.item.getShapeSize, target.uuid)
    if ok and size and size.x == 1 and size.y == 1 and size.z == 1 then return target:getBoundingBox() end
    return UNIT_SCALE
end

local function shapeCentre(shape)
    if shape.isBlock then
        return shape.body:transformPoint(shape:getLocalPosition() * 0.25 + shape:getBoundingBox() * 0.5)
    end
    return shape.worldPosition
end

local function shapeRotation(shape)
    return shape.isBlock and shape.body.worldRotation or shape.worldRotation
end

function AioBlockEditor.server_onCreate(self)
    local owner = self.tool:getOwner()
    if owner and AioFlyState[owner.id] then self.flying = true end
    local saved = self.storage:load()
    self.sv = { windows = type(saved) == "table" and type(saved.windows) == "table" and saved.windows or {} }
end

function AioBlockEditor.sv_restore(self, _, player)
    if self.tool:getOwner() ~= player or not self.sv then return end
    self.network:sendToClient(player, "cl_restore", { windows = self.sv.windows, flying = self.flying and true or false })
end

function AioBlockEditor.sv_window(self, data, player)
    if self.tool:getOwner() ~= player or type(data) ~= "table" or type(data.key) ~= "string" or type(data.x) ~= "number" or type(data.y) ~= "number" then return end
    self.sv.windows[data.key] = { x = data.x, y = data.y }
    self.storage:save({ windows = self.sv.windows })
end

function AioBlockEditor.cl_restore(self, data)
    if not self.tool:isLocal() or type(data) ~= "table" then return end
    AioWindows.restore(data.windows)
    if data.flying then self.fly = true end
end

function AioBlockEditor.client_onCreate(self)
    if self.tool:isLocal() then self.network:sendToServer("sv_restore") end
    self.equipped = false
    self.fly = false
    self.flyLevel = 1
    self.axes = {}
end

local MOVEMENT = {
    idle = "connecttool_idle", idleRelaxed = "connecttool_idle_relaxed",
    runFwd = "connecttool_run_fwd", runBwd = "connecttool_run_bwd",
    sprint = "connecttool_sprint", sprintLeft = "connecttool_sprint_left", sprintRight = "connecttool_sprint_right",
    jump = "connecttool_jump", jumpUp = "connecttool_jump_up", jumpDown = "connecttool_jump_down",
    land = "connecttool_jump_land", landFwd = "connecttool_jump_land_fwd", landBwd = "connecttool_jump_land_bwd",
    landLeft = "connecttool_jump_land_left", landRight = "connecttool_jump_land_right",
    crouchIdle = "connecttool_crouch_idle", crouchFwd = "connecttool_crouch_fwd", crouchBwd = "connecttool_crouch_bwd"
}

function AioBlockEditor.cl_loadAnimations(self)
    self.tpAnimations = createTpAnimations(self.tool, {
        equip = { "connecttool_pickup", { nextAnimation = "idle" } },
        unequip = { "connecttool_putdown" },
        idle = { "connecttool_idle", { looping = true } },
        idleRelaxed = { "connecttool_idle_relaxed", { looping = true } },
        useIdle = { "connecttool_use_idle", { looping = true } },
        useEnd = { "connecttool_use_connect", { nextAnimation = "idle" } }
    })
    for name, animation in pairs(MOVEMENT) do self.tool:setMovementAnimation(name, animation) end
    setTpAnimation(self.tpAnimations, "idle", 5.0)
    if self.tool:isLocal() then
        self.fpAnimations = createFpAnimations(self.tool, {
            equip = { "connecttool_pickup", { nextAnimation = "idle" } },
            unequip = { "connecttool_putdown" },
            idle = { "connecttool_idle", { looping = true } },
            sprintInto = { "connecttool_sprint_into", { nextAnimation = "sprintIdle" } },
            sprintIdle = { "connecttool_sprint_idle", { looping = true } },
            sprintExit = { "connecttool_sprint_exit", { nextAnimation = "idle" } },
            useIdle = { "connecttool_use_idle", { looping = true } },
            useEnd = { "connecttool_use_connect", { nextAnimation = "idle", blendNext = 0.5 } }
        })
        setFpAnimation(self.fpAnimations, "idle", 0.0)
    end
end

local ANIMATION_BLEND = { useIdle = { 0.25, 0.25 }, useEnd = { 0.4, 0.3 } }

function AioBlockEditor.cl_play(self, name)
    local blend = ANIMATION_BLEND[name] or { 0.1, 0.1 }
    if self.tpAnimations then setTpAnimation(self.tpAnimations, name, blend[1]) end
    if self.tool:isLocal() and self.fpAnimations then setFpAnimation(self.fpAnimations, name, blend[2]) end
end

function AioBlockEditor.cl_animate(self, name)
    self:cl_play(name)
    self.network:sendToServer("sv_animate", name)
end

function AioBlockEditor.sv_animate(self, name, player)
    if self.tool:getOwner() ~= player or (name ~= "useIdle" and name ~= "useEnd") then return end
    self.network:sendToClients("cl_animation", name)
end

function AioBlockEditor.cl_animation(self, name)
    if self.tool:isLocal() then return end
    self:cl_play(name)
end

function AioBlockEditor.cl_sprintAnimation(self)
    local animations = self.fpAnimations
    if not animations or not self.tool:isLocal() then return end
    local sprinting = self.tool:isSprinting()
    local current = animations.currentAnimation
    if sprinting and current == "idle" then
        swapFpAnimation(animations, "sprintExit", "sprintInto", 0.2)
    elseif not sprinting and (current == "sprintInto" or current == "sprintIdle") then
        swapFpAnimation(animations, "sprintInto", "sprintExit", 0.2)
    end
end

function AioBlockEditor.client_onEquip(self)
    self.equipped = true
    self.useHeld = true
    self.tool:setTpRenderables({ MODEL, TP_ANIMATIONS, CHARACTER_ANIMATIONS })
    if self.tool:isLocal() then self.tool:setFpRenderables({ MODEL, FP_ANIMATIONS }) end
    self:cl_loadAnimations()
    setTpAnimation(self.tpAnimations, "equip", 0.0001)
    if self.tool:isLocal() then swapFpAnimation(self.fpAnimations, "unequip", "equip", 0.2) end
end

function AioBlockEditor.client_onUnequip(self)
    self.equipped = false
    self.hover = nil
    self:cl_closeEditor()
    self:cl_hideEffects()
    if sm.exists(self.tool) and self.tpAnimations then
        setTpAnimation(self.tpAnimations, "unequip")
        if self.tool:isLocal() and self.fpAnimations and self.fpAnimations.currentAnimation ~= "unequip" then
            swapFpAnimation(self.fpAnimations, "equip", "unequip", 0.2)
        end
    end
end

function AioBlockEditor.client_onDestroy(self)
    self:cl_closeEditor()
    self:cl_destroyEffects()
end

function AioBlockEditor.cl_destroyEffects(self)
    self:cl_hideEffects()
    self:cl_closeEditor()
end

function AioBlockEditor.cl_hideEffects(self)
    if self.highlight and sm.exists(self.highlight) then self.highlight:destroy() end
    self.highlight = nil
    self.highlightShape = nil
    self:cl_closeOverlay()
end

function AioBlockEditor.cl_updateHighlight(self, target, kind)
    if not target then
        if self.highlight and sm.exists(self.highlight) then self.highlight:destroy() end
        self.highlight = nil
        self.highlightShape = nil
        return
    end
    if self.highlightShape ~= target or not self.highlight or not sm.exists(self.highlight) then
        if self.highlight and sm.exists(self.highlight) then self.highlight:destroy() end
        self.highlight = sm.effect.createEffect("ShapeRenderable")
        self.highlight:setParameter("uuid", target.uuid)
        self.highlight:setParameter("visualization", true)
        self.highlight:setParameter("visualizationColor", "Builder Guide Error")
        self.highlight:setScale(highlightScale(target, kind))
        self.highlight:start()
        self.highlightShape = target
    end
    if kind == "joint" then
        local position, rotation = jointPlacement(target)
        self.highlight:setPosition(position)
        self.highlight:setRotation(rotation)
    else
        self.highlight:setPosition(shapeCentre(target))
        self.highlight:setRotation(shapeRotation(target))
    end
end

local AXIS_PIECES = 4

function AioBlockEditor.cl_closeOverlay(self)
    if self.axisEffects then
        for _, kinds in pairs(self.axisEffects) do
            for _, pool in pairs(kinds) do
                for _, effect in ipairs(pool) do
                    if sm.exists(effect) then
                        effect:stop()
                        effect:destroy()
                    end
                end
            end
        end
        self.axisEffects = nil
    end
end

function AioBlockEditor.cl_guiRects(self, width, height)
    local rects = {}
    if not self.editorOpen or not self.gui then return rects end
    local rootLeft, rootTop = self.gui:getWidgetAbsolutePosition("Editor")
    local rootRight, rootBottom = self.gui:getWidgetAbsolutePosition("EditorEdge")
    local unit = (rootRight - rootLeft) / math.max(self.menu.width, 1)
    local scale = height / math.max(rootBottom - rootTop, 1)
    local centreX, centreY = (rootLeft + rootRight) / 2, (rootTop + rootBottom) / 2
    for _, name in ipairs({ "EditorPanel", "MovePanel", "SizePanel" }) do
        local panel = self.widgets[name]
        if panel.x > -5000 then
            local left, top = self.gui:getWidgetAbsolutePosition(name)
            local function px(x) return width / 2 + (x - centreX) * scale end
            local function py(y) return height / 2 + (y - centreY) * scale end
            rects[#rects + 1] = { px(left), py(top), px(left + panel.width * unit), py(top + panel.height * unit) }
        end
    end
    return rects
end

local function clipInterval(piece, rect)
    local x0, y0, x1, y1 = piece[1], piece[2], piece[3], piece[4]
    local dx, dy = x1 - x0, y1 - y0
    local lower, upper = 0, 1
    local inside = true
    local function clip(delta, distance)
        if delta == 0 then
            if distance < 0 then inside = false end
        else
            local ratio = distance / delta
            if delta < 0 then
                if ratio > upper then inside = false elseif ratio > lower then lower = ratio end
            else
                if ratio < lower then inside = false elseif ratio < upper then upper = ratio end
            end
        end
    end
    clip(-dx, x0 - rect[1])
    clip(dx, rect[3] - x0)
    clip(-dy, y0 - rect[2])
    clip(dy, rect[4] - y0)
    if not inside or lower >= upper then return nil end
    return lower, upper
end

local function outsideRect(pieces, rect)
    local result = {}
    for _, piece in ipairs(pieces) do
        local lower, upper = clipInterval(piece, rect)
        local x0, y0, x1, y1 = piece[1], piece[2], piece[3], piece[4]
        local dx, dy = x1 - x0, y1 - y0
        if not lower then
            result[#result + 1] = piece
        else
            if lower > 0.001 then result[#result + 1] = { x0, y0, x0 + dx * lower, y0 + dy * lower } end
            if upper < 0.999 then result[#result + 1] = { x0 + dx * upper, y0 + dy * upper, x1, y1 } end
        end
    end
    return result
end

local function insidePieces(piece, rects)
    local result = {}
    for _, rect in ipairs(rects) do
        local lower, upper = clipInterval(piece, rect)
        if lower then
            local x0, y0 = piece[1], piece[2]
            local dx, dy = piece[3] - x0, piece[4] - y0
            result[#result + 1] = { x0 + dx * lower, y0 + dy * lower, x0 + dx * upper, y0 + dy * upper }
        end
    end
    return result
end

local function placeEffect(effect, piece, width, height, factor)
    if not piece then
        effect:stop()
        return
    end
    local from = sm.vec3.new(piece[1] / factor, 0, height / factor - piece[2] / factor)
    local to = sm.vec3.new(piece[3] / factor, 0, height / factor - piece[4] / factor)
    local delta = from - to
    if delta:length() <= 0.0001 then
        effect:stop()
        return
    end
    effect:setRotation(sm.vec3.getRotation(sm.vec3.new(0, 0, 1), delta))
    effect:setScale(sm.vec3.new(AXIS_THICKNESS, 0.1, delta:length()))
    effect:setPosition(from - delta * 0.5)
    if not effect:isPlaying() then effect:start() end
end

function AioBlockEditor.cl_updateAxes(self, target, kind)
    if not target then
        self:cl_closeOverlay()
        return
    end
    if not self.axisEffects then
        self.axisEffects = {}
        for name, colour in pairs(AXIS_COLOURS) do
            self.axisEffects[name] = { bright = {}, dim = {} }
            for i = 1, AXIS_PIECES do
                local effect = sm.effect.createEffect2D("ShapeRenderable")
                effect:setParameter("uuid", AXIS_BLOCK)
                effect:setParameter("color", colour)
                self.axisEffects[name].bright[i] = effect
            end
            for i = 1, 3 do
                local effect = sm.effect.createEffect2D("ShapeRenderable")
                effect:setParameter("uuid", AXIS_BLOCK)
                effect:setParameter("color", AXIS_DIM[name])
                self.axisEffects[name].dim[i] = effect
            end
        end
    end
    pcall(function()
        local width, height = sm.gui.getScreenSize()
        local factor = width / 16
        local camera, forward = sm.camera.getPosition(), sm.camera.getDirection()
        local origin, rotation
        if kind == "joint" then
            origin, rotation = jointFrame(target)
        else
            rotation = target.body.worldRotation
            origin = shapeCentre(target)
        end
        local rects = self:cl_guiRects(width, height)
        for name, unit in pairs(AXIS_UNITS) do
            local pools = self.axisEffects[name]
            local tip = origin + rotation * (unit * AXIS_LENGTH)
            local bright, dim = {}, {}
            if forward:dot(camera - origin) < 0 and forward:dot(camera - tip) < 0 then
                local x0, y0 = sm.render.getScreenCoordinatesFromWorldPosition(origin, width, height)
                local x1, y1 = sm.render.getScreenCoordinatesFromWorldPosition(tip, width, height)
                local whole = { x0, y0, x1, y1 }
                bright = { whole }
                for _, rect in ipairs(rects) do bright = outsideRect(bright, rect) end
                dim = insidePieces(whole, rects)
            end
            for i, effect in ipairs(pools.bright) do placeEffect(effect, bright[i], width, height, factor) end
            for i, effect in ipairs(pools.dim) do placeEffect(effect, dim[i], width, height, factor) end
        end
    end)
end

function AioBlockEditor.cl_panels(self)
    local alive = self.selected and sm.exists(self.selected)
    local movable = self.selectedHasPos or self.selectedHasJointPos
    self.widgets.MovePanel.x = alive and movable and self.panelHome.MovePanel.x or -10000
    self.widgets.MovePanel.y = self.panelHome.MovePanel.y
    self.widgets.SizePanel.x = alive and self.selectedKind == "shape" and self.selectedHasBounds and self.panelHome.SizePanel.x or -10000
    self.widgets.SizePanel.y = self.panelHome.SizePanel.y
end

function AioBlockEditor.cl_openEditor(self, text, target, kind)
    if not self.tool:isLocal() then return end
    self.selected = target or self.selected
    self.selectedKind = kind or self.selectedKind
    self.jsonText = text
    local parsed, value = pcall(sm.json.parseJsonString, text)
    local caption = parsed and type(value) == "table" and highlightJson(value) or text
    local valid = parsed and type(value) == "table"
    self.selectedHasPos = valid and type(value.pos) == "table"
    self.selectedHasBounds = valid and type(value.bounds) == "table"
    self.selectedHasJointPos = valid and type(value.posA) == "table" and type(value.posB) == "table"
    if not self.editorOpen then
        self:cl_animate("useIdle")
        if not self.menu then
            self.menu, self.widgets = loadWidgets(GUI_PATH)
            self.panelHome = {}
            for _, entry in pairs(DRAG_PANELS) do
                local panel, key = entry[1], entry[2]
                local saved = AioWindows.get(key)
                if saved then
                    self.widgets[panel].x = saved.x
                    self.widgets[panel].y = saved.y
                end
                self.panelHome[panel] = { x = self.widgets[panel].x, y = self.widgets[panel].y }
            end
        end
        self.widgets.Json.Caption = ""
        self.widgets.Status.Caption = ""
        self:cl_panels()
        self.gui = sm.jsonGui.createGui({ isInteractive = true, needsCursor = true, hidesHotbar = false })
        self.gui:render(self.menu)
        self.editorOpen = true
        self.closeKeyHeld = true
        self.closeDeadline = nil
        self.lastEdit = nil
    end
    self:cl_panels()
    self.widgets.Json.Caption = caption
    self.gui:render(self.menu)
end

function AioBlockEditor.cl_closeEditor(self)
    if self.editorOpen and self.equipped then self:cl_animate("useEnd") end
    if self.gui then
        self.gui:close()
        self.gui = nil
    end
    self.editorOpen = false
    self.selected = nil
    self.selectedKind = nil
end

function AioBlockEditor.cl_windowPress(self, name, x, y)
    local target = DRAG_PANELS[name]
    if not target then return end
    self.dragPanel = target
    AioWindows.press(self, self.gui, "Editor", "EditorEdge", self.menu.width, self.widgets[target[1]], x, y)
end

function AioBlockEditor.cl_windowDrag(self, name, x, y)
    if self.dragPanel and AioWindows.drag(self, self.widgets[self.dragPanel[1]], x, y) then self.dragDirty = true end
end

function AioBlockEditor.cl_windowRelease(self)
    local target = self.dragPanel
    if not target then return end
    local widget = self.widgets[target[1]]
    AioWindows.release(self, widget, target[2])
    self.panelHome[target[1]] = { x = widget.x, y = widget.y }
    self.dragPanel = nil
end

function AioBlockEditor.cl_jsonEdit(self, name, text)
    self.lastEdit = sm.game.getCurrentTick()
    self.jsonText = stripColours(text)
    if self.widgets then self.widgets.Json.Caption = text end
end

function AioBlockEditor.cl_selectionValid(self)
    if not self.selected or not sm.exists(self.selected) then
        self:cl_status("The selected target no longer exists")
        return false
    end
    return true
end

function AioBlockEditor.cl_apply(self)
    if not self:cl_selectionValid() then return end
    self.network:sendToServer("sv_apply", { kind = self.selectedKind, target = self.selected, text = self.jsonText })
end

function AioBlockEditor.cl_axisButton(self, name, prefix, mode)
    if not self:cl_selectionValid() then return end
    local axis = name:match("^" .. prefix .. "(%u)")
    self.network:sendToServer("sv_transform", { kind = self.selectedKind, target = self.selected, mode = mode, axis = axis:lower(), delta = name:match("Pos$") and 1 or -1 })
end

function AioBlockEditor.cl_move(self, name)
    self:cl_axisButton(name, "Move", "move")
end

function AioBlockEditor.cl_size(self, name)
    self:cl_axisButton(name, "Size", "size")
end

function AioBlockEditor.cl_status(self, text)
    if self.editorOpen and self.gui then
        self.widgets.Status.Caption = text
        self.gui:render(self.menu)
    else
        sm.gui.displayAlertText(text, 3)
    end
end

function AioBlockEditor.cl_showJson(self, data)
    self:cl_openEditor(data.text, data.target, data.kind)
end

function AioBlockEditor.cl_applied(self)
    self:cl_closeEditor()
    sm.gui.displayAlertText("Shape updated", 2)
end

function AioBlockEditor.sv_blueprint(self, body)
    local ok, blueprint = pcall(function() return sm.json.parseJsonString(sm.creation.exportToString(body, true, false)) end)
    if ok and type(blueprint) == "table" then return blueprint end
    return nil
end

function AioBlockEditor.sv_describe(self, kind, target)
    local blueprint = self:sv_blueprint(kind == "joint" and target:getShapeA().body or target.body)
    if not blueprint then return nil end
    if kind == "joint" then
        local index = locateJoint(target, blueprint)
        return index and prettyJson(blueprint.joints[index]) or nil
    end
    local bodyIndex, childIndex = locateChild(target, blueprint)
    return bodyIndex and prettyJson(blueprint.bodies[bodyIndex].childs[childIndex]) or nil
end

function AioBlockEditor.sv_select(self, data, player)
    if type(data) ~= "table" or self.tool:getOwner() ~= player or not data.target or not sm.exists(data.target) then return end
    if data.kind ~= "shape" and data.kind ~= "joint" then return end
    local text = self:sv_describe(data.kind, data.target)
    if not text then
        self.network:sendToClient(player, "cl_status", "Could not read this from its blueprint")
        return
    end
    self.network:sendToClient(player, "cl_showJson", { text = text, target = data.target, kind = data.kind })
end

function AioBlockEditor.sv_findShape(self, created, child)
    return self:sv_matchShape(created, child)
end

function AioBlockEditor.sv_rebuild(self, player, kind, target, mutate, custom)
    local body = kind == "joint" and target:getShapeA().body or target.body
    local original = sm.creation.exportToString(body, true, false)
    local blueprint = sm.json.parseJsonString(original)
    local bodyIndex, childIndex, jointIndex
    if kind == "joint" then
        jointIndex = locateJoint(target, blueprint)
    else
        bodyIndex, childIndex = locateChild(target, blueprint)
    end
    if not jointIndex and not bodyIndex then
        self.network:sendToClient(player, "cl_status", "Could not find this in the blueprint")
        return
    end
    local current = jointIndex and blueprint.joints[jointIndex] or blueprint.bodies[bodyIndex].childs[childIndex]
    local changed, problem
    if custom then
        local done
        done, problem = custom(blueprint, jointIndex)
        changed = done and blueprint.joints[jointIndex] or nil
    else
        changed, problem = mutate(current)
    end
    if not changed then
        self.network:sendToClient(player, "cl_status", problem or "Invalid change")
        return
    end
    if not custom then
        if jointIndex then blueprint.joints[jointIndex] = changed else blueprint.bodies[bodyIndex].childs[childIndex] = changed end
    end
    local updated = sm.json.writeJsonString(blueprint)
    local world = body:getWorld()
    local known = {}
    for _, member in ipairs(sm.body.getAllBodies(world)) do known[member.id] = true end
    local creationBodies = body:getCreationBodies()
    local expectedBodies = #creationBodies
    for _, member in ipairs(creationBodies) do
        for _, piece in ipairs(member:getShapes()) do piece:destroyShape(0) end
    end
    local imported, created = pcall(sm.creation.importFromString, world, updated, sm.vec3.zero(), sm.quat.identity(), true)
    if not imported then
        sm.creation.importFromString(world, original, sm.vec3.zero(), sm.quat.identity(), true)
        self.network:sendToClient(player, "cl_status", "The game rejected the edit; the original was restored")
        return
    end
    local found = kind == "shape" and self:sv_findShape(created, changed) or nil
    self.pending = self.pending or {}
    self.pending[#self.pending + 1] = { at = sm.game.getCurrentTick() + 8, known = known, expected = expectedBodies, original = original, world = world, player = player, kind = kind, child = changed, notified = found ~= nil }
    if found then
        self.network:sendToClient(player, "cl_showJson", { text = self:sv_describe("shape", found) or prettyJson(changed), target = found, kind = "shape" })
    end
end

function AioBlockEditor.sv_recolourBlock(self, player, shape, previous, changed)
    local body = shape.body
    if #body:getShapes() < 2 or type(body.createBlock) ~= "function" or type(shape.destroyBlock) ~= "function" then return false end
    if type(previous.pos) ~= "table" or type(previous.bounds) ~= "table" then return false end
    if type(previous.joints) == "table" and #previous.joints > 0 then return false end
    local low = sm.vec3.new(previous.pos.x, previous.pos.y, previous.pos.z)
    local size = sm.vec3.new(previous.bounds.x, previous.bounds.y, previous.bounds.z)
    if size.x * size.y * size.z > 4096 then return false end
    local uuid = shape.uuid
    pcall(function() shape:destroyBlock(low, size, 0) end)
    local ok, made = pcall(function() return body:createBlock(uuid, size, low, true) end)
    if not ok or not made then
        pcall(function()
            local restored = body:createBlock(uuid, size, low, true)
            if restored and type(previous.color) == "string" then restored:setColor(sm.color.new(previous.color .. "ff")) end
        end)
        self.network:sendToClient(player, "cl_status", "The colour could not be changed")
        return true
    end
    made:setColor(sm.color.new(changed.color .. "ff"))
    self:sv_reselect(player, body, changed)
    return true
end

function AioBlockEditor.sv_colourOnly(self, player, kind, target, edited)
    local blueprint = self:sv_blueprint(kind == "joint" and target:getShapeA().body or target.body)
    if not blueprint or type(edited.color) ~= "string" or not edited.color:match("^%x%x%x%x%x%x$") then return false end
    local previous
    if kind == "joint" then
        local index = locateJoint(target, blueprint)
        previous = index and blueprint.joints[index]
    else
        local bodyIndex, childIndex = locateChild(target, blueprint)
        previous = bodyIndex and blueprint.bodies[bodyIndex].childs[childIndex]
    end
    if not previous then return false end
    local recolour = previous.color ~= edited.color
    local block = kind == "shape" and target.isBlock
    if recolour and not block then target:setColor(sm.color.new(edited.color .. "ff")) end
    local keys = {}
    for key in pairs(previous) do keys[key] = true end
    for key in pairs(edited) do keys[key] = true end
    for key in pairs(keys) do
        if key ~= "color" and prettyJson(previous[key]) ~= prettyJson(edited[key]) then return false end
    end
    if recolour and block then
        if self:sv_recolourBlock(player, target, previous, edited) then return true end
        target:setColor(sm.color.new(edited.color .. "ff"))
        return false
    end
    self.network:sendToClient(player, "cl_showJson", { text = self:sv_describe(kind, target) or prettyJson(edited), target = target, kind = kind })
    return true
end

function AioBlockEditor.sv_apply(self, data, player)
    if type(data) ~= "table" or self.tool:getOwner() ~= player or not data.target or not sm.exists(data.target) then return end
    if data.kind ~= "shape" and data.kind ~= "joint" then return end
    local ok, edited = pcall(sm.json.parseJsonString, data.text or "")
    if not ok or type(edited) ~= "table" then
        self.network:sendToClient(player, "cl_status", "The JSON is not valid")
        return
    end
    if self:sv_colourOnly(player, data.kind, data.target, edited) then return end
    if data.kind == "shape" then
        local blueprint = self:sv_blueprint(data.target.body)
        local bodyIndex, childIndex
        if blueprint then bodyIndex, childIndex = locateChild(data.target, blueprint) end
        if bodyIndex then
            local previous = blueprint.bodies[bodyIndex].childs[childIndex]
            local plain = true
            local keys = {}
            for key in pairs(previous) do keys[key] = true end
            for key in pairs(edited) do keys[key] = true end
            for key in pairs(keys) do
                local simple = key == "pos" or key == "bounds" or key == "xaxis" or key == "zaxis" or key == "color"
                if not simple and prettyJson(previous[key]) ~= prettyJson(edited[key]) then plain = false end
            end
            if plain and type(edited.pos) == "table" and (not data.target.isBlock or type(edited.bounds) == "table") and self:sv_placeInPlace(player, data.target, previous, edited) then return end
        end
    end
    self:sv_rebuild(player, data.kind, data.target, function() return edited end)
end

local function gridVector(table_)
    return sm.vec3.new(table_.x, table_.y, table_.z)
end

local function removedSlabs(oldLow, oldHigh, newLow, newHigh)
    local slabs = {}
    local low, high = { oldLow.x, oldLow.y, oldLow.z }, { oldHigh.x, oldHigh.y, oldHigh.z }
    local keepLow, keepHigh = { newLow.x, newLow.y, newLow.z }, { newHigh.x, newHigh.y, newHigh.z }
    for axis = 1, 3 do
        if keepLow[axis] > low[axis] then
            local slab = { low = { low[1], low[2], low[3] }, high = { high[1], high[2], high[3] } }
            slab.high[axis] = math.min(keepLow[axis], high[axis])
            slabs[#slabs + 1] = slab
        end
        if keepHigh[axis] < high[axis] then
            local slab = { low = { low[1], low[2], low[3] }, high = { high[1], high[2], high[3] } }
            slab.low[axis] = math.max(keepHigh[axis], low[axis])
            slabs[#slabs + 1] = slab
        end
        low[axis] = math.max(low[axis], keepLow[axis])
        high[axis] = math.min(high[axis], keepHigh[axis])
        if high[axis] <= low[axis] then break end
    end
    return slabs
end

local function shapeContains(shape, cell)
    local p = shape:getLocalPosition()
    local ok, size = pcall(function() return shape:getBoundingBox() * 4 end)
    if not ok then size = sm.vec3.new(1, 1, 1) end
    return cell.x >= p.x - 0.5 and cell.y >= p.y - 0.5 and cell.z >= p.z - 0.5
        and cell.x < p.x + size.x - 0.5 and cell.y < p.y + size.y - 0.5 and cell.z < p.z + size.z - 0.5
end

function AioBlockEditor.sv_matchShape(self, bodies, child)
    if type(bodies) ~= "table" or type(child.pos) ~= "table" then return nil end
    local cell = sm.vec3.new(child.pos.x, child.pos.y, child.pos.z)
    local containing
    for _, body in ipairs(bodies) do
        for _, candidate in ipairs(body:getShapes()) do
            if tostring(candidate.uuid) == child.shapeId then
                local p = candidate:getLocalPosition()
                if roundedEqual(p.x, child.pos.x) and roundedEqual(p.y, child.pos.y) and roundedEqual(p.z, child.pos.z) then return candidate end
                if shapeContains(candidate, cell) then containing = containing or candidate end
            end
        end
    end
    return containing
end

function AioBlockEditor.sv_findJoint(self, bodies, entry)
    if type(entry) ~= "table" or type(entry.posA) ~= "table" or type(entry.posB) ~= "table" then return nil end
    local function same(cell, position)
        return roundedEqual(cell.x, position.x) and roundedEqual(cell.y, position.y) and roundedEqual(cell.z, position.z)
    end
    local candidates, seen = {}, {}
    local function collect(joints)
        for _, joint in ipairs(joints or {}) do
            local ok, key = pcall(function() return joint.id end)
            key = ok and key or tostring(joint)
            if not seen[key] and tostring(joint.uuid) == entry.shapeId then
                seen[key] = true
                candidates[#candidates + 1] = joint
            end
        end
    end
    for _, body in ipairs(bodies) do
        pcall(function() collect(body:getJoints()) end)
        for _, shape in ipairs(body:getShapes()) do
            pcall(function() collect(shape:getJoints()) end)
        end
    end
    for _, joint in ipairs(candidates) do
        local ok, position = pcall(function() return joint:getLocalPosition() end)
        if ok and position and (same(entry.posA, position) or same(entry.posB, position)) then return joint end
    end
    return candidates[1]
end

function AioBlockEditor.sv_reselect(self, player, body, child, preferred)
    self.reselects = self.reselects or {}
    self.reselects[#self.reselects + 1] = { at = sm.game.getCurrentTick() + 3, body = body, child = child, player = player, preferred = preferred }
end

function AioBlockEditor.sv_checkReselects(self)
    local tick = sm.game.getCurrentTick()
    local remaining = {}
    for _, job in ipairs(self.reselects) do
        if tick < job.at then
            remaining[#remaining + 1] = job
        else
            local found, text
            if sm.exists(job.body) then
                local candidates = {}
                if job.preferred and sm.exists(job.preferred) then candidates[1] = job.preferred end
                local exact = self:sv_matchShape({ job.body }, job.child)
                if exact then candidates[#candidates + 1] = exact end
                for _, member in ipairs(job.body:getShapes()) do
                    if tostring(member.uuid) == job.child.shapeId then candidates[#candidates + 1] = member end
                end
                for _, candidate in ipairs(candidates) do
                    text = self:sv_describe("shape", candidate)
                    if text then
                        found = candidate
                        break
                    end
                end
            end
            if found then
                self.network:sendToClient(job.player, "cl_showJson", { text = text, target = found, kind = "shape" })
            else
                self.network:sendToClient(job.player, "cl_applied")
            end
        end
    end
    self.reselects = remaining
end

function AioBlockEditor.sv_blockInPlace(self, player, shape, previous, changed)
    local body = shape.body
    if type(body.createBlock) ~= "function" or type(shape.destroyBlock) ~= "function" then return false end
    if type(previous.pos) ~= "table" or type(previous.bounds) ~= "table" or type(changed.pos) ~= "table" or type(changed.bounds) ~= "table" then return false end
    if type(previous.joints) == "table" and #previous.joints > 0 then return false end
    local oldLow, oldSize = gridVector(previous.pos), gridVector(previous.bounds)
    local newLow, newSize = gridVector(changed.pos), gridVector(changed.bounds)
    if newSize.x < 1 or newSize.y < 1 or newSize.z < 1 then return false end
    if oldSize.x * oldSize.y * oldSize.z > 4096 or newSize.x * newSize.y * newSize.z > 4096 then return false end
    local preferred
    local oldHigh, newHigh = oldLow + oldSize, newLow + newSize
    if #removedSlabs(newLow, newHigh, oldLow, oldHigh) == 0 and #removedSlabs(oldLow, oldHigh, newLow, newHigh) == 0 then return false end
    for _, slab in ipairs(removedSlabs(newLow, newHigh, oldLow, oldHigh)) do
        local low = sm.vec3.new(slab.low[1], slab.low[2], slab.low[3])
        local size = sm.vec3.new(slab.high[1] - slab.low[1], slab.high[2] - slab.low[2], slab.high[3] - slab.low[3])
        local ok, made = pcall(function() return body:createBlock(shape.uuid, size, low, true) end)
        if not ok or not made then
            self.network:sendToClient(player, "cl_status", "That change does not fit")
            return true
        end
        preferred = preferred or made
        if type(changed.color) == "string" and changed.color:match("^%x%x%x%x%x%x$") then pcall(function() made:setColor(sm.color.new(changed.color .. "ff")) end) end
    end
    for _, slab in ipairs(removedSlabs(oldLow, oldHigh, newLow, newHigh)) do
        local low = sm.vec3.new(slab.low[1], slab.low[2], slab.low[3])
        local size = sm.vec3.new(slab.high[1] - slab.low[1], slab.high[2] - slab.low[2], slab.high[3] - slab.low[3])
        pcall(function() shape:destroyBlock(low, size, 0) end)
    end
    self:sv_reselect(player, body, changed, preferred or shape)
    return true
end

function AioBlockEditor.sv_placeInPlace(self, player, shape, previous, changed)
    if shape.isBlock then return self:sv_blockInPlace(player, shape, previous, changed) end
    if previous.bounds or changed.bounds then return false end
    local body = shape.body
    if type(body.createPart) ~= "function" or type(changed.pos) ~= "table" then return false end
    if type(previous.joints) == "table" and #previous.joints > 0 then return false end
    if changed.bounds and prettyJson(changed.bounds) ~= prettyJson(previous.bounds) then return false end
    local ok, made = pcall(function()
        return body:createPart(shape.uuid, gridVector(changed.pos), axisVector(changed.zaxis), axisVector(changed.xaxis), true)
    end)
    if not ok or not made then
        self.network:sendToClient(player, "cl_status", "That change does not fit")
        return true
    end
    if type(changed.color) == "string" and changed.color:match("^%x%x%x%x%x%x$") then pcall(function() made:setColor(sm.color.new(changed.color .. "ff")) end) end
    shape:destroyShape(0)
    self.network:sendToClient(player, "cl_showJson", { text = self:sv_describe("shape", made) or prettyJson(changed), target = made, kind = "shape" })
    return true
end

local function bodyOfChild(blueprint, child)
    if type(child) ~= "number" or child < 0 then return nil end
    local count = 0
    for index, body in ipairs(blueprint.bodies) do
        local size = #body.childs
        if child < count + size then return index end
        count = count + size
    end
    return nil
end

function AioBlockEditor.sv_moveJoint(self, player, joint, axis, delta)
    local shapeA, shapeB = joint:getShapeA(), joint:getShapeB()
    local bodyA, bodyB = shapeA.body, shapeB and shapeB.body
    local function plain(entry)
        if type(entry.posA) ~= "table" or type(entry.posB) ~= "table" then return nil, "This joint has no position" end
        local copy = sm.json.parseJsonString(sm.json.writeJsonString(entry))
        copy.posA[axis] = copy.posA[axis] + delta
        copy.posB[axis] = copy.posB[axis] + delta
        return copy
    end
    if not bodyB or bodyA == bodyB then
        self:sv_rebuild(player, "joint", joint, plain)
        return
    end
    self:sv_rebuild(player, "joint", joint, nil, function(blueprint, jointIndex)
        local entry = blueprint.joints[jointIndex]
        local baseIndex = bodyOfChild(blueprint, entry.childA)
        local attachIndex = bodyOfChild(blueprint, entry.childB)
        if not baseIndex or not attachIndex or baseIndex == attachIndex then
            local copy = plain(entry)
            if not copy then return false, "This joint has no position" end
            blueprint.joints[jointIndex] = copy
            return true
        end
        local world = bodyA.worldRotation * (AXIS_UNITS[axis] * delta * 0.25)
        local local_ = sm.quat.inverse(bodyB.worldRotation) * world * 4
        local step = { x = math.floor(local_.x + 0.5), y = math.floor(local_.y + 0.5), z = math.floor(local_.z + 0.5) }
        local function shift(cell, x, y, z)
            cell.x = cell.x + x
            cell.y = cell.y + y
            cell.z = cell.z + z
        end
        for _, child in ipairs(blueprint.bodies[attachIndex].childs) do
            if type(child.pos) == "table" then shift(child.pos, step.x, step.y, step.z) end
        end
        for index, other in ipairs(blueprint.joints) do
            if bodyOfChild(blueprint, other.childA) == attachIndex and type(other.posA) == "table" then shift(other.posA, step.x, step.y, step.z) end
            if bodyOfChild(blueprint, other.childB) == attachIndex and type(other.posB) == "table" then shift(other.posB, step.x, step.y, step.z) end
            if index == jointIndex and type(other.posA) == "table" then
                shift(other.posA, axis == "x" and delta or 0, axis == "y" and delta or 0, axis == "z" and delta or 0)
            end
        end
        return true
    end)
end

function AioBlockEditor.sv_transform(self, data, player)
    if type(data) ~= "table" or self.tool:getOwner() ~= player or not data.target or not sm.exists(data.target) then return end
    if not AXIS_UNITS[data.axis] or (data.delta ~= 1 and data.delta ~= -1) or (data.mode ~= "move" and data.mode ~= "size") then return end
    if data.kind == "joint" then
        if data.mode ~= "move" then return end
        self:sv_moveJoint(player, data.target, data.axis, data.delta)
        return
    end
    if data.kind ~= "shape" then return end
    local shape = data.target
    local blueprint = self:sv_blueprint(shape.body)
    local bodyIndex, childIndex
    if blueprint then bodyIndex, childIndex = locateChild(shape, blueprint) end
    if not bodyIndex then
        self.network:sendToClient(player, "cl_status", "Could not find this shape in the blueprint")
        return
    end
    local previous = blueprint.bodies[bodyIndex].childs[childIndex]
    local function modified(child)
        local copy = sm.json.parseJsonString(sm.json.writeJsonString(child))
        local field = data.mode == "move" and copy.pos or copy.bounds
        if type(field) ~= "table" then return nil, data.mode == "size" and "This shape has no size" or "This shape has no position" end
        field[data.axis] = field[data.axis] + data.delta
        if data.mode == "size" and field[data.axis] < 0 then return nil, "The size cannot go below 0" end
        return copy
    end
    local changed, problem = modified(previous)
    if not changed then
        self.network:sendToClient(player, "cl_status", problem)
        return
    end
    if self:sv_placeInPlace(player, shape, previous, changed) then return end
    self:sv_rebuild(player, "shape", shape, modified)
end

function AioBlockEditor.cl_flyScroll(self)
    if not self.fly or not sm.aioScroll then return end
    local steps = sm.aioScroll(true)
    if steps == 0 then return end
    local level = math.max(1, math.min(#FLY_LEVELS, self.flyLevel + steps))
    if level == self.flyLevel then return end
    self.flyLevel = level
    sm.gui.displayAlertText("Fly Speed: " .. FLY_LEVELS[level] .. "x", 1)
end

function AioBlockEditor.cl_applyFlySpeed(self, on)
    local player = sm.localPlayer.getPlayer()
    local character = player and player.character
    if not character or not sm.exists(character) then return end
    local speed = 1
    if on then
        speed = FLY_BASE * FLY_LEVELS[self.flyLevel]
        if character:isSprinting() then speed = speed / FLY_SPRINT_RATIO end
    end
    character.clientPublicData = character.clientPublicData or {}
    character.clientPublicData.waterMovementSpeedFraction = speed
    character.movementSpeedFraction = speed
end

function AioBlockEditor.client_onReload(self)
    if not self.tool:isLocal() then return true end
    self.fly = not self.fly
    sm.gui.displayAlertText("Fly Mode: " .. (self.fly and "On" or "Off"), 2)
    self.network:sendToServer("sv_fly", self.fly)
    if not self.fly then self:cl_applyFlySpeed(false) end
    return true
end

function AioBlockEditor.sv_applyFly(self, on)
    local owner = self.tool:getOwner()
    local character = owner and owner.character
    if not character or not sm.exists(character) then return end
    if not on then
        character:setSwimming(false)
        character:setDiving(false)
        return
    end
    if not character:isSwimming() then character:setSwimming(true) end
    if character:isDiving() then character:setDiving(false) end
    local direction, velocity = character.direction, character.velocity
    local horizontal = math.sqrt(velocity.x * velocity.x + velocity.y * velocity.y)
    local planar = math.max(0.3, math.sqrt(direction.x * direction.x + direction.y * direction.y))
    if direction.z > 0.1 and horizontal > 0.3 then
        local gain = horizontal * direction.z / planar - velocity.z
        if gain > 0 then sm.physics.applyImpulse(character, sm.vec3.new(0, 0, character.mass * gain), true) end
    end
end

function AioBlockEditor.sv_fly(self, on, player)
    if self.tool:getOwner() ~= player then return end
    self.flying = on and true or false
    AioFlyState[player.id] = self.flying
    self:sv_applyFly(self.flying)
end

function AioBlockEditor.sv_checkPending(self)
    local tick = sm.game.getCurrentTick()
    local remaining = {}
    for _, job in ipairs(self.pending) do
        if tick < job.at then
            remaining[#remaining + 1] = job
        else
            local fresh = {}
            for _, member in ipairs(sm.body.getAllBodies(job.world)) do
                if not job.known[member.id] then fresh[#fresh + 1] = member end
            end
            if #fresh == 0 then
                sm.creation.importFromString(job.world, job.original, sm.vec3.zero(), sm.quat.identity(), true)
                self.network:sendToClient(job.player, "cl_status", "The game rejected that change; the creation was restored")
            elseif not job.notified then
                local found
                if job.kind == "shape" then found = self:sv_findShape(fresh, job.child) else found = self:sv_findJoint(fresh, job.child) end
                local text = found and (self:sv_describe(job.kind, found) or prettyJson(job.child))
                if found then
                    self.network:sendToClient(job.player, "cl_showJson", { text = text, target = found, kind = job.kind })
                else
                    self.network:sendToClient(job.player, "cl_applied")
                end
            end
        end
    end
    self.pending = remaining
end

function AioBlockEditor.server_onFixedUpdate(self, dt)
    if self.reselects and #self.reselects > 0 then self:sv_checkReselects() end
    if self.pending and #self.pending > 0 then self:sv_checkPending() end
    if self.flying then self:sv_applyFly(true) end
end

local CLOSE_KEYS = { "PreviousCreateRotation", "NextCreateRotation", "Inventory" }

local function guiActive()
    for _, container in ipairs({ sm.gui, sm.game, sm.localPlayer }) do
        local check = container.hasActiveGui
        if type(check) == "function" then
            local ok, value = pcall(check)
            if ok then return value and true or false end
        end
    end
    return false
end

function AioBlockEditor.cl_enterConnect(self)
    if not self.tool:isLocal() or not sm.aioCurrentSlot or not sm.aioConnectEnter then return end
    sm.aioConnectEnter(sm.aioCurrentSlot())
end

function AioBlockEditor.cl_localUpdate(self)
    if self.dragDirty and self.gui then
        self.dragDirty = false
        self.gui:render(self.menu)
    end
    if self.editorOpen and sm.aioBlockKeys then sm.aioBlockKeys(true) end
    if self.fly then self:cl_applyFlySpeed(true) end
    if self.editorOpen and sm.aioBindingDown and AioWindows.closeRequested(self, CLOSE_KEYS) then self:cl_closeEditor() end
    if self.equipped or self.editorOpen then
        local target, kind = self.selected, self.selectedKind
        if target and not sm.exists(target) then target, kind = nil, nil end
        if not target then target, kind = self.hover, self.hoverKind end
        local covered = not self.editorOpen and guiActive()
        if covered then target, kind = nil, nil end
        if self.selected or covered then
            self:cl_updateHighlight(nil)
        else
            self:cl_updateHighlight(self.hover, self.hoverKind)
        end
        self:cl_updateAxes(target, kind)
    end
end

function AioBlockEditor.client_onUpdate(self, dt)
    if self.tpAnimations then updateTpAnimations(self.tpAnimations, self.equipped, dt) end
    if self.fpAnimations and self.tool:isLocal() then updateFpAnimations(self.fpAnimations, self.equipped, dt) end
    if self.tool:isLocal() and not pcall(self.cl_localUpdate, self) then
        self.editorOpen = false
        self.gui = nil
        self.axisEffects = nil
        self.selected = nil
    end
end

function AioBlockEditor.client_onEquippedUpdate(self, primary, secondary)
    self:cl_flyScroll()
    local hit, result = sm.localPlayer.getRaycast(30)
    local target, kind
    if hit and result.type == "body" then
        target, kind = result:getShape(), "shape"
    elseif hit and result.type == "joint" then
        target, kind = result:getJoint(), "joint"
    end
    if target and not sm.exists(target) then target, kind = nil, nil end
    self.hover, self.hoverKind = target, kind
    if self.editorOpen then return true, true end
    if sm.aioBlockKeys then sm.aioBlockKeys(false) end
    local use = sm.aioBindingDown and sm.aioBindingDown("Use")
    if use and not self.useHeld then
        self.useHeld = true
        self:cl_enterConnect()
        return true, true
    end
    self.useHeld = use
    pcall(function()
        sm.gui.setInteractionText("", sm.gui.getKeyBinding("Create", true), "Edit JSON", sm.gui.getKeyBinding("Use", true), "Connect tool", sm.gui.getKeyBinding("Reload", true), "Fly", sm.gui.getKeyBinding("Sprint", true) .. " + Scroll", "Fly speed")
    end)
    self:cl_sprintAnimation()
    if primary == 1 and target then
        self.network:sendToServer("sv_select", { kind = kind, target = target })
    end
    return true, true
end
