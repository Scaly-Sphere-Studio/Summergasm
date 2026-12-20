-- Dishes: station 3, the dry. The rinsed (wet) dish slides onto a dish
-- cloth, the hand holding the towel follows the cursor: held down over the
-- dish, it wipes it dry (its dry layer, see dish.lua). Once dry enough
-- (config.dry.done_at), the dish slides out: put away.
-- The station reads a cursor like the others (see dsh_dry_update).
-- Run in the scene's environment (dsh_require).

local C = dishes_config
local D = C.dry

dsh_dry = {
    x = C.stations.dry.x,
    dish = nil,         -- dish on the cloth
    phase = "empty",    -- empty | enter | work | done | leave
    t = 0,              -- time in the phase
    from_x = 0,         -- where the dish entered from (world x)
    last_u = nil,       -- last towel point on the dish (uv)
    last_v = nil,
    hand_side = nil,    -- hand of the character working here (dsh_dry_set_hand)
    hand_x = nil,       -- hand's position (world), smoothed
    hand_y = nil,
    wobble = 0,
    take = nil,         -- function (): next dish waiting for this station, nil if none
    on_done = nil,      -- function (dish): a dried dish was put away
}

do
    local S = dsh_dry
    local cloth = dsh_add(GL.Plane.new(dsh_tex.cloth()))
    cloth.translation = vec3.new(S.x, -10, -30)
    cloth.scaling = vec3.new(C.dish_size * 1.3, C.dish_size * 1.3, 1)

    -- Arm & sleeve: the owner's texture (dsh_tex.arm), from the wrist
    S.arm = dsh_limb_textured(dsh_tex.arm(1), D.hand_size * D.sleeve_width, C.arm_length)
    S.hand = dsh_add(GL.Plane.new(dsh_tex.hand_towel()))
    S.hand.scaling = vec3.new(D.hand_size, D.hand_size, 1)
end

-- The character working here holds the towel in this hand ("right", "left")
-- (who: the character's index, its arm's texture)
function dsh_dry_set_hand (hand, who)
    local S = dsh_dry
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

-- A rinsed dish coming from the rinse (wherever it is now), onto the cloth
function dsh_dry_receive (d)
    local S = dsh_dry
    S.dish = d
    S.from_x = d.x
    S.last_u, S.last_v = nil, nil
    set_phase(S, "enter")
    dsh_sfx("slide", dsh_sfx_volume("dry"))
end

function dsh_dry_busy ()
    return dsh_dry.dish ~= nil
end

function dsh_dry_coverage ()
    local d = dsh_dry.dish
    return d ~= nil and dsh_dish_coverage(d, "dry") or 0
end

-- Every frame. cursor: the character's cursor on this station (see
-- dsh_cursor_world), nil when not working here
function dsh_dry_update (dt, cursor)
    local S = dsh_dry
    S.t = S.t + dt
    -- Free: the next dish from the queue (see flow.lua)
    if (S.phase == "empty" and S.take ~= nil)
    then
        local nd = S.take()
        if (nd ~= nil) then dsh_dry_receive(nd) end
    end
    local d = S.dish

    local cx, cy, hx, hy
    if (cursor ~= nil)
    then
        cx, cy = dsh_cursor_world(cursor, 0)
        hx, hy = dsh_cursor_world(cursor, D.hand_z)
        if (cx == nil or hx == nil) then cursor = nil end
    end
    local held = cursor ~= nil and cursor.held

    if (S.phase == "enter")
    then
        local k = math.min(S.t / D.slide_in, 1)
        dsh_dish_place(d, S.from_x + (S.x - S.from_x) * ease_out(k), 0, 0)
        if (k >= 1) then set_phase(S, "work") end
    elseif (S.phase == "done")
    then
        if (S.t >= D.done_pause) then set_phase(S, "leave") end
    elseif (S.phase == "leave")
    then
        local k = math.min(S.t / D.slide_out, 1)
        dsh_dish_place(d, S.x + D.slide_dist * ease_in(k), 0, 0)
        if (k >= 1)
        then
            S.dish = nil
            set_phase(S, "empty")
            d.state = "put away"
            if (S.on_done ~= nil) then S.on_done(d) end
            dsh_dish_free(d)
            d = nil
        end
    end

    -- Wiping: held over the dish, the stroke goes on from the last point
    local wiping = false
    if (held and S.phase == "work" and d ~= nil)
    then
        local u, v = dsh_dish_uv(d, cx, cy)
        if (dsh_dish_inside(d, u, v))
        then
            dsh_dish_paint(d, "dry", S.last_u, S.last_v, u, v)
            S.last_u, S.last_v = u, v
            wiping = true
        else
            S.last_u, S.last_v = nil, nil
        end
        if (dsh_dish_coverage(d, "dry") >= D.done_at)
        then
            d.state = "dried"
            -- (the water the towel missed: gone too)
            dsh_dish_clear(d, "wet")
            S.last_u, S.last_v = nil, nil
            set_phase(S, "done")
            dsh_sfx("done", dsh_sfx_volume("dry"))
        end
    else
        S.last_u, S.last_v = nil, nil
    end

    -- Towel's hand: follows the cursor (resting aside without one)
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
    -- (the towel's sound while it wipes & moves)
    local speed = math.sqrt(mx * mx + my * my) / math.max(dt, 1e-3)
    dsh_sfx_stream("dry", "towel", wiping and speed > C.sounds.move_speed, dsh_sfx_volume("dry"))
    local target_wobble = wiping and math.max(-12, math.min(12, mx * 0.5)) or 0
    S.wobble = S.wobble + (target_wobble - S.wobble) * (1 - math.exp(-dt * 12))
    local size = D.hand_size * (held and 0.95 or 1)
    S.hand.translation = vec3.new(S.hand_x, S.hand_y, D.hand_z)
    S.hand.rotation = vec3.new(0, 0, S.wobble)
    S.hand.scaling = vec3.new(size * (S.mirror or 1), size, 1)
    local px, py = dsh_tex.point(dsh_tex.TOWEL_WRIST, S.hand_side)
    local wx, wy = dsh_sprite_point(S.hand_x, S.hand_y, size, S.wobble, px, py)
    local angle = dsh_hand_angle(D.arm_angle, S.hand_side) + S.wobble * 0.5
    dsh_limb_place(S.arm, wx, wy, D.hand_z - 1, angle, 0)

    if (d ~= nil) then dsh_dish_update(d, dt) end
end
