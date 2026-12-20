-- Dishes: the AI helpers' hands. Each helper moves a cursor like the
-- player's mouse (a point of its panel, through its own camera: the hand
-- stays on the spot it works), so the stations can't tell them apart.
-- On a dish at work, after a short reaction: held down, it heads for the
-- nearest spot still to do (a dirty / wet cell of the layer, a foam
-- particle), wiggling (scrubbing), picking a new spot when there or now and
-- then. Without a dish: resting beside the station, not held.
-- Skill (config.characters[i].ai): speed (world units/s), reaction
-- (seconds), retarget (seconds), wiggle (world units), wiggle_freq (rad/s).
-- Run in the scene's environment (dsh_require), after actors.lua.

local C = dishes_config

local station_of = function (name)
    return ({ wash = dsh_wash, rinse = dsh_rinse, dry = dsh_dry })[name]
end
local step_of = { wash = "clean", dry = "dry" }

-- Nearest cell of the layer not covered yet, from (u, v): its center (uv)
local function nearest_cell (d, step, u, v)
    local g = dsh_dish_grid(d, step)
    if (g == nil) then return nil end
    local n = g.n
    local best, bu, bv = math.huge, nil, nil
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            if (g.cells[j * n + i] == 0)
            then
                local cu, cv = (i + 0.5) / n, (j + 0.5) / n
                local dd = (cu - u) ^ 2 + (cv - v) ^ 2
                if (dd < best) then best, bu, bv = dd, cu, cv end
            end
        end
    end
    return bu, bv
end
-- Nearest foam particle still on the dish
local function nearest_foam (d, u, v)
    local best, bu, bv = math.huge, nil, nil
    for _, p in ipairs(d.foam) do
        if (p.washed == nil)
        then
            local dd = (p.u - u) ^ 2 + (p.v - v) ^ 2
            if (dd < best) then best, bu, bv = dd, p.u, p.v end
        end
    end
    return bu, bv
end

local function pick (station, d, x, y)
    local u, v = dsh_dish_uv(d, x, y)
    local tu, tv
    if (station == "rinse")
    then
        tu, tv = nearest_foam(d, u, v)
    else
        tu, tv = nearest_cell(d, step_of[station], u, v)
    end
    if (tu == nil) then return nil end
    return dsh_dish_world(d, tu, tv)
end

-- The helper's cursor for this frame (nil: not working, hand at rest)
function dsh_ai_cursor (a, dt)
    if (not dsh_actor_settled(a)) then return nil end
    local name = a.view.station
    if (not dsh_actor_owns(a, name)) then return nil end
    local S = station_of(name)
    local K = a.skill or C.ai_default
    local B = a.brain
    if (B == nil or B.station ~= name)
    then
        B = { station = name, x = S.x + C.dish_size * 0.5, y = -C.dish_size * 0.35, t = 0,
            wait = 0, dish = nil, target_x = nil, target_y = nil, retarget = 0 }
        a.brain = B
    end
    B.t = B.t + dt

    local d = S.dish
    local tx, ty = S.x + C.dish_size * 0.55, -C.dish_size * 0.4
    local held = false
    if (d ~= nil and S.phase == "work")
    then
        if (B.dish ~= d)
        then
            B.dish, B.wait, B.target_x = d, K.reaction, nil
        end
        if (B.wait > 0)
        then
            -- Reacting: the hand comes over the dish, not pressing yet
            B.wait = B.wait - dt
            tx, ty = d.x, d.y
        else
            B.retarget = B.retarget - dt
            local near = B.target_x ~= nil and ((B.target_x - B.x) ^ 2 + (B.target_y - B.y) ^ 2) < 64
            if (B.target_x == nil or near or B.retarget <= 0)
            then
                B.target_x, B.target_y = pick(name, d, B.x, B.y)
                B.retarget = K.retarget
            end
            if (B.target_x ~= nil)
            then
                tx, ty, held = B.target_x, B.target_y, true
            else
                tx, ty = d.x, d.y
            end
        end
    else
        B.dish = nil
    end

    -- Moves toward the target at its speed
    local dx, dy = tx - B.x, ty - B.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local step = K.speed * dt
    if (dist > step)
    then
        B.x, B.y = B.x + dx / dist * step, B.y + dy / dist * step
    else
        B.x, B.y = tx, ty
    end
    -- Scrubbing wiggle, across the way it goes
    local px, py = B.x, B.y
    if (held)
    then
        local w = math.sin(B.t * K.wiggle_freq) * K.wiggle
        local nx, ny = 0, 1
        if (dist > 1) then nx, ny = -dy / dist, dx / dist end
        px, py = px + nx * w, py + ny * w
        -- (the wash's & the towel's strokes stay on the dish)
        if (name ~= "rinse")
        then
            local u, v = dsh_dish_uv(d, px, py)
            if (not dsh_dish_inside(d, u, v)) then px, py = B.x, B.y end
        end
    end

    local P = a.panel
    local cx, cy = world_to_screen(a.cam, vec3.new(px, py, 0), P.w, P.h)
    if (cx == nil) then return nil end
    return { cx = cx, cy = cy, held = held, cam = a.cam, w = P.w, h = P.h }
end
