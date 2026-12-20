-- Dishes: station 2, the rinse. A scrubbed dish (foam on it) slides in from
-- the wash, the hand holding the spray gun follows the cursor: held down, the
-- water hits under the cursor. It pushes the foam particles off (see
-- foam.lua) and wets the dish (its wet layer, see dish.lua), splashing (see
-- splash.lua). Once every foam particle is washed away, the dish slides out
-- to the next station.
-- The station reads a cursor like the wash (see dsh_rinse_update).
-- Run in the scene's environment (dsh_require).

local C = dishes_config
local R = C.rinse

dsh_rinse = {
    x = C.stations.rinse.x,
    dish = nil,         -- dish in the tub
    phase = "empty",    -- empty | enter | work | done | leave
    t = 0,              -- time in the phase
    from_x = 0,         -- where the dish entered from (world x)
    last_u = nil,       -- last point the water hit on the dish (uv)
    last_v = nil,
    spraying = false,   -- water running this frame
    gun_x = nil,        -- the water's impact (world, on the gun's plane), smoothed
    gun_y = nil,
    ring_t = 0,         -- time until the next splash ring
    drop_acc = 0,       -- droplets owed (fractional)
    take = nil,         -- function (): next dish waiting for this station, nil if none
    on_done = nil,      -- function (dish): a rinsed dish left the station
    hand_side = nil,    -- hand of the character working here (dsh_rinse_set_hand)
}

do
    local S = dsh_rinse
    local tub = dsh_add(GL.Plane.new(dsh_tex.rinse_tub()))
    tub.translation = vec3.new(S.x, -10, -30)
    tub.scaling = vec3.new(C.dish_size * 1.35, C.dish_size * 1.35, 1)
    S.tub = tub

    -- Stream, hose & arm under the gun, then the gun
    -- (from the nozzle to the impact: always the same length & angle, the
    -- gun keeps its offset from the impact)
    local len = math.sqrt(R.nozzle_dx ^ 2 + R.nozzle_dy ^ 2)
    S.stream = dsh_limb_new(0xa8dcf0, R.stream_width, len, 0.75)
    S.stream_core = dsh_limb_new(0xffffff, R.stream_width * 0.35, len, 0.85)
    S.stream.plane.alpha = 0
    S.stream_core.plane.alpha = 0
    S.hose = dsh_limb_new(C.colors.hose, R.hose_size * R.hose_width)
    -- Arm & sleeve: the owner's texture (dsh_tex.arm), from the wrist
    S.arm = dsh_limb_textured(dsh_tex.arm(1), R.hose_size * R.sleeve_width, C.arm_length)
    S.gun = dsh_add(GL.Plane.new(dsh_tex.hose()))
    S.gun.scaling = vec3.new(R.hose_size, R.hose_size, 1)
end

-- The character working here holds the gun in this hand ("right", "left"):
-- mirrored sprite, the gun on that side of the water
-- (who: the character's index, its arm's texture)
function dsh_rinse_set_hand (hand, who)
    local S = dsh_rinse
    if (who ~= nil and S.who ~= who)
    then
        S.who = who
        S.arm.plane.texture = dsh_tex.arm(who)
    end
    if (S.hand_side == hand) then return end
    S.hand_side = hand
    -- (one texture, the right hand's: a left hand is drawn mirrored)
    S.gun.scaling = vec3.new(R.hose_size * dsh_hand_sign(hand), R.hose_size, 1)
    S.stream_angle = math.deg(math.atan(-R.nozzle_dy, -R.nozzle_dx * dsh_hand_sign(hand)))
end

local function ease_out (t) return 1 - (1 - t) * (1 - t) * (1 - t) end
local function ease_in (t) return t * t * t end

local function set_phase (S, phase)
    S.phase = phase
    S.t = 0
end

-- A dish coming from the wash (wherever it is now), into the tub
function dsh_rinse_receive (d)
    local S = dsh_rinse
    S.dish = d
    d.foam_total = dsh_foam_count(d)
    S.from_x = d.x
    S.last_u, S.last_v = nil, nil
    set_phase(S, "enter")
    dsh_sfx("slide", dsh_sfx_volume("rinse"))
end

function dsh_rinse_busy ()
    return dsh_rinse.dish ~= nil
end

function dsh_rinse_coverage ()
    local d = dsh_rinse.dish
    return d ~= nil and dsh_dish_coverage(d, "wet") or 0
end

-- Share (0-1) of the foam washed away (1: done)
function dsh_rinse_progress ()
    local d = dsh_rinse.dish
    if (d == nil or (d.foam_total or 0) == 0) then return d ~= nil and 1 or 0 end
    return 1 - dsh_foam_count(d) / d.foam_total
end

-- Gun's place for the water to hit (wx, wy) on its plane: the nozzle's tip
-- beside it (config nozzle_dx, dy: on the hand's side), the plane around its
-- tip, the arm & the hose from it
local function place_gun (S, wx, wy)
    local size = R.hose_size
    local hand = S.hand_side
    local tip_x, tip_y = wx + R.nozzle_dx * dsh_hand_sign(hand), wy + R.nozzle_dy
    local tx, ty = dsh_tex.point(dsh_tex.HOSE_TIP, hand)
    local x, y = tip_x - tx * size / 2, tip_y + ty * size / 2
    S.gun.translation = vec3.new(x, y, R.hose_z)
    -- Arm from the wrist, hose from the grip, off the screen
    local px, py = dsh_tex.point(dsh_tex.HOSE_WRIST, hand)
    local wx_, wy_ = dsh_sprite_point(x, y, size, 0, px, py)
    local arm = dsh_hand_angle(R.arm_angle, hand)
    dsh_limb_place(S.arm, wx_, wy_, R.hose_z - 1, arm, 0)
    px, py = dsh_tex.point(dsh_tex.HOSE_GRIP, hand)
    local hx, hy = dsh_sprite_point(x, y, size, 0, px, py)
    dsh_limb_place(S.hose, hx, hy, R.hose_z - 1.5, dsh_hand_angle(R.hose_angle, hand), 0)
    return tip_x, tip_y
end

-- Every frame. cursor: the character's cursor on this station (see
-- dsh_cursor_world), nil when not working here
function dsh_rinse_update (dt, cursor)
    local S = dsh_rinse
    S.t = S.t + dt
    -- Free: the next dish from the queue (see flow.lua)
    if (S.phase == "empty" and S.take ~= nil)
    then
        local nd = S.take()
        if (nd ~= nil) then dsh_rinse_receive(nd) end
    end
    local d = S.dish

    if (S.phase == "enter")
    then
        local k = math.min(S.t / R.slide_in, 1)
        dsh_dish_place(d, S.from_x + (S.x - S.from_x) * ease_out(k), 0, 0)
        if (k >= 1) then set_phase(S, "work") end
    elseif (S.phase == "done")
    then
        if (S.t >= R.done_pause) then set_phase(S, "leave") end
    elseif (S.phase == "leave")
    then
        local k = math.min(S.t / R.slide_out, 1)
        dsh_dish_place(d, S.x + R.slide_dist * ease_in(k), 0, 0)
        if (k >= 1)
        then
            S.dish = nil
            set_phase(S, "empty")
            if (S.on_done ~= nil) then S.on_done(d) else dsh_dish_free(d) end
            d = nil
        end
    end

    -- The water hits under the cursor (on the dish's plane); the gun & the
    -- stream are on the gun's plane, under the cursor too
    local wx, wy, gx, gy
    if (cursor ~= nil)
    then
        wx, wy = dsh_cursor_world(cursor, 0)
        gx, gy = dsh_cursor_world(cursor, R.hose_z)
        if (wx == nil or gx == nil) then cursor = nil end
    end
    local held = cursor ~= nil and cursor.held
    -- (the water: a burst when it starts, then running)
    if (held and not S.spraying) then dsh_sfx("splash", dsh_sfx_volume("rinse")) end
    dsh_sfx_stream("rinse", "spray", held, dsh_sfx_volume("rinse"))
    S.spraying = held

    if (held)
    then
        -- Splash wherever it lands (the tub too)
        local top = (d ~= nil and dsh_dish_top(d) or 0) + 2
        S.drop_acc = S.drop_acc + C.splash.drops_per_second * dt
        while (S.drop_acc >= 1)
        do
            S.drop_acc = S.drop_acc - 1
            dsh_splash_drop(wx, wy, top + 1)
        end
        S.ring_t = S.ring_t - dt
        if (S.ring_t <= 0)
        then
            S.ring_t = C.splash.ring_every
            dsh_splash_ring(wx, wy, top)
        end
    else
        S.drop_acc, S.ring_t = 0, 0
    end

    -- On the dish: wets it along the way & washes the foam away
    if (held and S.phase == "work" and d ~= nil)
    then
        local u, v = dsh_dish_uv(d, wx, wy)
        if (dsh_dish_inside(d, u, v))
        then
            dsh_dish_paint(d, "wet", S.last_u, S.last_v, u, v)
            S.last_u, S.last_v = u, v
        else
            S.last_u, S.last_v = nil, nil
        end
        -- (foam hanging over the rim too)
        if (dsh_foam_wash(d, u, v, R.foam_radius) > 0)
        then
            dsh_sfx("pop", dsh_sfx_volume("rinse") * 0.7, C.sounds.pop_gap)
        end
        if (dsh_foam_count(d) == 0)
        then
            d.state = "rinsed"
            S.last_u, S.last_v = nil, nil
            set_phase(S, "done")
            dsh_sfx("done", dsh_sfx_volume("rinse"))
        end
    else
        S.last_u, S.last_v = nil, nil
    end

    -- Gun follows the cursor (resting aside without one), the stream from
    -- its nozzle to the impact
    local tx, ty
    if (cursor ~= nil)
    then
        tx, ty = gx, gy
    else
        tx, ty = S.x + C.dish_size * 0.55 * dsh_hand_sign(S.hand_side), -C.dish_size * 0.45
    end
    if (S.gun_x == nil) then S.gun_x, S.gun_y = tx, ty end
    local follow = 1 - math.exp(-dt * 30)
    S.gun_x = S.gun_x + (tx - S.gun_x) * follow
    S.gun_y = S.gun_y + (ty - S.gun_y) * follow
    local nx, ny = place_gun(S, S.gun_x, S.gun_y)
    -- (the core flickers a little: running water)
    local shown = held and 1 or 0
    dsh_limb_place(S.stream, nx, ny, R.hose_z - 2, S.stream_angle, 0)
    dsh_limb_place(S.stream_core, nx, ny, R.hose_z - 1.8, S.stream_angle, 0)
    S.stream.plane.alpha = shown
    S.stream_core.plane.alpha = shown * (0.7 + 0.3 * math.sin(time * 40))

    if (d ~= nil) then dsh_dish_update(d, dt) end
end
