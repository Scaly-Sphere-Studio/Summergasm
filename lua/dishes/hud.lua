-- Dishes: the progress piles, over every view. Left: the dirty dishes still
-- to do, the next one on top (the same dirt as the dish it will be); it
-- flies off once that dish is done (1 player: put away; split screen:
-- scrubbed, handed over). Right: the dishes put away,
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
    -- one on top; the one being done stays until then, see on_left_pile): its art & its dirt decal (dish i's, see dsh_dirt_variant)
    -- over it. Added from the bottom up: the UI draws its planes in order,
    -- the later ones over the earlier ones.
    local kinds = dsh_round.kinds
    for i = #kinds, 1, -1 do
        local plane = GL.Plane.new(dsh_tex.dish_art(kinds[i]))
        dsh_ui:addPlane(plane)
        local overlay = GL.Plane.new(dsh_tex.overlay(kinds[i], "dirt", dsh_dirt_variant(i)))
        dsh_ui:addPlane(overlay)
        dsh_hud.dirty[i] = { plane = plane, overlay = overlay, kind = kinds[i], gone = nil }
    end
    dsh_hud.dirty_label = label()
    dsh_hud.clean_label = label()
end

-- The n-th dirty dish leaves the pile: scrubbed
-- (1 player: once put away, its last step done; split screen: once
-- scrubbed, see flow.lua)
dsh_round.on_left_pile = function (n)
    local icon = dsh_hud.dirty[n]
    if (icon ~= nil) then icon.gone = 0 end
end
-- A dish put away: a clean icon drops on the right pile
dsh_round.on_put_away = function (d, n)
    local plane = GL.Plane.new(dsh_tex.dish_art(d.kind))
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
-- An icon's planes: its art & the layer over it (dirt, wet), if any
local function place_icon (icon, x, y, i, s, alpha)
    place(icon.plane, x, y, i, s, alpha)
    if (icon.overlay ~= nil)
    then
        place(icon.overlay, x, y, i, s, alpha)
        icon.overlay.translation = vec3.new(x, y, 0.1 + i * 0.01 + 0.002)
    end
end

-- Piles between the split screen panels: the dishes handed over to the
-- next character, waiting (see flow.lua). Each queue crossing two panels
-- has one, on the line between them: foamy dishes before the rinse, wet
-- ones before the towel. Icons per dish: drop in, slide to their place in
-- the pile, fly off into the next panel when taken. Foamy ones carry little
-- bubbles (breathing); wet ones shine (a glint sweeping over) & drip.
dsh_hud.queues = { rinse = {}, dry = {} }
local function queue_icon (station, d)
    -- (its art; wet: the wet film over it)
    local icon = { dish = d, plane = GL.Plane.new(dsh_tex.dish_art(d.kind)), age = 0, y = nil, gone = nil }
    dsh_ui:addPlane(icon.plane)
    if (station == "dry")
    then
        icon.overlay = GL.Plane.new(dsh_tex.overlay(d.kind, "wet"))
        dsh_ui:addPlane(icon.overlay)
    end
    icon.extras = {}
    local function extra (tex, kind, ox, oy, size, phase)
        local e = { plane = GL.Plane.new(tex), kind = kind, ox = ox, oy = oy, size = size, phase = phase }
        dsh_ui:addPlane(e.plane)
        table.insert(icon.extras, e)
    end
    if (station == "rinse")
    then
        -- Little bubbles scattered on it (share of the icon's size)
        for k = 1, H.queue_bubbles do
            local a = (d.id * 2.4 + k * 2.1) % (2 * math.pi)
            local r = 0.12 + 0.18 * ((d.id * 7 + k * 3) % 5) / 4
            extra(dsh_tex.foam_blob(1 + (d.id + k) % C.foam.variants), "bubble",
                math.cos(a) * r, math.sin(a) * r * H.squash, 0.2 + 0.08 * ((k + d.id) % 3), k * 1.7)
        end
    else
        -- A glint sweeping over, a drop dripping off its edge
        extra(dsh_tex.glint(), "glint", 0, 0, 0.5, d.id * 1.3)
        extra(dsh_tex.drop(), "drip", 0.3 - 0.15 * (d.id % 3), 0, 0.09, d.id * 0.7)
    end
    return icon
end

-- Icons in the pile before this station (not flying off)
function dsh_hud_queue_count (station)
    local n = 0
    for _, icon in ipairs(dsh_hud.queues[station]) do if (icon.gone == nil) then n = n + 1 end end
    return n
end

local function update_queues (dt, ww, wh)
    local size = H.queue_icon
    for _, station in ipairs({ "rinse", "dry" }) do
        local icons = dsh_hud.queues[station]
        local prev = station == "rinse" and "wash" or "rinse"
        local owner = dsh_owner[station]
        local shown = dsh_split and dsh_round_handover(prev)
        local q = dsh_round.queues[station]
        -- New dishes in the queue: an icon each; taken ones fly off
        local in_q = {}
        for _, d in ipairs(q) do in_q[d] = true end
        for _, icon in ipairs(icons) do
            if (icon.gone == nil and not in_q[icon.dish]) then icon.gone = 0 end
            in_q[icon.dish] = nil
        end
        for _, d in ipairs(q) do
            if (in_q[d] and shown) then table.insert(icons, queue_icon(station, d)) end
        end
        local x = owner ~= nil and (-ww / 2 + owner.panel.x0) or 0
        -- (the same height as the other piles: their bottoms lined up)
        local base_y = -wh / 2 + H.bottom - (H.icon_size - size) * H.squash / 2
        -- Flown off: gone
        for i = #icons, 1, -1 do
            local icon = icons[i]
            icon.age = icon.age + dt
            if (icon.gone ~= nil)
            then
                icon.gone = icon.gone + dt
                if (icon.gone >= H.fly_time)
                then
                    icon.plane.alpha = 0
                    if (icon.overlay ~= nil) then icon.overlay.alpha = 0 end
                    for _, e in ipairs(icon.extras) do e.plane.alpha = 0 end
                    table.remove(icons, i)
                end
            end
        end
        -- Places: the oldest at the bottom
        local slot = 0
        for _, icon in ipairs(icons) do
            local px, alpha, s = x + jitter(icon.dish.id), 1, size
            local target
            if (icon.gone == nil)
            then
                slot = slot + 1
                target = base_y + (slot - 1) * H.step
            else
                target = icon.y or base_y
            end
            -- (dropping in from above, then sliding to its place)
            if (icon.y == nil) then icon.y = target + H.drop_height end
            icon.y = icon.y + (target - icon.y) * (1 - math.exp(-dt * 14))
            local py = icon.y
            if (icon.gone ~= nil)
            then
                local k = math.min(icon.gone / H.fly_time, 1)
                px = px + 160 * k * k
                py = py + 60 * math.sin(k * math.pi)
                alpha = 1 - k
            else
                alpha = math.min(1, icon.age * 4)
            end
            local z = 0.2 + slot * 0.01
            icon.plane.translation = vec3.new(px, py, z)
            icon.plane.scaling = vec3.new(s, s * H.squash, 1)
            icon.plane.alpha = alpha
            if (icon.overlay ~= nil)
            then
                icon.overlay.translation = vec3.new(px, py, z + 0.002)
                icon.overlay.scaling = vec3.new(s, s * H.squash, 1)
                icon.overlay.alpha = alpha
            end
            for _, e in ipairs(icon.extras) do
                local t = icon.age + e.phase
                local ex, ey, es, ea = px + e.ox * s, py + e.oy * s, e.size * s, alpha
                if (e.kind == "bubble")
                then
                    -- Breathing
                    es = es * (1 + 0.08 * math.sin(t * 3))
                elseif (e.kind == "glint")
                then
                    -- Sweeps across, every few seconds
                    local k = (t / H.glint_every) % 1
                    ex = px + (k * 1.6 - 0.8) * s * 0.4
                    ea = alpha * math.max(0, math.sin(k * math.pi)) * 0.9
                else
                    -- A drop forming under the edge, falling, again
                    local k = (t / H.drip_every) % 1
                    local fall = k < 0.6 and 0 or (k - 0.6) / 0.4
                    ey = py - s * H.squash * 0.45 - fall * fall * 40
                    es = es * (k < 0.6 and k / 0.6 or 1)
                    ea = alpha * (1 - fall)
                end
                e.plane.translation = vec3.new(ex, ey, z + 0.005)
                e.plane.scaling = vec3.new(es, es, 1)
                e.plane.alpha = ea
            end
        end
    end
end

function dsh_hud_update (dt, ww, wh)
    update_queues(dt, ww, wh)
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
            place_icon(icon, x, y, pos, size)
        elseif (icon.gone < H.fly_time)
        then
            -- Flies off toward the middle, up, fading
            icon.gone = icon.gone + dt
            local k = math.min(icon.gone / H.fly_time, 1)
            local e = k * k
            place_icon(icon, x + (ww * 0.25) * e, y + 80 * math.sin(k * math.pi) + 40 * k, n + 1,
                size * (1 + 0.3 * k), 1 - k)
        else
            icon.plane.alpha = 0
            icon.overlay.alpha = 0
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
    -- (the dirty pile speaks for itself; the right one: done / total)
    set_label(L, "")
    set_label(R, string.format("%d / %d", #dsh_hud.clean, C.dish_count))
    -- (under the icons: a text's box is invisible but writes depth, it
    -- would cut the icons drawn after it behind it)
    L.plane.translation = vec3.new(left_x, base_y - size * H.squash / 2 - 26, 0.05)
    R.plane.translation = vec3.new(right_x, base_y - size * H.squash / 2 - 26, 0.05)
end
