-- Dishes: the progress piles, over every view. Left: the dirty dishes still
-- to wash, the next one on top (the same stains as the dish it will be);
-- when it goes into the sink it flies off. Right: the dishes put away,
-- clean, each dropping on top with a bounce. A count under each.
-- Icons: the dishes from above, squashed (a pile seen at an angle).
-- Run in the scene's environment (dsh_require), after flow.lua & the UI.

local C = dishes_config
local H = C.hud

dsh_hud = { dirty = {}, clean = {} }

local function label ()
    -- (tall enough for the letters' tails: not cut at the bottom)
    local area = TR.Area.new(360, 44)
    local fmt = TR.Fmt.new()
    fmt.charsize = 20
    fmt.alignment = TR.Alignment.Center
    fmt.has_outline = true
    area:setFmt(fmt)
    local plane = GL.Plane.new(area)
    plane.scaling = vec3.new(44, 44, 1)
    dsh_ui:addPlane(plane)
    return { area = area, plane = plane, value = nil }
end
local function set_label (l, s)
    if (l.value ~= s) then l.value = s l.area.string = s end
end

-- Little offset of each icon in a pile (seeded: the same every frame)
local function jitter (i)
    return ((i * 37) % 11 - 5) * H.jitter / 5
end

do
    -- Dirty pile: dish i at position n - i + 1 from the bottom (the next
    -- one on top). Its stains: dish i's (see dsh_dish_new's seed). Added
    -- from the bottom up: the UI draws its planes in order, the later ones
    -- over the earlier ones.
    local kinds = dsh_round.kinds
    for i = #kinds, 1, -1 do
        local plane = GL.Plane.new(dsh_tex.dish(kinds[i], true, i * 7 + 3))
        dsh_ui:addPlane(plane)
        dsh_hud.dirty[i] = { plane = plane, kind = kinds[i], gone = nil }
    end
    dsh_hud.dirty_label = label()
    dsh_hud.clean_label = label()
end

-- The n-th dirty dish left the pile (into the sink)
dsh_round.on_dealt = function (n)
    local icon = dsh_hud.dirty[n]
    if (icon ~= nil) then icon.gone = 0 end
end
-- A dish put away: a clean icon drops on the right pile
dsh_round.on_put_away = function (d, n)
    local plane = GL.Plane.new(dsh_tex.dish(d.kind, false))
    dsh_ui:addPlane(plane)
    table.insert(dsh_hud.clean, { plane = plane, kind = d.kind, age = 0 })
end

-- Dirty dishes still in the pile (not flying off)
function dsh_hud_dirty_count ()
    local n = 0
    for _, icon in ipairs(dsh_hud.dirty) do if (icon.gone == nil) then n = n + 1 end end
    return n
end
function dsh_hud_clean_count ()
    return #dsh_hud.clean
end

local function place (plane, x, y, i, s, alpha)
    plane.translation = vec3.new(x, y, 0.1 + i * 0.01)
    plane.scaling = vec3.new(s, s * H.squash, 1)
    plane.alpha = alpha or 1
end

function dsh_hud_update (dt, ww, wh)
    local size = H.icon_size
    local base_y = -wh / 2 + H.bottom
    local left_x = -ww / 2 + H.margin
    local right_x = ww / 2 - H.margin
    local n = #dsh_hud.dirty

    -- Dirty pile
    for i, icon in ipairs(dsh_hud.dirty) do
        local pos = n - i + 1
        local x = left_x + jitter(i)
        local y = base_y + (pos - 1) * H.step
        if (icon.gone == nil)
        then
            place(icon.plane, x, y, pos, size)
        elseif (icon.gone < H.fly_time)
        then
            -- Flies off toward the middle, up, fading
            icon.gone = icon.gone + dt
            local k = math.min(icon.gone / H.fly_time, 1)
            local e = k * k
            place(icon.plane, x + (ww * 0.25) * e, y + 80 * math.sin(k * math.pi) + 40 * k, n + 1,
                size * (1 + 0.3 * k), 1 - k)
        else
            icon.plane.alpha = 0
        end
    end

    -- Clean pile: each one drops from above, a little bounce
    for i, icon in ipairs(dsh_hud.clean) do
        icon.age = icon.age + dt
        local x = right_x + jitter(i + 3)
        local y = base_y + (i - 1) * H.step
        local k = math.min(icon.age / H.drop_time, 1)
        -- (falls in, overshoots down a bit, settles)
        local drop = (1 - k) * (1 - k) * H.drop_height - math.sin(k * math.pi) * 6 * (1 - k)
        place(icon.plane, x, y + drop, i, size, math.min(1, k * 3))
    end

    local L, R = dsh_hud.dirty_label, dsh_hud.clean_label
    set_label(L, string.format("À laver : %d", dsh_hud_dirty_count()))
    set_label(R, string.format("Rangées : %d / %d", #dsh_hud.clean, C.dish_count))
    L.plane.translation = vec3.new(left_x, base_y - size * H.squash / 2 - 26, 0.5)
    R.plane.translation = vec3.new(right_x, base_y - size * H.squash / 2 - 26, 0.5)
end
