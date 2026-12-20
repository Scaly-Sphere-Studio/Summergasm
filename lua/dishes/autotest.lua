-- Scripted checks of the dishes scene, for development: run the game with
--   SUMMERGASM_LUA="dishes_autotest='m1'" SUMMERGASM_SCENE=dishes
-- It moves the cursor by itself (dsh_input_override: window pixels, the same
-- path as the mouse), prints "AUTOTEST ..." lines, takes screenshots
-- (screenshots/ of the working directory) and quits. Loaded by dishes.lua
-- when dishes_autotest is set.

local C = dishes_config
local test = dishes_autotest
local co
local elapsed = 0

local function log (fmt, ...)
    print("AUTOTEST " .. string.format(fmt, ...))
end
local function wait (seconds)
    local t = elapsed + seconds
    while (elapsed < t) do coroutine.yield() end
end
local function wait_until (cond, timeout)
    local t = elapsed + (timeout or 5)
    while (not cond() and elapsed < t) do coroutine.yield() end
    return cond()
end
local function shot (name)
    log("screenshot %s", name)
    screenshot()
    coroutine.yield()
    coroutine.yield()
end
local function check (cond, what)
    log("%s %s", cond and "PASS" or "FAIL", what)
end

-- Cursor (window pixels) over a world point, in the player's view
local function screen_of (x, y, z)
    return dsh_world_to_window(x, y, z)
end
local function cursor_at (x, y, held)
    local cx, cy = screen_of(x, y)
    dsh_input_override = { cx = cx, cy = cy, held = held }
end
local function release ()
    if (dsh_input_override ~= nil) then dsh_input_override.held = false end
end

-- Sweeps the dish of a station (dsh_wash, dsh_rinse) with the cursor held:
-- zigzag rows across its silhouette (width: share of each row's half
-- width), from v_from to v_to (uv), speed in uv per second. Stops when the
-- station is done with the dish.
local function sweep (S, v_from, v_to, speed, row_step, width)
    local d = S.dish
    local r = d.radius_uv
    local pts = {}
    local row = 0
    local v = v_from
    while (v <= v_to + 1e-6)
    do
        -- (the row's extent inside the dish's shape, widened by width)
        local lo, hi = nil, nil
        for k = 0, 64 do
            local u = k / 64
            if (dsh_dish_inside(d, u, v)) then lo = lo or u hi = u end
        end
        lo, hi = lo or 0.5, hi or 0.5
        local mid, half = (lo + hi) / 2, (hi - lo) / 2 * (width or 0.95) / 0.95
        local a, b = mid - half, mid + half
        if (row % 2 == 1) then a, b = b, a end
        table.insert(pts, { a, v })
        table.insert(pts, { b, v })
        row = row + 1
        v = v + row_step
    end
    local i, t = 1, 0
    while (i < #pts and S.phase == "work" and S.dish == d)
    do
        local p, q = pts[i], pts[i + 1]
        local len = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
        t = t + (len > 0 and speed * dt / len or 1)
        if (t >= 1) then t = 0 i = i + 1 end
        local u = p[1] + (q[1] - p[1]) * math.min(t, 1)
        local vv = p[2] + (q[2] - p[2]) * math.min(t, 1)
        local wx, wy = dsh_dish_world(d, u, vv)
        cursor_at(wx, wy, true)
        coroutine.yield()
    end
    release()
end
local function scrub (v_from, v_to, speed, row_step)
    sweep(dsh_wash, v_from, v_to, speed, row_step, 0.95)
end
-- Whole dish in the rinse, sweeping again while foam is left (3 times at most)
local function rinse_all (speed)
    local d = dsh_rinse.dish
    for pass = 1, 3 do
        if (dsh_rinse.phase ~= "work" or dsh_rinse.dish ~= d) then return end
        sweep(dsh_rinse, 0.5 - d.radius_uv, 0.5 + d.radius_uv, speed, 0.07, 1.05)
    end
end

-- Whole dish on the towel
local function wipe_all (speed)
    local d = dsh_dry.dish
    for pass = 1, 3 do
        if (dsh_dry.phase ~= "work" or dsh_dry.dish ~= d) then return end
        sweep(dsh_dry, 0.5 - d.radius_uv, 0.5 + d.radius_uv, speed, 0.07, 1.0)
    end
end

local function at (station)
    return dsh_view.station == station and dsh_view_settled()
end

-- Plays the rest of the round, 1 player, whatever the station: scrubs,
-- rinses, wipes. on_step(what, dish): after each step (screenshots)
local function play_round (on_step)
    local t = elapsed + C.dish_count * 40
    while (not dsh_round_over() and elapsed < t)
    do
        if (at("wash") and dsh_wash.phase == "work")
        then
            local dd = dsh_wash.dish
            scrub(0.5 - dd.radius_uv, 0.5 + dd.radius_uv, 6, 0.06)
            if (on_step ~= nil) then on_step("wash", dd) end
        elseif (at("rinse") and dsh_rinse.phase == "work")
        then
            local dd = dsh_rinse.dish
            rinse_all(6)
            if (on_step ~= nil) then on_step("rinse", dd) end
        elseif (at("dry") and dsh_dry.phase == "work")
        then
            local dd = dsh_dry.dish
            wipe_all(6)
            if (on_step ~= nil) then on_step("dry", dd) end
        else
            coroutine.yield()
        end
    end
    local R = dsh_round
    check(dsh_round_over(), "the round is over")
    check(R.washed == C.dish_count and R.rinsed == C.dish_count and R.dried == C.dish_count,
        string.format("the %d dishes went through the 3 stations", C.dish_count))
    wait(1)
    check(dsh_wash.dish == nil and dsh_wash.phase == "empty", "the sink is empty at the end")
    check(dsh_rinse.dish == nil and dsh_dry.dish == nil, "the rinse & the towel are empty at the end")
end

local tests = {}

-- M1: the wash station. A dish slides in, strokes outside don't count,
-- scrubbing cleans it & leaves foam on it, it leaves at done_at (its foam
-- with it), the next one comes; then the whole round.
function tests.m1 ()
    check(dsh_wash.phase == "enter" or dsh_wash.phase == "work", "a dish enters the sink at start")
    check(wait_until(function () return dsh_wash.phase == "work" end, 3), "the dish settles in the sink")
    local d = dsh_wash.dish
    log("dish 1: %s, %d cells", d.kind, d.grids.clean.valid)
    shot("m1_dirty")

    -- Held outside the dish (the sink's corner): nothing
    cursor_at(dsh_wash.x + C.dish_size * 0.62, C.dish_size * 0.55, true)
    wait(0.3)
    release()
    check(dsh_wash_coverage() == 0, "holding outside the dish cleans nothing")

    -- Not held over the dish: nothing
    local wx, wy = dsh_dish_world(d, 0.5, 0.5)
    cursor_at(wx, wy, false)
    wait(0.2)
    check(dsh_wash_coverage() == 0, "hovering cleans nothing")
    check(#d.foam == 0, "no foam before scrubbing")

    -- Half the dish
    scrub(0.5 - d.radius_uv, 0.5, 2.5, 0.07)
    local half = dsh_wash_coverage()
    log("half scrubbed: coverage %.2f, %d foam particles", half, #d.foam)
    check(half > 0.3 and half < C.wash.done_at, "scrubbing the top half cleans about half the dish")
    check(dsh_wash.phase == "work", "a half scrubbed dish stays")
    check(#d.foam > 3, "scrubbing leaves foam particles")
    local top = true
    for _, p in ipairs(d.foam) do
        if (not dsh_dish_inside(d, p.u, p.v)) then top = false end
    end
    check(top, "the foam stays on the dish")
    local foam_half = #d.foam
    shot("m1_half")

    -- The rest
    scrub(0.5, 0.5 + d.radius_uv, 2.5, 0.07)
    check(d.state == "scrubbed", "the dish is scrubbed")
    check(not d.layers.dirt.cleared, "the dirt left stays while the dish is in view")
    check(dsh_wash.phase == "done" or dsh_wash.phase == "leave", "the scrubbed dish leaves")
    log("dish 1 clean coverage %.2f, %d foam particles", dsh_dish_coverage(d, "clean"), #d.foam)
    check(#d.foam <= C.foam.max, "foam particles capped per dish")
    check(#d.foam > foam_half * 1.4, "the foam spreads over the second half too")
    local low = 0
    for _, p in ipairs(d.foam) do if (p.v > 0.5) then low = low + 1 end end
    log("foam on the bottom half: %d / %d", low, #d.foam)
    check(low >= #d.foam * 0.3, "foam over the whole dish, not bunched where scrubbing began")
    shot("m1_scrubbed")
    -- Leaving: the foam follows the dish
    wait(C.wash.done_pause + C.wash.slide_out * 0.5)
    local p1 = d.foam[1]
    check(p1 ~= nil and math.abs(p1.plane.translation.x - dsh_dish_world(d, p1.u, p1.v)) < 1,
        "the foam slides out with its dish")
    check(wait_until(function () return dsh_round.washed == 1 end, 3), "dish 1 counted as washed")
    check(dsh_rinse.dish == d, "dish 1 goes on to the rinse")
    check(d.layers.dirt.cleared and not d.layers.dirt.painter.revealed,
        "the dirt the sponge missed was cleared out of view, before the rinse")
    wait(0.2)
    check(dsh_wash.dish == nil, "1 player: no new dish in the sink while one is at the rinse")

    -- The whole round, faster
    wait_until(function () return dsh_rinse.phase == "work" and dsh_view_settled() end, 4)
    rinse_all(6)
    play_round(function (what, dd)
        if (what == "wash" and dd.kind == "glass" and dsh_round.washed == 4) then shot("m1_glass") end
    end)
    shot("m1_end")
    log("done")
end

-- M2: the rinse. The scrubbed dish & the camera slide to the rinse;
-- hovering or spraying beside the dish changes nothing on it (the water
-- still splashes); spraying washes the foam away & wets the dish; it leaves
-- once no foam is left & done_at is wet; the camera goes back to the sink
-- for the next dish; then the whole round.
function tests.m2 ()
    check(wait_until(function () return dsh_wash.phase == "work" end, 3), "dish 1 in the sink")
    local d = dsh_wash.dish
    scrub(0.5 - d.radius_uv, 0.5 + d.radius_uv, 6, 0.06)
    check(d.state == "scrubbed", "dish 1 scrubbed")
    local foam0 = #d.foam
    log("dish 1: %s, %d foam particles", d.kind, foam0)
    check(wait_until(function () return dsh_view.station == "rinse" end, 3), "the camera heads to the rinse")
    check(wait_until(function () return dsh_rinse.phase == "work" and dsh_view_settled() end, 3),
        "the dish & the camera arrive at the rinse")
    check(dsh_rinse.dish == d and math.abs(d.x - dsh_rinse.x) < 1, "the dish lies in the tub")
    check(math.abs(dsh_cam.position.x - dsh_rinse.x) < 1, "the camera looks at the rinse")
    check(dsh_foam_count(d) == foam0, "the foam came along")
    shot("m2_arrived")

    -- Hovering: nothing
    local wx, wy = dsh_dish_world(d, 0.5, 0.5)
    cursor_at(wx, wy, false)
    wait(0.2)
    check(dsh_rinse_coverage() == 0 and dsh_foam_count(d) == foam0, "hovering does nothing")
    check(dsh_rinse.stream.plane.alpha == 0, "no stream while not held")

    -- Spraying the tub, beside the dish: splashes only
    cursor_at(dsh_rinse.x + C.dish_size * 0.6, -C.dish_size * 0.55, true)
    wait(0.3)
    check(dsh_splash_count() > 5, "the water splashes where it lands")
    check(dsh_rinse.stream.plane.alpha > 0, "the stream shows while spraying")
    check(dsh_rinse_coverage() == 0 and dsh_foam_count(d) == foam0, "spraying beside the dish leaves it as it is")
    shot("m2_tub")
    release()
    wait(0.2)

    -- Top half
    sweep(dsh_rinse, 0.5 - d.radius_uv, 0.5, 2.5, 0.07, 1.05)
    local half_foam, half_wet = dsh_foam_count(d), dsh_rinse_coverage()
    log("half rinsed: %d foam left, wet %.2f", half_foam, half_wet)
    check(half_foam < foam0 * 0.75 and half_foam > 0, "rinsing the top half washes part of the foam away")
    check(half_wet > 0.3 and half_wet < 0.8, "rinsing the top half wets about half the dish")
    check(dsh_rinse.phase == "work", "a half rinsed dish stays")
    local low_left = true
    for _, p in ipairs(d.foam) do
        if (p.washed == nil and p.v < 0.5 - C.rinse.foam_radius) then low_left = false end
    end
    check(low_left, "the foam left is on the bottom half")
    shot("m2_half")

    -- The rest
    rinse_all(2.5)
    check(d.state == "rinsed", "the dish is rinsed")
    check(dsh_foam_count(d) == 0, "no foam left")
    log("dish 1 wet coverage %.2f", dsh_dish_coverage(d, "wet"))
    shot("m2_rinsed")
    check(wait_until(function () return dsh_round.rinsed == 1 end, 3), "dish 1 counted as rinsed")
    check(wait_until(function () return at("dry") and dsh_dry.dish == d end, 3),
        "the dish & the camera go on to the towel")

    local sprayed = false
    play_round(function (what, dd)
        if (what == "wash" and dsh_round.washed == 3 and not sprayed)
        then
            -- At the rinse, half way: the water running
            sprayed = true
            wait_until(function () return at("rinse") and dsh_rinse.phase == "work" end, 4)
            local g = dsh_rinse.dish
            sweep(dsh_rinse, 0.5 - g.radius_uv, 0.5, 6, 0.07, 1.05)
            local gx, gy = dsh_dish_world(g, 0.5, 0.62)
            cursor_at(gx, gy, true)
            wait(0.15)
            shot("m2_spraying")
            release()
        end
    end)
    shot("m2_end")
    log("done")
end

-- Hands: a left handed player. The sponge's arm & the gun (its arm, its
-- hose) on the left of the cursor, the stream toward it; back to the right.
function tests.hands ()
    dsh_set_player_hand("left")
    check(wait_until(function () return dsh_wash.phase == "work" end, 3), "dish 1 in the sink")
    local d = dsh_wash.dish
    local wx, wy = dsh_dish_world(d, 0.4, 0.45)
    cursor_at(wx, wy, false)
    wait(0.4)
    local hand = dsh_wash.hand.translation
    check(dsh_wash.hand_side == "left", "the sponge in the left hand")
    check(dsh_wash.arm.plane.translation.x < hand.x - 50, "left hand: the arm comes from the left")
    shot("hands_wash_left")
    scrub(0.5 - d.radius_uv, 0.5 + d.radius_uv, 6, 0.06)
    check(wait_until(function () return dsh_rinse.phase == "work" and dsh_view_settled() end, 4),
        "dish 1 at the rinse")
    local gx, gy = dsh_dish_world(d, 0.6, 0.5)
    cursor_at(gx, gy, true)
    wait(0.3)
    local gun = dsh_rinse.gun.translation
    check(dsh_rinse.hand_side == "left", "the gun in the left hand")
    check(gun.x < gx - 50, "left hand: the gun on the left of the water")
    check(dsh_rinse.hose.plane.translation.x < gun.x and dsh_rinse.arm.plane.translation.x < gun.x,
        "left hand: arm & hose from the left")
    shot("hands_rinse_left")
    -- Back to the right, live
    dsh_set_player_hand("right")
    wait(0.3)
    gun = dsh_rinse.gun.translation
    check(dsh_rinse.hand_side == "right" and gun.x > gx + 50, "switched back: the gun on the right")
    shot("hands_rinse_right")
    release()
    -- The towel in the left hand
    dsh_set_player_hand("left")
    rinse_all(6)
    check(wait_until(function () return at("dry") and dsh_dry.phase == "work" end, 4), "dish 1 on the towel")
    local tx, ty = dsh_dish_world(dsh_dry.dish, 0.6, 0.45)
    cursor_at(tx, ty, true)
    wait(0.3)
    check(dsh_dry.hand_side == "left" and dsh_dry.arm.plane.translation.x < dsh_dry.hand.translation.x - 50,
        "left hand: the towel's arm comes from the left")
    shot("hands_towel_left")
    release()
    log("done")
end

-- M3: the dry. The rinsed dish & the camera slide to the towel; hovering or
-- wiping beside the dish does nothing; wiping dries it; it stays until
-- done_at, then slides out, put away; the camera goes back to the sink;
-- then the whole round.
function tests.m3 ()
    local D = C.dry
    check(wait_until(function () return dsh_wash.phase == "work" end, 3), "dish 1 in the sink")
    local d = dsh_wash.dish
    scrub(0.5 - d.radius_uv, 0.5 + d.radius_uv, 6, 0.06)
    wait_until(function () return at("rinse") and dsh_rinse.phase == "work" end, 4)
    rinse_all(6)
    check(d.state == "rinsed" and dsh_foam_count(d) == 0, "rinsed: every bubble washed away")
    check(wait_until(function () return at("dry") and dsh_dry.phase == "work" end, 4),
        "the dish & the camera arrive at the towel")
    check(math.abs(d.x - dsh_dry.x) < 1 and math.abs(dsh_cam.position.x - dsh_dry.x) < 1,
        "the dish lies on the cloth, in view")
    shot("m3_wet")

    -- Hovering, wiping beside it: nothing
    local wx, wy = dsh_dish_world(d, 0.5, 0.5)
    cursor_at(wx, wy, false)
    wait(0.2)
    cursor_at(dsh_dry.x + C.dish_size * 0.62, -C.dish_size * 0.55, true)
    wait(0.3)
    release()
    check(dsh_dry_coverage() == 0, "hovering or wiping beside the dish dries nothing")

    -- Top half, then the rest
    sweep(dsh_dry, 0.5 - d.radius_uv, 0.5, 2.5, 0.07, 1.0)
    local half = dsh_dry_coverage()
    log("half wiped: dry %.2f", half)
    check(half > 0.3 and half < D.done_at, "wiping the top half dries about half the dish")
    check(dsh_dry.phase == "work", "a half dry dish stays")
    shot("m3_half")
    wipe_all(2.5)
    check(d.state == "dried", "the dish is dry")
    log("dish 1 dry coverage %.2f", dsh_dish_coverage(d, "dry"))
    check(dsh_dish_coverage(d, "dry") >= D.done_at, string.format("dry up to %d %%", D.done_at * 100))
    shot("m3_dry")
    check(wait_until(function () return dsh_round.dried == 1 end, 3), "dish 1 put away")
    check(dsh_ui.clear_depth_buffer == true, "the UI has its own depth (the scene's arms can't cut the piles)")
    check(dsh_dry.dish == nil, "the cloth is free")
    check(wait_until(function () return at("wash") end, 4), "the camera goes back to the sink")
    check(wait_until(function () return dsh_wash.phase == "work" and dsh_wash.dish ~= d end, 3),
        "dish 2 comes into the sink")

    play_round()
    shot("m3_end")
    log("done")
end

-- M4: the flow & the HUD. The dirty pile starts full, the right one
-- empty; a dish leaving for the sink flies off the left pile; 1 player: one
-- dish out at a time, the queues empty; each step reads 100 % once done
-- (coverage / done_at); a dish put away drops on the right pile; the timer
-- runs, stops at the end, the best time is kept.
function tests.m4 ()
    local n = C.dish_count
    local key = string.format("dishes_best_%dp_%d", dsh_mode, n)
    game.vars[key] = nil
    -- (the step's %: the player's panel label; the time: the status)
    local function status () coroutine.yield() return dsh_player.label.value or "" end

    check(wait_until(function () return dsh_wash.phase == "work" end, 3), "dish 1 in the sink")
    wait(C.hud.fly_time + 0.1)
    check(dsh_hud_dirty_count() == n and dsh_hud_clean_count() == 0,
        string.format("piles: the %d dirty, the one in the sink still counted; none put away", n))
    check(dsh_round.time > 0, "the timer runs")
    check(status():find("Propre : 0 %%") ~= nil, "the sink's step reads 0 %")
    shot("m4_start")

    -- Half scrubbed: the shown % is coverage / done_at
    local d = dsh_wash.dish
    scrub(0.5 - d.radius_uv, 0.5, 2.5, 0.07)
    local cov = dsh_wash_coverage()
    local shown = tonumber(status():match("Propre : (%d+) %%"))
    log("half: coverage %.3f, shown %s %%", cov, tostring(shown))
    check(shown == math.floor(cov / C.wash.done_at * 100), "shown = coverage / done_at")
    scrub(0.5, 0.5 + d.radius_uv, 2.5, 0.07)
    check(d.state == "scrubbed" and dsh_wash_coverage() < 1, "scrubbed below 100 % of the cells")
    check(status():find("Propre : 100 %%") ~= nil, "a scrubbed dish reads 100 %")
    wait(0.5)
    check(dsh_hud_dirty_count() == n, "1 player: scrubbed, it stays on the dirty pile")

    -- Rinse: 1 player, nothing else out
    check(wait_until(function () return at("rinse") and dsh_rinse.phase == "work" end, 4), "at the rinse")
    check(dsh_wash.dish == nil and #dsh_round.queues.rinse == 0 and #dsh_round.queues.dry == 0,
        "1 player: one dish out, the queues empty")
    check(dsh_hud_dirty_count() == n, "1 player: still on the dirty pile at the rinse")
    check(status():find("Rincé : 0 %%") ~= nil, "the rinse reads 0 % at first")
    rinse_all(6)
    check(status():find("Rincé : 100 %%") ~= nil, "every bubble gone: 100 %")

    -- Dry
    check(wait_until(function () return at("dry") and dsh_dry.phase == "work" end, 4), "at the towel")
    wipe_all(6)
    check(status():find("Sec : 100 %%") ~= nil, "a dry dish reads 100 %")
    check(wait_until(function () return dsh_round.dried == 1 end, 3), "dish 1 put away")
    check(wait_until(function () return dsh_hud_dirty_count() == n - 1 end, 2),
        "1 player: put away (its last step), it leaves the dirty pile")
    wait(C.hud.drop_time + 0.1)
    check(dsh_hud_clean_count() == 1, "it drops on the right pile")
    shot("m4_one_put_away")

    play_round()
    wait(C.hud.drop_time + 0.2)
    check(dsh_hud_dirty_count() == 0 and dsh_hud_clean_count() == n,
        string.format("piles at the end: none dirty, %d put away", n))
    local t_end = dsh_round.time
    wait(0.5)
    check(dsh_round.finished and dsh_round.time == t_end, "the timer stopped")
    coroutine.yield()
    local st = dsh_status.value or ""
    log("end: %s", st)
    check(st:find("Terminé") ~= nil, "the end shows the results")
    check(game.vars[key] == math.floor(t_end * 10 + 0.5), "the best time is kept")
    shot("m4_end")
    log("done")
end

-- M5: game modes (run with dishes_mode = 1, 2 or 3). The characters & the
-- panels match the mode (side by side, filling the window), each station
-- owned by its role's character, its hand theirs. The player only works its
-- own stations; the AI helpers work theirs by themselves; with helpers,
-- dishes are worked on at once (several out) and wait in the queues.
local watch = nil
function tests.m5 ()
    local m = dsh_mode
    local roles = C.modes[m].roles
    log("mode %d: %d characters", m, #dsh_actors)
    check(#dsh_actors == #roles and dsh_split == (#roles > 1), "the characters match the mode")
    wait(0.2)
    local ww, wh = window:getDimensions()
    local sum, x = 0, 0
    local tiled = true
    for _, a in ipairs(dsh_actors) do
        if (a.panel.x0 ~= x or a.panel.h ~= wh) then tiled = false end
        x = x + a.panel.w
        if (a.sub ~= nil and (a.sub.width ~= a.panel.w or a.sub.height ~= wh)) then tiled = false end
    end
    check(tiled and x == ww, "the panels fill the window side by side")
    check(dsh_status.plane.translation.z > 0 and dsh_hint.plane.translation.z > 0,
        "the time & the hint are over the panels")
    local owned = true
    for i, a in ipairs(dsh_actors) do
        for _, r in ipairs(roles[i]) do
            if (dsh_owner[r] ~= a) then owned = false end
        end
    end
    check(owned, "each station owned by its role's character")
    check(dsh_wash.hand_side == dsh_owner.wash.hand and dsh_rinse.hand_side == dsh_owner.rinse.hand
        and dsh_dry.hand_side == dsh_owner.dry.hand, "each station in its owner's hand")
    shot("m5_start")

    -- Stats over the round, every frame
    local stats = { flight = 0, queue = 0, ai_held = false, player_at = {}, shot_both = false,
        working = 0, hidden_ok = true, pile_ok = true, piled = 0, shot_pile = false }
    watch = function ()
        stats.flight = math.max(stats.flight, dsh_round_in_flight())
        stats.queue = math.max(stats.queue, #dsh_round.queues.rinse, #dsh_round.queues.dry)
        stats.player_at[dsh_view.station] = true
        for _, a in ipairs(dsh_actors) do
            if (a.ai and a.brain ~= nil and a.brain.dish ~= nil and a.brain.wait <= 0) then stats.ai_held = true end
        end
        -- Characters at work at once (screenshot: the first time 2 are)
        local working = 0
        for _, a in ipairs(dsh_actors) do
            local S = ({ wash = dsh_wash, rinse = dsh_rinse, dry = dsh_dry })[a.view.station]
            if (dsh_actor_owns(a, a.view.station) and S.phase == "work") then working = working + 1 end
        end
        stats.working = math.max(stats.working, working)
        if (not stats.shot_both and working >= 2)
        then
            stats.shot_both = true
            screenshot()
            log("screenshot m5_working")
        end
        -- Handed over: hidden, an icon in the pile between the panels
        for _, st in ipairs({ "rinse", "dry" }) do
            local prev = st == "rinse" and "wash" or "rinse"
            local q = dsh_round.queues[st]
            for _, d in ipairs(q) do
                if (d.hidden ~= dsh_round_handover(prev)) then stats.hidden_ok = false end
                if (d.hidden and d.base.alpha ~= 0) then stats.hidden_ok = false end
            end
            if (dsh_round_handover(prev))
            then
                stats.piled = math.max(stats.piled, #q)
                -- (icons may lag a frame behind the queue)
                if (math.abs(dsh_hud_queue_count(st) - #q) > 1) then stats.pile_ok = false end
                -- (screenshot once the icons faded in)
                if (#q > 0 and not stats.shot_pile)
                then
                    stats.pile_seen = stats.pile_seen or elapsed
                    if (elapsed - stats.pile_seen > 0.4)
                    then
                        stats.shot_pile = true
                        screenshot()
                        log("screenshot m5_pile")
                    end
                end
            end
        end
    end

    -- 2 characters: the helper slowed down, for dishes to pile up before
    -- the towel
    if (m == 2)
    then
        local K = {}
        for k, v in pairs(dsh_actors[2].skill or C.ai_default) do K[k] = v end
        K.speed = K.speed * 0.25
        dsh_actors[2].skill = K
    end

    -- The player plays its own stations only
    local mine = {}
    for _, r in ipairs(roles[1]) do mine[r] = true end
    local t = elapsed + C.dish_count * 60
    while (not dsh_round_over() and elapsed < t)
    do
        if (mine.wash and at("wash") and dsh_wash.phase == "work")
        then
            local dd = dsh_wash.dish
            scrub(0.5 - dd.radius_uv, 0.5 + dd.radius_uv, 6, 0.06)
        elseif (mine.rinse and at("rinse") and dsh_rinse.phase == "work")
        then
            rinse_all(6)
        elseif (mine.dry and at("dry") and dsh_dry.phase == "work")
        then
            wipe_all(6)
        else
            coroutine.yield()
        end
    end
    watch = nil
    local R = dsh_round
    log("round: %s, at most %d out, queues up to %d", dsh_format_time(R.time), stats.flight, stats.queue)
    check(dsh_round_over() and R.dried == C.dish_count, "the round is over, every dish put away")
    local only_mine = true
    for st in pairs(stats.player_at) do if (not mine[st]) then only_mine = false end end
    check(only_mine, "the player only went to its own stations")
    check(dsh_hud_dirty_count() == 0, "every dish left the dirty pile")
    if (#dsh_actors > 1)
    then
        check(stats.ai_held, "the helpers worked")
        check(stats.flight >= 2, "with helpers: several dishes out at once")
        check(stats.working >= 2, string.format("characters at work at once (up to %d)", stats.working))
        check(stats.piled >= 1, string.format("handed over dishes piled between the panels (up to %d)", stats.piled))
        check(stats.hidden_ok, "a handed over dish disappears from the panels while it waits")
        check(stats.pile_ok, "the piles between the panels follow the queues")
    else
        check(stats.flight == 1, "1 player: one dish out at a time")
    end
    wait(0.5)
    shot("m5_end")
    log("done")
end

-- Export: the placeholders as PNGs into resources/assets/dishes/
function tests.export ()
    wait(0.2)
    local n = dsh_export_assets(dishes_export_flip)
    log("exported %d textures", n)
    check(n > 0, "textures exported")
    log("done")
end

-- M6: the role bar (run in 2 or 3 player mode). A chibi per character
-- under its panel, a marker over the player's; idle characters fall asleep;
-- dragging the player's chibi doesn't scrub; dropped elsewhere nothing
-- changes; dropped on another chibi, the two swap stations: owners, hands &
-- sleeves follow, the panels slide to the stations' order, each one goes to
-- its new station; then the round, the player at its new stations.
function tests.m6 ()
    check(dsh_split, "split screen (run with dishes_mode = 2 or 3)")
    if (not dsh_split) then log("done") return end
    local ww, wh = window:getDimensions()
    local function to_window (x, y) return x + ww / 2, wh / 2 - y end
    check(#dsh_chibi.list == #dsh_actors, "a chibi per character")
    wait(0.3)
    local mine = dsh_chibi_of(dsh_player)
    local P = dsh_player.panel
    check(math.abs(mine.x - (-ww / 2 + P.x0 + P.w / 2)) < 2, "the player's chibi under its panel")
    check(dsh_chibi.marker.translation.y > mine.y and math.abs(dsh_chibi.marker.translation.x - mine.x) < 1,
        "the marker over the player's chibi")

    -- Idle helpers fall asleep, the player (a dish in the sink) stays awake
    check(wait_until(function () return dsh_wash.phase == "work" end, 3), "dish 1 in the sink")
    wait(C.chibi.sleep_after + 0.3)
    local helper = dsh_actors[#dsh_actors]
    check(dsh_chibi_of(helper).state == "sleep", "an idle helper's chibi is asleep")
    check(mine.state == "awake", "the player's (a dish to wash) is awake")
    shot("m6_sleeping")

    -- Dragging over the dish: no scrubbing; dropped on nothing: no change
    local cov = dsh_wash_coverage()
    local cx, cy = to_window(mine.x, mine.y)
    dsh_input_override = { cx = cx, cy = cy, held = true }
    wait(0.1)
    local d = dsh_wash.dish
    local dx, dy = dsh_world_to_window(d.x, d.y)
    dsh_input_override = { cx = dx, cy = dy, held = true }
    wait(0.3)
    check(dsh_wash_coverage() == cov, "dragging a chibi over the dish doesn't scrub")
    check(dsh_chibi.drag ~= nil, "the chibi follows the pointer")
    shot("m6_dragging")
    dsh_input_override = { cx = dx, cy = dy, held = false }
    wait(0.4)
    check(dsh_player.roles[1] == C.modes[dsh_mode].roles[1][1], "dropped on nothing: no swap")
    check(math.abs(mine.x - (-ww / 2 + P.x0 + P.w / 2)) < 3, "it goes back under its panel")

    -- Dropped on the last helper: swap
    local old_mine, old_helper = dsh_player.roles, helper.roles
    local x0_mine, x0_helper = dsh_player.panel.x0, helper.panel.x0
    local cam_helper = helper.cam.position.x
    cx, cy = to_window(mine.x, mine.y)
    dsh_input_override = { cx = cx, cy = cy, held = true }
    wait(0.1)
    local hc = dsh_chibi_of(helper)
    local hx, hy = to_window(hc.x, hc.y)
    dsh_input_override = { cx = hx, cy = hy, held = true }
    wait(0.25)
    dsh_input_override = { cx = hx, cy = hy, held = false }
    coroutine.yield()
    coroutine.yield()
    check(dsh_player.roles == old_helper and helper.roles == old_mine, "dropped on a helper: their stations swap")
    wait(0.05)
    check(dsh_player.panel.x0 == x0_helper and helper.panel.x0 == x0_mine,
        "the panels stay in place: each character in the other's")
    check(math.abs(dsh_player.cam.position.x - cam_helper) < 1, "the view stays: no camera travel")
    check((dsh_sfx_log.pick or 0) >= 2 and (dsh_sfx_log.drop or 0) >= 1 and (dsh_sfx_log.swap or 0) >= 1,
        "picking, dropping back & swapping chibis sound")
    check(dsh_sfx_volume(helper.roles[1]) == C.sounds.helper_volume and dsh_sfx_volume(dsh_player.roles[1]) == 1,
        "a helper's station is quieter than the player's")
    local ok = true
    for _, r in ipairs(dsh_player.roles) do if (dsh_owner[r] ~= dsh_player) then ok = false end end
    for _, r in ipairs(helper.roles) do if (dsh_owner[r] ~= helper) then ok = false end end
    check(ok, "the stations' owners follow")
    check(dsh_wash.hand_side == dsh_owner.wash.hand and dsh_wash.who == dsh_owner.wash.index
        and dsh_dry.hand_side == dsh_owner.dry.hand and dsh_dry.who == dsh_owner.dry.index,
        "the hands & arms follow their owners")
    check(dsh_view.station == dsh_player.roles[1] and dsh_actor_settled(dsh_player),
        "the player is at once at its new station (nothing travels)")
    shot("m6_swapping")
    wait(C.chibi.swap_time * 2)
    local ordered = true
    local step_of = { wash = 1, rinse = 2, dry = 3 }
    for _, a in ipairs(dsh_actors) do
        for _, b in ipairs(dsh_actors) do
            if (step_of[a.roles[1]] < step_of[b.roles[1]] and a.panel.x0 >= b.panel.x0) then ordered = false end
        end
    end
    check(ordered, "the panels slid back into the stations' order")
    check(math.abs(dsh_chibi_of(dsh_player).x - (-ww / 2 + dsh_player.panel.x0 + dsh_player.panel.w / 2)) < 3,
        "the player's chibi follows its panel")
    shot("m6_swapped")
    log("player now: %s", table.concat(dsh_player.roles, ", "))

    -- The round, the player at its own (new) stations
    release()
    local t = elapsed + C.dish_count * 60
    while (not dsh_round_over() and elapsed < t)
    do
        local mine_st = {}
        for _, r in ipairs(dsh_player.roles) do mine_st[r] = true end
        if (mine_st.wash and at("wash") and dsh_wash.phase == "work")
        then
            local dd = dsh_wash.dish
            scrub(0.5 - dd.radius_uv, 0.5 + dd.radius_uv, 6, 0.06)
        elseif (mine_st.rinse and at("rinse") and dsh_rinse.phase == "work")
        then
            rinse_all(6)
        elseif (mine_st.dry and at("dry") and dsh_dry.phase == "work")
        then
            wipe_all(6)
        else
            coroutine.yield()
        end
    end
    check(dsh_round_over(), "the round is over after the swap")
    wait(0.5)
    shot("m6_end")
    log("done")
end

-- M7: sounds & the story's hooks. Every sound's files are in the assets;
-- a round plays the scrubbing, the foam's pops, the water, the towel, the
-- slides, the chimes, the clinks & the finish; the story's
-- dishes_on_finished gets the result, game.vars the time.
function tests.m7 ()
    local files = {}
    for _, f in ipairs(list_assets("dishes/sounds")) do files[f] = true end
    local missing = {}
    for name, e in pairs(C.sounds.list) do
        for _, f in ipairs(e.files) do
            if (not files[f]) then table.insert(missing, f) end
        end
    end
    check(#missing == 0, "every sound file is in resources/assets/dishes/sounds/ " .. table.concat(missing, " "))
    local got = nil
    dishes_on_finished = function (result) got = result end
    play_round()
    check(got == nil, "the story isn't told before the finish popup is closed")
    check(wait_until(function () return dsh_finish.shown and dsh_finish.age > C.finish.pop_time end, 3),
        "the finish popup shows")
    shot("m7_finish")
    -- Closed with its button: pressed & released over it
    local bx, by = dsh_finish_button_window()
    dsh_input_override = { cx = bx, cy = by, held = true }
    wait(0.1)
    dsh_input_override = { cx = bx, cy = by, held = false }
    wait(0.1)
    check(dsh_finish.closed, "its button closes it")
    local L = dsh_sfx_log
    local parts = {}
    for _, n in ipairs({ "scrub", "pop", "splash", "spray", "towel", "slide", "done", "clink", "finish" }) do
        table.insert(parts, string.format("%s %d", n, L[n] or 0))
        check((L[n] or 0) > 0, "the round plays " .. n)
    end
    log("sounds: %s", table.concat(parts, ", "))
    check(got ~= nil and math.abs(got.time - dsh_round.time) < 1e-6 and got.count == C.dish_count,
        "closing it: the story's dishes_on_finished gets the result (else: the menu)")
    check(game.vars.dishes_last_time == math.floor(dsh_round.time * 10 + 0.5), "game.vars keeps the time")
    log("done")
end

-- Finish without a story: closing the popup goes back to the menu (the
-- scene unloads: watch the log for the menu loading)
function tests.finish_menu ()
    dishes_on_finished = nil
    play_round()
    wait_until(function () return dsh_finish.shown and dsh_finish.age > C.finish.pop_time end, 3)
    log("closing the popup")
    local bx, by = dsh_finish_button_window()
    dsh_input_override = { cx = bx, cy = by, held = true }
    wait(0.1)
    dsh_input_override = { cx = bx, cy = by, held = false }
    wait(0.5)
    log("still here: FAIL")
end

co = coroutine.create(tests[test] or function () log("unknown test %s", tostring(test)) end)

function dishes_autotest_step (dt_)
    elapsed = elapsed + dt_
    if (watch ~= nil) then watch() end
    if (co == nil) then return end
    local ok, err = coroutine.resume(co)
    if (not ok)
    then
        log("ERROR %s", tostring(err))
        co = nil
        quit()
    elseif (coroutine.status(co) == "dead")
    then
        co = nil
        quit()
    end
end
