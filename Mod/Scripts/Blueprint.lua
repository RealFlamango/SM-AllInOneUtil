local function sortedKeys(table_)
    local keys = {}
    for key in pairs(table_) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

local function isArray(table_)
    local count = 0
    for _ in pairs(table_) do count = count + 1 end
    return count > 0 and #table_ == count
end

local function prettyJson(value, depth)
    depth = depth or 0
    local kind = type(value)
    if kind == "table" then
        if next(value) == nil then return "{}" end
        local pad, inner = string.rep("  ", depth), string.rep("  ", depth + 1)
        local parts = {}
        if isArray(value) then
            for _, item in ipairs(value) do parts[#parts + 1] = inner .. prettyJson(item, depth + 1) end
            return "[\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "]"
        end
        for _, key in ipairs(sortedKeys(value)) do
            parts[#parts + 1] = inner .. '"' .. tostring(key) .. '": ' .. prettyJson(value[key], depth + 1)
        end
        return "{\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "}"
    elseif kind == "string" then
        return '"' .. value:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n") .. '"'
    elseif kind == "number" then
        return string.format("%.10g", value)
    end
    return tostring(value)
end

local COLOURS = {
    text = "#dde6ff", key = "#9fb4ff", string = "#9bd87d", number = "#f0b060", other = "#d890e0",
    x = "#ff5a5a", y = "#5ae05a", z = "#6e8cff"
}

local function escapeText(text)
    return (text:gsub("#", "##"))
end

local function highlightJson(value, depth)
    depth = depth or 0
    local kind = type(value)
    if kind == "table" then
        if next(value) == nil then return COLOURS.text .. "{}" end
        local pad, inner = string.rep("  ", depth), string.rep("  ", depth + 1)
        local parts = {}
        if isArray(value) then
            for _, item in ipairs(value) do parts[#parts + 1] = inner .. highlightJson(item, depth + 1) end
            return COLOURS.text .. "[\n" .. table.concat(parts, COLOURS.text .. ",\n") .. COLOURS.text .. "\n" .. pad .. "]"
        end
        for _, key in ipairs(sortedKeys(value)) do
            local keyColour = (key == "x" or key == "y" or key == "z") and COLOURS[key] or COLOURS.key
            parts[#parts + 1] = inner .. keyColour .. '"' .. escapeText(tostring(key)) .. '"' .. COLOURS.text .. ": " .. highlightJson(value[key], depth + 1)
        end
        return COLOURS.text .. "{\n" .. table.concat(parts, COLOURS.text .. ",\n") .. COLOURS.text .. "\n" .. pad .. "}"
    elseif kind == "string" then
        local escaped = value:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\n")
        return COLOURS.string .. '"' .. escapeText(escaped) .. '"'
    elseif kind == "number" then
        return COLOURS.number .. string.format("%.10g", value)
    end
    return COLOURS.other .. tostring(value)
end

local function stripColours(text)
    local out, i = {}, 1
    while i <= #text do
        local c = text:sub(i, i)
        if c == "#" then
            if text:sub(i + 1, i + 1) == "#" then
                out[#out + 1] = "#"
                i = i + 2
            elseif text:sub(i + 1, i + 6):match("^%x%x%x%x%x%x$") then
                i = i + 7
            else
                out[#out + 1] = c
                i = i + 1
            end
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end

local function roundedEqual(a, b)
    return math.floor(a + 0.5) == math.floor(b + 0.5)
end

local function locateChild(shape, blueprint)
    local uuid = tostring(shape.uuid)
    local position = shape:getLocalPosition()
    local shapeCount = #shape.body:getShapes()
    local first
    for bodyIndex, body in ipairs(blueprint.bodies or {}) do
        for childIndex, child in ipairs(body.childs or {}) do
            local p = child.pos
            if child.shapeId == uuid and p and roundedEqual(p.x, position.x) and roundedEqual(p.y, position.y) and roundedEqual(p.z, position.z) then
                if #body.childs == shapeCount then return bodyIndex, childIndex end
                first = first or { bodyIndex, childIndex }
            end
        end
    end
    if first then return first[1], first[2] end
    return nil
end

local function locateJoint(joint, blueprint)
    local uuid = tostring(joint.uuid)
    local candidates = {}
    for index, entry in ipairs(blueprint.joints or {}) do
        if entry.shapeId == uuid then candidates[#candidates + 1] = index end
    end
    if #candidates <= 1 then return candidates[1] end
    local ok, best = pcall(function()
        local shapeA, shapeB = joint:getShapeA(), joint:getShapeB()
        local origin = shapeA.body:transformPoint((joint:getLocalPosition() + sm.vec3.new(0.5, 0.5, 0.5)) * 0.25)
        local half = sm.vec3.new(0.5, 0.5, 0.5)
        local nearest, nearestDistance
        for _, index in ipairs(candidates) do
            local entry = blueprint.joints[index]
            local distance = math.huge
            if type(entry.posA) == "table" then
                local world = shapeA.body:transformPoint((sm.vec3.new(entry.posA.x, entry.posA.y, entry.posA.z) + half) * 0.25)
                distance = math.min(distance, (world - origin):length())
            end
            if shapeB and type(entry.posB) == "table" then
                local world = shapeB.body:transformPoint((sm.vec3.new(entry.posB.x, entry.posB.y, entry.posB.z) + half) * 0.25)
                distance = math.min(distance, (world - origin):length())
            end
            if not nearestDistance or distance < nearestDistance then
                nearest, nearestDistance = index, distance
            end
        end
        return nearest
    end)
    if ok and best then return best end
    return candidates[1]
end

AioBlueprint = {
    prettyJson = prettyJson,
    highlightJson = highlightJson,
    stripColours = stripColours,
    roundedEqual = roundedEqual,
    locateChild = locateChild,
    locateJoint = locateJoint
}
