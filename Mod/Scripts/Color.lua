AioColor = {}

function AioColor.clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

function AioColor.hslToRgb(h, s, l)
    local chroma = (1 - math.abs(2 * l - 1)) * s
    local sector = (h % 360) / 60
    local x = chroma * (1 - math.abs(sector % 2 - 1))
    local offset = l - chroma / 2
    local r, g, b = 0, 0, 0
    if sector < 1 then r, g, b = chroma, x, 0
    elseif sector < 2 then r, g, b = x, chroma, 0
    elseif sector < 3 then r, g, b = 0, chroma, x
    elseif sector < 4 then r, g, b = 0, x, chroma
    elseif sector < 5 then r, g, b = x, 0, chroma
    else r, g, b = chroma, 0, x end
    return r + offset, g + offset, b + offset
end

function AioColor.rgbToHsl(r, g, b, fallbackHue)
    local high, low = math.max(r, g, b), math.min(r, g, b)
    local l = (high + low) / 2
    local delta = high - low
    local denominator = 1 - math.abs(2 * l - 1)
    local h, s = fallbackHue or 0, 0
    if delta > 0.000001 and denominator > 0.000001 then
        s = delta / denominator
        if high == r then h = ((g - b) / delta) % 6
        elseif high == g then h = (b - r) / delta + 2
        else h = (r - g) / delta + 4 end
        h = h * 60
    end
    return h, s, l
end

function AioColor.rgbToHex(r, g, b)
    local function byte(v) return math.floor(AioColor.clamp(v, 0, 1) * 255 + 0.5) end
    return string.format("%02x%02x%02x", byte(r), byte(g), byte(b))
end

function AioColor.hexToRgb(hex)
    if type(hex) ~= "string" or #hex ~= 6 or not hex:match("^%x+$") then return nil end
    return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

function AioColor.hslToHex(h, s, l)
    return AioColor.rgbToHex(AioColor.hslToRgb(h, s, l))
end

function AioColor.hexToHsl(hex, fallbackHue)
    local r, g, b = AioColor.hexToRgb(hex)
    if not r then return nil end
    return AioColor.rgbToHsl(r, g, b, fallbackHue)
end

function AioColor.guiColour(r, g, b)
    return string.format("%f %f %f 1", r, g, b)
end
