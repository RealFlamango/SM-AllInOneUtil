AioWindows = {}

local PATH = "$GAME_DATA/AllInOneUtil/Data/windows.json"
local positions

local function load()
    if positions then return positions end
    positions = {}
    local ok, data = pcall(function()
        if sm.json.fileExists(PATH) then return sm.json.open(PATH) end
    end)
    if ok and type(data) == "table" then positions = data end
    return positions
end

function AioWindows.get(name)
    local entry = load()[name]
    if type(entry) == "table" and type(entry.x) == "number" and type(entry.y) == "number" then return entry end
    return nil
end

function AioWindows.set(name, x, y)
    load()[name] = { x = x, y = y }
    pcall(sm.json.save, positions, PATH)
end

function AioWindows.restore(data)
    if type(data) ~= "table" then return end
    local current = load()
    for key, entry in pairs(data) do
        if type(entry) == "table" and type(entry.x) == "number" and type(entry.y) == "number" then current[key] = entry end
    end
end

function AioWindows.press(owner, gui, rootName, edgeName, rootWidth, widget, x, y)
    local left = gui:getWidgetAbsolutePosition(rootName)
    local right = gui:getWidgetAbsolutePosition(edgeName)
    local factor = (right - left) / math.max(rootWidth, 1)
    if factor <= 0 then factor = 1 end
    owner.windowDrag = { x = x, y = y, startX = widget.x, startY = widget.y, factor = factor }
end

function AioWindows.drag(owner, widget, x, y)
    local state = owner.windowDrag
    if not state then return false end
    widget.x = state.startX + (x - state.x) / state.factor
    widget.y = state.startY + (y - state.y) / state.factor
    return true
end

function AioWindows.release(owner, widget, key)
    if owner.windowDrag then
        AioWindows.set(key, widget.x, widget.y)
        owner.network:sendToServer("sv_window", { key = key, x = widget.x, y = widget.y })
        owner.windowDrag = nil
    end
end

function AioWindows.closeRequested(owner, actions)
    local tick = sm.game.getCurrentTick()
    if sm.aioBindingDown("Cancel") then return true end
    local held = false
    for _, action in ipairs(actions) do
        if sm.aioBindingDown(action) then held = true end
    end
    if held and not owner.closeKeyHeld then owner.closeDeadline = tick + 3 end
    owner.closeKeyHeld = held
    if owner.closeDeadline and tick >= owner.closeDeadline then
        local typed = owner.lastEdit and owner.lastEdit >= owner.closeDeadline - 3
        owner.closeDeadline = nil
        return not typed
    end
    return false
end
