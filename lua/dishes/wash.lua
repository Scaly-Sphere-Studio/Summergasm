-- Dishes: station 1, the wash. A dirty dish slides into the sink, the hand
-- follows the cursor: held down over the dish, the sponge scrubs the dirt off
-- (the dish's clean layer, see dish.lua) and leaves foam on it (particles,
-- see foam.lua). Once clean enough (config.wash.done_at), the dish slides out
-- to the next station, foam and all.
-- The station reads a cursor (see dsh_wash_update): the player's mouse, or
-- later an AI helper's generated one, or the autotest's.
-- Run in the scene's environment (dsh_require).

local C = dishes_config
local W = C.wash

dsh_wash = {
    x = C.stations.wash.x,
    dish = nil,         -- dish in the sink
    phase = "empty",    -- empty | enter | work | done | leave
    t = 0,              -- time in the phase
    last_u = nil,       -- last stroke point on the dish (uv), nil: lifted
    last_v = nil,
    hand_x = nil,       -- hand's position (world), smoothed
    hand_y = nil,
    wobble = 0,         -- hand's tilt from the scrubbing
    travel = 0,         -- cells cleaned since the last foam particle
    hand_side = nil,    -- hand of the character working here (dsh_wash_set_hand)
    on_done = nil,      -- function (dish): a scrubbed dish left the station
    take = nil,         -- function (): next dirty dish, nil if none
}

-- Station's background, in the world
do
    local S = dsh_wash
    local sink = dsh_add(GL.Plane.new(dsh_tex.sink()))
    sink.translation = vec3.new(S.x, -10, -30)
    sink.scaling = vec3.new(C.dish_size * 1.35, C.dish_size * 1.35, 1)
    S.sink = sink

    -- Arm (under the hand), then the hand
    -- Arm & sleeve: the owner's texture (dsh_tex.arm), from the wrist
    S.arm = dsh_limb_textured(dsh_tex.arm(1), W.hand_size * W.sleeve_width, C.arm_length)
    S.hand = dsh_add(GL.Plane.new(dsh_tex.hand_sponge()))
    S.hand.scaling = vec3.new(W.hand_size, W.hand_size, 1)
    S.hand.translation = vec3.new(S.x + C.dish_size * 0.6, -C.dish_size * 0.4, W.hand_z)
end

-- The character working here holds the sponge in this hand ("right", "left")
-- (who: the character's index, its arm's texture)
function dsh_wash_set_hand (hand, who)
    local S = dsh_wash
    if (who ~= nil and S.who ~= who)
    then
        S.who = who
        S.arm.plane.texture = dsh_tex.arm(who)
    end
    if (S.hand_side == hand) then return end
    S.hand_side = hand
    -- (one texture, the right hand's: a left hand is drawn mirrored)
    S.mirror = dsh_hand_sign(hand)
end

local function ease_out (t) return 1 - (1 - t) * (1 - t) * (1 - t) end
local function ease_in (t) return t * t * t end

local function set_phase (S, phase)
    S.phase = phase
    S.t = 0
end

-- Next dish into the sink, if any
local function take_next (S)
    local d = S.take ~= nil and S.take() or nil
    if (d == nil) then set_phase(S, "empty") return end
    S.dish = d
    S.travel = 0
    dsh_dish_place(d, S.x - W.slide_dist, 0, 0)
    set_phase(S, "enter")
    dsh_sfx("slide", dsh_sfx_volume("wash"))
end

function dsh_wash_coverage ()
    local d = dsh_wash.dish
    return d ~= nil and dsh_dish_coverage(d, "clean") or 0
end

-- Every frame. cursor: the character's cursor on this station (see
-- dsh_cursor_world), nil when not working here
function dsh_wash_update (dt, cursor)
    local S = dsh_wash
    S.t = S.t + dt
    local d = S.dish
    -- On the dish's plane & on the hand's (it stays under the cursor)
    local cx, cy, hx, hy
    if (cursor ~= nil)
    then
        cx, cy = dsh_cursor_world(cursor, 0)
        hx, hy = dsh_cursor_world(cursor, W.hand_z)
        if (cx == nil or hx == nil) then cursor = nil end
    end

    if (S.phase == "empty")
    then
        take_next(S)
        d = S.dish
    elseif (S.phase == "enter")
    then
        local k = math.min(S.t / W.slide_in, 1)
        dsh_dish_place(d, S.x - W.slide_dist * (1 - ease_out(k)), 0, 0)
        if (k >= 1) then set_phase(S, "work") end
    elseif (S.phase == "done")
    then
        if (S.t >= W.done_pause) then set_phase(S, "leave") end
    elseif (S.phase == "leave")
    then
        local k = math.min(S.t / W.slide_out, 1)
        dsh_dish_place(d, S.x + W.slide_dist * ease_in(k), 0, 0)
        if (k >= 1)
        then
            S.dish = nil
            if (S.on_done ~= nil) then S.on_done(d) else dsh_dish_free(d) end
            take_next(S)
            d = S.dish
        end
    end

    -- Scrubbing: held over the dish, the stroke goes on from the last point
    local held = cursor ~= nil and cursor.held
    local scrubbing = false
    if (held and S.phase == "work" and d ~= nil)
    then
        local u, v = dsh_dish_uv(d, cx, cy)
        if (dsh_dish_inside(d, u, v))
        then
            local cleaned = dsh_dish_paint(d, "clean", S.last_u, S.last_v, u, v)
            -- Foam: one particle every cells_per_blob cells newly cleaned
            -- (spread over the dish as it gets clean; none scrubbing a
            -- clean spot again), the first touch leaving one at once
            if (#d.foam == 0 and cleaned > 0)
            then
                dsh_foam_spawn(d, u, v)
                dsh_sfx("pop", dsh_sfx_volume("wash"), C.sounds.pop_gap)
            end
            S.travel = S.travel + cleaned
            local every = C.foam.cells_per_blob
            while (S.travel >= every)
            do
                S.travel = S.travel - every
                dsh_foam_spawn(d, u, v)
                dsh_sfx("pop", dsh_sfx_volume("wash"), C.sounds.pop_gap)
            end
            S.last_u, S.last_v = u, v
            scrubbing = true
        else
            S.last_u, S.last_v = nil, nil
        end
        if (dsh_dish_coverage(d, "clean") >= W.done_at)
        then
            d.state = "scrubbed"
            S.last_u, S.last_v = nil, nil
            set_phase(S, "done")
            dsh_sfx("done", dsh_sfx_volume("wash"))
        end
    else
        S.last_u, S.last_v = nil, nil
    end

    -- Hand: follows the cursor (resting aside without one), tilting with
    -- the scrubbing, pressed down while held
    local tx, ty
    if (cursor ~= nil)
    then
        tx, ty = hx, hy
    else
        tx, ty = S.x + C.dish_size * 0.6 * dsh_hand_sign(S.hand_side), -C.dish_size * 0.4
    end
    if (S.hand_x == nil) then S.hand_x, S.hand_y = tx, ty end
    local follow = 1 - math.exp(-dt * 30)
    local mx = (tx - S.hand_x) * follow
    local my = (ty - S.hand_y) * follow
    S.hand_x = S.hand_x + mx
    S.hand_y = S.hand_y + my
    -- (the sponge's sound while it scrubs & moves)
    local speed = math.sqrt(mx * mx + my * my) / math.max(dt, 1e-3)
    dsh_sfx_stream("wash", "scrub", scrubbing and speed > C.sounds.move_speed, dsh_sfx_volume("wash"))
    local target_wobble = scrubbing and math.max(-14, math.min(14, mx * 0.6)) or 0
    S.wobble = S.wobble + (target_wobble - S.wobble) * (1 - math.exp(-dt * 12))
    local press = held and 0.94 or 1
    local size = W.hand_size * press
    S.hand.translation = vec3.new(S.hand_x, S.hand_y, W.hand_z)
    S.hand.rotation = vec3.new(0, 0, S.wobble)
    S.hand.scaling = vec3.new(size * (S.mirror or 1), size, 1)
    local px, py = dsh_tex.point(dsh_tex.SPONGE_WRIST, S.hand_side)
    local wx, wy = dsh_sprite_point(S.hand_x, S.hand_y, size, S.wobble, px, py)
    local angle = dsh_hand_angle(W.arm_angle, S.hand_side) + S.wobble * 0.5
    dsh_limb_place(S.arm, wx, wy, W.hand_z - 1, angle, 0)

    if (d ~= nil) then dsh_dish_update(d, dt) end
end
