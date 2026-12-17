-- Draws EDC's textures into Media/Textures as uncompressed 32-bit TGA files,
-- which every supported client loads. Run from the repo root after changing a
-- shape here:
--
--   luajit tools/make-textures.lua
--
-- Every texture is white, tinted in game (SetVertexColor), so one shape serves
-- every color. Line icons are drawn on a 24-unit grid, as in the design
-- canvas, and sampled 4x4 per pixel so edges are smooth. Adapted from
-- asgards-guild-fellowship's tools/make-textures.lua.

local OUT = "Media/Textures/"
local SAMPLES = 4

local function clamp(value)
    if value < 0 then
        return 0
    elseif value > 1 then
        return 1
    end
    return value
end

-- Writes a width x height TGA; `covered(x, y)` (pixels from the top-left)
-- says whether a sample point is inside the shape (true), or how opaque it
-- is there (0 to 1).
local function write(name, width, height, covered)
    local rows = {}
    local y
    for y = 0, height - 1 do
        local row = {}
        local x
        for x = 0, width - 1 do
            local hits = 0
            local sy, sx
            for sy = 0, SAMPLES - 1 do
                for sx = 0, SAMPLES - 1 do
                    local value = covered(x + (sx + 0.5) / SAMPLES, y + (sy + 0.5) / SAMPLES)
                    if value == true then
                        hits = hits + 1
                    elseif type(value) == "number" then
                        hits = hits + clamp(value)
                    end
                end
            end
            local alpha = math.floor(clamp(hits / (SAMPLES * SAMPLES)) * 255 + 0.5)
            row[#row + 1] = string.char(255, 255, 255, alpha)
        end
        rows[#rows + 1] = table.concat(row)
    end
    local header = string.char(
        0, 0, 2, -- no id, no color map, uncompressed true color
        0, 0, 0, 0, 0, -- color map spec
        0, 0, 0, 0, -- x and y origin
        width % 256, math.floor(width / 256),
        height % 256, math.floor(height / 256),
        32, -- bits per pixel
        8 + 32 -- 8 alpha bits, top-left origin
    )
    local temporary = OUT .. name .. ".tmp"
    local handle = assert(io.open(temporary, "wb"))
    assert(handle:write(header, table.concat(rows)))
    assert(handle:close())
    os.remove(OUT .. name)
    assert(os.rename(temporary, OUT .. name))
    print("wrote " .. OUT .. name)
end

local function segmentDistance(px, py, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local lengthSquared = dx * dx + dy * dy
    local t = 0
    if lengthSquared > 0 then
        t = clamp(((px - ax) * dx + (py - ay) * dy) / lengthSquared)
    end
    local cx, cy = ax + t * dx, ay + t * dy
    return math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
end

-- A line icon on the 24-unit grid. `shape` has:
--   lines    polylines { x1, y1, x2, y2, ... } stroked at `stroke` units
--   rings    { cx, cy, r } circles stroked at `stroke` units
--   dots     { cx, cy, r } filled circles
local function icon(name, size, shape)
    local unit = size / 24
    local half = shape.stroke / 2
    write(name, size, size, function(x, y)
        local gx, gy = x / unit, y / unit
        local index
        for index = 1, #(shape.dots or {}) do
            local dot = shape.dots[index]
            if (gx - dot[1]) ^ 2 + (gy - dot[2]) ^ 2 <= dot[3] ^ 2 then
                return true
            end
        end
        for index = 1, #(shape.rings or {}) do
            local ring = shape.rings[index]
            local distance = math.sqrt((gx - ring[1]) ^ 2 + (gy - ring[2]) ^ 2)
            if math.abs(distance - ring[3]) <= half then
                return true
            end
        end
        for index = 1, #(shape.lines or {}) do
            local line = shape.lines[index]
            local point
            for point = 1, #line - 2, 2 do
                if segmentDistance(gx, gy, line[point], line[point + 1], line[point + 2], line[point + 3]) <= half then
                    return true
                end
            end
        end
        return false
    end)
end

-- The round header icon and launcher button: a filled disc, and its edge.
write("Circle.tga", 64, 64, function(x, y)
    return (x - 32) ^ 2 + (y - 32) ^ 2 <= 31 ^ 2
end)
write("Ring.tga", 64, 64, function(x, y)
    local distance = math.sqrt((x - 32) ^ 2 + (y - 32) ^ 2)
    return distance <= 31.5 and distance >= 29.5
end)

-- The launcher button's glow: a soft halo, strongest right at the button's
-- edge and fading smoothly outward. Drawn at GLOW_SIZE (64) around a 40
-- pixel button, so the edge is at 40/64 of the radius; inside it is under
-- the disc.
write("Glow.tga", 128, 128, function(x, y)
    local radius = math.sqrt((x - 64) ^ 2 + (y - 64) ^ 2) / 64
    local edge = 40 / 64
    if radius <= edge then
        return 1
    end
    local fade = 1 - (radius - edge) / (1 - edge)
    if fade <= 0 then
        return 0
    end
    -- Eased, so it thins out quickly rather than reading as a ring.
    return fade * fade * fade
end)

-- The window's sweep: an ellipse fading out from the top-left corner,
-- stretched over the whole window and tinted the accent at low alpha. It
-- reaches about a third further than the canvas's 70%.
write("Sweep.tga", 128, 128, function(x, y)
    local distance = math.sqrt((x / 128 / 0.85) ^ 2 + (y / 128 / 0.45) ^ 2)
    return 1 - distance / 0.95
end)

-- A pill for switch tracks (twice the 32 x 18 they're drawn at).
write("Pill.tga", 64, 36, function(x, y)
    local cx = math.max(18, math.min(46, x))
    return (x - cx) ^ 2 + (y - 18) ^ 2 <= 17.5 ^ 2
end)

-- The crosshair: a ring, a center dot, and four ticks.
icon("Crosshair.tga", 64, {
    stroke = 2,
    rings = { { 12, 12, 7 } },
    dots = { { 12, 12, 1.5 } },
    lines = { { 12, 1, 12, 5 }, { 12, 19, 12, 23 }, { 1, 12, 5, 12 }, { 19, 12, 23, 12 } },
})

-- ✎ Edit loadouts.
icon("Pencil.tga", 32, {
    stroke = 2,
    lines = { { 4, 20, 8, 20, 19, 9, 15, 5, 4, 16, 4, 20 }, { 13.5, 6.5, 17.5, 10.5 } },
})

-- ⚙ Settings: a filled cog with eight square teeth and a center hole.
write("Gear.tga", 64, 64, function(x, y)
    local gx, gy = x / 64 * 24 - 12, y / 64 * 24 - 12
    local radius = math.sqrt(gx * gx + gy * gy)
    local angle = math.atan2(gy, gx) % (math.pi / 4)
    local onTooth = math.abs(angle - math.pi / 8) <= math.pi / 13
    return radius >= 3.2 and radius <= (onTooth and 10.5 or 8)
end)

-- ✕ Close.
icon("Close.tga", 32, {
    stroke = 2.2,
    lines = { { 6, 6, 18, 18 }, { 18, 6, 6, 18 } },
})

-- + The add box.
icon("Plus.tga", 32, {
    stroke = 2.2,
    lines = { { 12, 5, 12, 19 }, { 5, 12, 19, 12 } },
})

-- Remove a row: a bin.
icon("Trash.tga", 32, {
    stroke = 2,
    lines = { { 4, 7, 20, 7 }, { 9, 7, 9, 4, 15, 4, 15, 7 }, { 6, 7, 7, 20, 17, 20, 18, 7 } },
})

-- A Carry row's "Move to Limit": a circle with a slash.
icon("Limit.tga", 32, {
    stroke = 2,
    rings = { { 12, 12, 8 } },
    lines = { { 6.4, 17.6, 17.6, 6.4 } },
})

-- A Limit row's "Move to Carry": a circle with a plus.
icon("Carry.tga", 32, {
    stroke = 2,
    rings = { { 12, 12, 8 } },
    lines = { { 12, 8, 12, 16 }, { 8, 12, 16, 12 } },
})

-- ? A page's help: a ring with a question mark.
icon("Help.tga", 32, {
    stroke = 1.8,
    rings = { { 12, 12, 10 } },
    lines = { { 9, 9.6, 9.6, 7.8, 11, 6.9, 12.6, 6.8, 14.2, 7.4, 15.1, 8.8, 14.9, 10.4, 13.8, 11.5, 12.4, 12.4, 12, 13.4, 12, 14.4 } },
    dots = { { 12, 17.3, 1.3 } },
})

-- Squared away.
icon("Check.tga", 64, {
    stroke = 2.4,
    lines = { { 5, 12.5, 9.5, 17, 19, 7.5 } },
})

-- The Base chip: always on.
icon("Lock.tga", 32, {
    stroke = 2.4,
    lines = {
        { 5, 11, 19, 11, 19, 21, 5, 21, 5, 11 },
        { 8, 11, 8, 7, 9.2, 5, 12, 3.8, 14.8, 5, 16, 7, 16, 11 },
    },
})

-- ⋯ More actions.
icon("More.tga", 32, {
    stroke = 2,
    dots = { { 5, 12, 1.9 }, { 12, 12, 1.9 }, { 19, 12, 1.9 } },
})

-- The window's bottom-right corner: drag it to resize. Three short
-- diagonal strokes.
icon("Grip.tga", 32, {
    stroke = 1.8,
    lines = { { 21, 9, 9, 21 }, { 21, 14, 14, 21 }, { 21, 19, 19, 21 } },
})


-- The Lists chip's dropdown arrow.
icon("Chevron.tga", 32, {
    stroke = 2.6,
    lines = { { 6, 9, 12, 15, 18, 9 } },
})

-- A My lists row: click through to edit the list.
icon("ChevronRight.tga", 32, {
    stroke = 2.2,
    lines = { { 9, 5, 16, 12, 9, 19 } },
})
