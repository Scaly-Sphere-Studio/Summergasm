-- Dishes: the role bar (split screen). A chibi of each character sits at the
-- bottom of its panel (following it when the panels slide). Pick one up
-- (press on it), drop it on another: the two characters swap their
-- stations (dsh_actors_swap). Dropped elsewhere, it goes back.
-- A character with nothing to do (dsh_actor_idle) falls asleep after a
-- moment: eyes closed, "z"s floating up; awake as soon as a dish comes.
-- The player's chibi has a marker over it: a triangle, "Tu joues" under it.
-- Run in the scene's environment (dsh_require), after the UI & actors.

local C = dishes_config
local K = C.chibi

dsh_chibi = {
    list = {},          -- per actor: { actor, plane, x, y, state, zs }
    drag = nil,         -- chibi being dragged: { chibi, dx, dy }
    capture = false,    -- the press started on the bar: no scrubbing until released
    was_held = false,
}

local function text_plane (s, size)
    -- (tall enough for the letters' tails & the outline; no wider than the
    -- text: a text's box is invisible but writes depth, it would cut what's
    -- drawn after it, e.g. the right pile under a sleeping helper's "z"s)
    local area = TR.Area.new(math.floor(size * (#s * 0.7 + 1.5)), math.floor(size * 2.4))
    local fmt = TR.Fmt.new()
    fmt.charsize = size
    fmt.alignment = TR.Alignment.Center
    fmt.has_outline = true
    area:setFmt(fmt)
    area.string = s
    local plane = GL.Plane.new(area)
    local h = math.floor(size * 2.4)
    plane.scaling = vec3.new(h, h, 1)
    dsh_ui:addPlane(plane)
    return plane
end

function dsh_chibi_init ()
    if (not dsh_split) then return end
    for _, a in ipairs(dsh_actors) do
        local c = { actor = a, state = "awake", x = 0, y = 0, zs = {} }
        c.plane = GL.Plane.new(dsh_tex.chibi(a.index, "awake"))
        dsh_ui:addPlane(c.plane)
        -- "z"s rising while asleep (each its own time along the cycle)
        for k = 1, 3 do
            table.insert(c.zs, { plane = text_plane("z", 20 + k * 4), phase = (k - 1) / 3 })
        end
        table.insert(dsh_chibi.list, c)
    end
    -- The player's marker
    dsh_chibi.marker = GL.Plane.new(dsh_tex.marker())
    dsh_ui:addPlane(dsh_chibi.marker)
    dsh_chibi.marker_text = text_plane("Tu joues", 18)
end

-- The pointer in UI pixels (origin at the center, y up) & held: the mouse,
-- or the autotest's dsh_input_override
local function pointer (ww, wh)
    local o = dsh_input_override
    local cx, cy, held
    if (o ~= nil)
    then
        cx, cy, held = o.cx, o.cy, o.held
    else
        cx, cy = window:getCursorPos()
        held = window:clickIsHeld(GL.LEFT_CLICK)
    end
    if (cx == nil) then return nil end
    return cx - ww / 2, wh / 2 - cy, held
end

local function chibi_at (x, y)
    local r = K.size * 0.5
    for _, c in ipairs(dsh_chibi.list) do
        if (math.abs(x - c.x) < r and math.abs(y - c.y) < r) then return c end
    end
    return nil
end

-- Its home under its panel
local function home (c, ww, wh)
    local P = c.actor.panel
    return -ww / 2 + P.x0 + P.w / 2, -wh / 2 + K.bottom + K.size / 2
end

-- Every frame. Returns true while the bar holds the pointer (the player's
-- stations get no cursor then).
function dsh_chibi_update (dt, ww, wh)
    local B = dsh_chibi
    if (#B.list == 0) then return false end
    local px, py, held = pointer(ww, wh)
    local pressed = held and not B.was_held
    local released = (not held) and B.was_held
    B.was_held = held

    -- Pick up, drag, drop
    if (pressed and px ~= nil)
    then
        local c = chibi_at(px, py)
        if (c ~= nil)
        then
            B.drag = { chibi = c, dx = c.x - px, dy = c.y - py }
            B.capture = true
            dsh_sfx("pick")
        end
    end
    if (released)
    then
        local swapped = false
        if (B.drag ~= nil and px ~= nil)
        then
            local from = B.drag.chibi
            B.drag = nil
            local hx, hy = 0, 0
            -- (the chibi under the pointer, other than the dragged one)
            for _, c in ipairs(B.list) do
                if (c ~= from)
                then
                    hx, hy = home(c, ww, wh)
                    if (math.abs(px - hx) < K.size * 0.6 and math.abs(py - hy) < K.size * 0.6)
                    then
                        dsh_actors_swap(from.actor, c.actor)
                        B.swapped = (B.swapped or 0) + 1
                        swapped = true
                        break
                    end
                end
            end
        end
        if (B.capture) then dsh_sfx(swapped and "swap" or "drop") end
        B.capture = false
    end

    for _, c in ipairs(B.list) do
        local a = c.actor
        -- Asleep after a while with nothing to do
        local state = a.idle > K.sleep_after and "sleep" or "awake"
        if (state ~= c.state)
        then
            c.state = state
            c.plane.texture = dsh_tex.chibi(a.index, state)
        end
        local hx, hy = home(c, ww, wh)
        local size = K.size
        local tx, ty = hx, hy
        local dragged = B.drag ~= nil and B.drag.chibi == c
        if (dragged and px ~= nil)
        then
            tx, ty = px + B.drag.dx, py + B.drag.dy
            size = size * K.lift
        end
        -- (follows quickly; breathing slowly while asleep, a little hop
        -- while awake & busy)
        local k = 1 - math.exp(-dt * (dragged and 30 or 12))
        c.x = c.x == 0 and tx or c.x + (tx - c.x) * k
        c.y = c.y == 0 and ty or c.y + (ty - c.y) * k
        local sx, sy = size, size
        local bob = 0
        if (state == "sleep")
        then
            local b = math.sin(time * 2.2 + a.index)
            sx, sy = size * (1 + 0.03 * b), size * (1 - 0.03 * b)
        elseif (not dragged)
        then
            bob = math.abs(math.sin(time * 5 + a.index)) * 3
        end
        c.plane.translation = vec3.new(c.x, c.y + bob, dragged and 0.9 or 0.7)
        c.plane.scaling = vec3.new(sx, sy, 1)
        -- "z"s
        for k, z in ipairs(c.zs) do
            if (state == "sleep")
            then
                local t = (time * 0.45 + z.phase) % 1
                -- (each its own height, in the order they're drawn: a text's
                -- invisible box writes depth, the same height would cut the
                -- next one)
                z.plane.translation = vec3.new(c.x + size * (0.3 + 0.25 * t), c.y + size * (0.3 + 0.6 * t),
                    0.72 + k * 0.004)
                z.plane.alpha = math.sin(t * math.pi)
            else
                z.plane.alpha = 0
            end
        end
    end

    -- The player's marker: over its chibi, bobbing; the text under it
    local mine = nil
    for _, c in ipairs(B.list) do if (not c.actor.ai) then mine = c end end
    if (mine ~= nil)
    then
        local bob = math.sin(time * 4) * 5
        local top = mine.y + K.size * 0.5
        B.marker.translation = vec3.new(mine.x, top + 52 + bob, 0.75)
        B.marker.scaling = vec3.new(K.marker_size, K.marker_size, 1)
        B.marker_text.translation = vec3.new(mine.x, top + 18 + bob, 0.75)
    end

    return B.capture
end

-- Chibi of an actor (autotest)
function dsh_chibi_of (a)
    for _, c in ipairs(dsh_chibi.list) do if (c.actor == a) then return c end end
    return nil
end
