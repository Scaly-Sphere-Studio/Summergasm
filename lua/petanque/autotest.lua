-- Scripted checks of the pétanque scene, for development: run the game with
--   SUMMERGASM_LUA="petanque_autotest='m1'" SUMMERGASM_SCENE=petanque
-- It plays throws by itself, prints "AUTOTEST ..." lines, takes screenshots
-- (screenshots/ of the working directory) and quits. Loaded by petanque.lua
-- (in its environment's globals) when petanque_autotest is set.

local test = petanque_autotest
local co
local elapsed = 0

local function log (fmt, ...)
    print("AUTOTEST " .. string.format(fmt, ...))
end
local function wait (seconds)
    local t = elapsed + seconds
    while (elapsed < t) do coroutine.yield() end
end
local function wait_settled (timeout)
    local t = elapsed + (timeout or 15)
    wait(0.1)
    while (not sim:isSettled() and elapsed < t) do coroutine.yield() end
    wait(0.2)
end
local function shot (name)
    log("screenshot %s", name)
    screenshot()
    coroutine.yield()
    coroutine.yield()
end
local function ball_pos (b)
    local x, y, z, vx, vy, vz, phase = sim:getBall(b.id)
    return x, y, z, phase
end
local function events_of (kind)
    local n = 0
    for _, e in ipairs(ptq.events) do if (e.type == kind) then n = n + 1 end end
    return n
end
local function check (cond, what)
    log("%s %s", cond and "PASS" or "FAIL", what)
end

local tests = {}

-- M1: rolling throws, stop, hit, out on a border, sphere planes
function tests.m1 ()
    local C = petanque_config
    ptq.autopilot = true
    terrain:fill(TerrainMap.DIRT)
    wait(1.0)
    shot("m1_start")
    -- Roll the boule to stop next to the cochonnet: speed from the prediction
    local b = ptq.current
    local cx, cy = ball_pos(cochonnet)
    local ox, oy = C.circle_x, C.circle_y
    local angle = math.deg(math.atan(cy - oy, cx - ox))
    local dist = math.sqrt((cx - ox) ^ 2 + (cy - oy) ^ 2) - 0.3
    local speed = sim:solveSpeed(ox, oy, b.r, angle, 0, dist, nil, "full")
    local _, _, _, sx, sy = sim:predict(ox, oy, b.r, angle, speed, 0, 0, nil, "full")
    log("throw 1: angle %.2f speed %.3f, predicted stop (%.3f, %.3f)", angle, speed, sx, sy)
    sim:throw(b.id, ox, oy, b.r, angle, speed, 0, 0)
    wait(0.5)
    shot("m1_rolling")
    wait_settled()
    local x, y, _, phase = ball_pos(b)
    log("throw 1 stopped at (%.3f, %.3f) phase %s, error %.3f m", x, y, phase,
        math.sqrt((x - sx) ^ 2 + (y - sy) ^ 2))
    check(phase == "rest", "boule rests after rolling")
    check(math.sqrt((x - sx) ^ 2 + (y - sy) ^ 2) < 0.05, "stop within 5 cm of the prediction (dirt, no noise)")
    log("distance boule-cochonnet %.3f m", sim:distance(b.id, cochonnet.id))
    shot("m1_stopped")

    -- Hit the cochonnet: moved close, straight at it, hard
    sim:place(cochonnet.id, ox + 1.5, oy)
    b = ptq_next_boule()
    local before_x, before_y = ball_pos(cochonnet)
    sim:throw(b.id, ox, oy, b.r, 0, 4, 0, 0)
    wait_settled()
    local after_x, after_y, _, cphase = ball_pos(cochonnet)
    local moved = after_x and math.sqrt((after_x - before_x) ^ 2 + (after_y - before_y) ^ 2) or 0
    log("cochonnet moved %.3f m, phase %s, hits %d", moved, cphase, events_of("hit"))
    check(events_of("hit") > 0 and (moved > 0.05 or cphase == "dead"), "boule knocks the cochonnet")
    shot("m1_hit")

    -- Into the near border: out of the game
    b = ptq_next_boule()
    local outs = events_of("out")
    sim:throw(b.id, ox, oy, b.r, -60, 6, 0, 0)
    wait_settled()
    local _, _, _, bphase = ball_pos(b)
    check(bphase == "dead" and events_of("out") > outs, "boule touching the border is out")
    wait(0.8)
    check(sim:getBall(b.id) == nil or balls[b.id] == nil or balls[b.id].fade <= 0, "dead boule faded out")
    shot("m1_out")
    log("done")
end

function tests.solver ()
    wait(0.5)
    local r = petanque_config.sim.boule_radius
    for _, v in ipairs({ 1, 2, 2.5, 3, 4, 6 }) do
        local _, lx, ly, sx, sy, out, landed = sim:predict(1, 0, r, 0, v, 0, 0, nil, "full")
        log("v %.2f -> stop (%.3f, %.3f) out %s landed %s", v, sx, sy, tostring(out), tostring(landed))
    end
    log("solve 5.7 -> %.3f", sim:solveSpeed(1, 0, r, 0, 0, 5.7, nil, "full"))
end

-- M2: materials change the roll; presets; live material edits
function tests.m2 ()
    local C = petanque_config
    ptq.autopilot = true
    sim:place(cochonnet.id, 9.3, 1.4)
    if (ptq.current ~= nil) then ptq_remove_ball(ptq.current) end
    ptq.current = nil
    local names = { [TerrainMap.DIRT] = "terre", [TerrainMap.GRAVEL] = "gravier",
        [TerrainMap.SAND] = "sable", [TerrainMap.GRASS] = "herbe" }
    local results = {}
    for _, mat in ipairs({ TerrainMap.DIRT, TerrainMap.GRAVEL, TerrainMap.SAND, TerrainMap.GRASS }) do
        terrain:fill(mat)
        local sum_x, sum_dev = 0, 0
        for k = 1, 4 do
            sim:seed(100 + k)
            local b = ptq_new_ball("boule", 1, 1)
            sim:throw(b.id, C.circle_x, 0, b.r, 0, 3.2, 0, 0)
            wait_settled()
            local x, y = ball_pos(b)
            sum_x = sum_x + (x - C.circle_x)
            sum_dev = sum_dev + math.abs(y)
            ptq_remove_ball(b)
        end
        results[mat] = { dist = sum_x / 4, dev = sum_dev / 4 }
        log("%s: mean distance %.2f m, mean lateral drift %.3f m", names[mat], results[mat].dist, results[mat].dev)
    end
    check(results[TerrainMap.SAND].dist < 0.6 * results[TerrainMap.DIRT].dist, "sand stops much sooner than dirt")
    check(results[TerrainMap.GRAVEL].dev > 2 * results[TerrainMap.DIRT].dev, "gravel wobbles more than dirt")
    check(results[TerrainMap.GRASS].dist < results[TerrainMap.DIRT].dist, "grass slower than dirt")
    -- Live edit: stickier dirt
    terrain:fill(TerrainMap.DIRT)
    terrain:setMaterial(TerrainMap.DIRT, { roll_friction = 0.2 })
    sim:seed(7)
    local b = ptq_new_ball("boule", 1, 1)
    sim:throw(b.id, C.circle_x, 0, b.r, 0, 3.2, 0, 0)
    wait_settled()
    local x = ball_pos(b)
    log("sticky dirt: distance %.2f m", x - C.circle_x)
    check(x - C.circle_x < 0.6 * results[TerrainMap.DIRT].dist, "setMaterial changes the roll live")
    ptq_remove_ball(b)
    terrain:setMaterial(TerrainMap.DIRT, { roll_friction = 0.06 })
    for i, p in ipairs(C.terrain_presets) do
        ptq_apply_preset(i, 3)
        wait(0.3)
        shot("m2_preset_" .. i)
    end
    log("done")
end

-- M3: flight & landing match the prediction, lofts, side view, steering
local function land_event (id)
    for _, e in ipairs(ptq.events) do
        if (e.type == "land" and e.id == id) then return e end
    end
end

function tests.m3 ()
    local C = petanque_config
    ptq.autopilot = true
    sim:place(cochonnet.id, 9.3, 1.4)
    if (ptq.current ~= nil) then ptq_remove_ball(ptq.current) end
    ptq.current = nil
    -- Preview while aiming
    terrain:fill(TerrainMap.DIRT)
    local b = ptq_new_ball("boule", 1, 1)
    ptq.current = b
    ptq_throw_ready(b)
    ptq_throw.loft = 2
    ptq_throw.forced = { power = 0.55, angle = 6 }
    wait(0.6)
    check(ptq_throw.preview ~= nil and ptq_throw.preview.landed, "aiming shows a landing preview")
    shot("m3_aiming")
    ptq_throw.forced = nil
    ptq_throw.aiming = false
    ptq_remove_ball(b)
    ptq.current = nil

    local stops = {}
    for loft = 1, #C.lofts do
        local ox, oy, oz = ptq_throw_origin(loft)
        terrain:fill(TerrainMap.DIRT)
        local speed = ptq_throw_speed(0.6, loft)
        local _, lx, ly = sim:predict(ox, oy, oz, 3, speed, C.lofts[loft].angle, 0, nil, "flight")
        b = ptq_new_ball("boule", 1, 1)
        ptq_throw_execute(b, 3, speed, loft, 0, false)
        if (loft == 3) then wait(0.7) shot("m3_flight_plombee") end
        wait_settled()
        local e = land_event(b.id)
        local x, y = ball_pos(b)
        local err = e and math.sqrt((e.x - lx) ^ 2 + (e.y - ly) ^ 2) or 99
        local roll = e and math.sqrt((x - e.x) ^ 2 + (y - e.y) ^ 2) or 0
        stops[loft] = roll
        log("%s: speed %.2f, landed (%.3f, %.3f) predicted (%.3f, %.3f) error %.4f m, rolled %.2f m after",
            C.lofts[loft].name, speed, e and e.x or 0, e and e.y or 0, lx, ly, err, roll)
        check(err < 0.01, C.lofts[loft].name .. " lands within 1 cm of the prediction")
        ptq_remove_ball(b)
    end
    check(stops[3] < 0.5 * stops[1], "plombée stops near its landing, roulette rolls far")

    -- Steering: same roulette, once steered left all along
    local function steered_throw (input)
        terrain:fill(TerrainMap.DIRT)
        sim:seed(1)
        local ball = ptq_new_ball("boule", 1, 1)
        ptq_throw_execute(ball, 0, ptq_throw_speed(0.55, 1), 1, 0, false)
        local t0, speed_half, auth_1, auth_19 = elapsed, nil, nil, nil
        while (sim:phase(ball.id) == "flight" or sim:phase(ball.id) == "rolling") do
            if (input ~= 0) then sim:steer(ball.id, input) end
            local dt_ = elapsed - t0
            if (speed_half == nil and dt_ >= 0.5)
            then
                local _, _, _, vx, vy, vz = sim:getBall(ball.id)
                speed_half = math.sqrt(vx * vx + vy * vy + vz * vz)
            end
            if (auth_1 == nil and dt_ >= 1.0) then auth_1 = sim:steerAuthority(ball.id) end
            if (auth_19 == nil and dt_ >= 1.9) then auth_19 = sim:steerAuthority(ball.id) end
            coroutine.yield()
        end
        local x, y = ball_pos(ball)
        ptq_remove_ball(ball)
        return x, y, speed_half or 0, auth_1 or -1, auth_19 or -1
    end
    local x0, y0, v0 = steered_throw(0)
    local x1, y1, v1, a1, a19 = steered_throw(1)
    log("unsteered stop (%.2f, %.2f), steered stop (%.2f, %.2f), speed at 0.5 s %.3f vs %.3f, authority 1 s %.2f, 1.9 s %.2f",
        x0, y0, x1, y1, v0, v1, a1, a19)
    check(y1 - y0 > 0.3, "steering bends the path (left)")
    check(math.abs(v1 - v0) / math.max(v0, 1e-3) < 0.03, "steering keeps the speed")
    check(a1 > 0 and a1 < 0.3, "steering authority fading at 1 s")
    check(a19 == 0 or a19 == -1, "no steering left after ~1.8 s")
    log("done")
end

-- M4: cochonnet view inset, growing on landing, zoom, back
function tests.m4 ()
    local C = petanque_config
    ptq.autopilot = true
    terrain:fill(TerrainMap.DIRT)
    sim:place(cochonnet.id, 6, 0.2)
    if (ptq.current ~= nil) then ptq_remove_ball(ptq.current) end
    ptq.current = nil
    wait(0.8)
    check(ptq_view.t == 0, "inset while nothing is thrown")
    shot("m4_inset")
    -- Demi-portée landing ~2 m short, rolling up to the cochonnet
    local loft = 2
    local ox, oy, oz = ptq_throw_origin(loft)
    local angle = math.deg(math.atan(0.2 - oy, 6 - ox))
    local dist = math.sqrt((6 - ox) ^ 2 + (0.2 - oy) ^ 2) - 0.25
    local speed = sim:solveSpeed(ox, oy, oz, angle, C.lofts[loft].angle, dist, nil, "full")
    local b = ptq_new_ball("boule", 1, 1)
    ptq.current = b
    ptq_throw_execute(b, angle, speed, loft, 0, false)
    local landed_t, max_t, min_dist = nil, 0, 99
    local t0 = elapsed
    while (not sim:isSettled() or elapsed - t0 < 0.3) do
        if (landed_t == nil and ptq_view.expanded) then landed_t = elapsed - t0 end
        max_t = math.max(max_t, ptq_view.t)
        if (ptq_view.expanded) then min_dist = math.min(min_dist, ptq_view.dist) end
        if (ptq_view.t > 0.99 and not ptq.shot_rolling) then ptq.shot_rolling = true shot("m4_expanded_rolling") end
        coroutine.yield()
    end
    log("view grew %.2f s after the throw, max t %.2f, closest camera %.2f m", landed_t or -1, max_t, min_dist)
    check(landed_t ~= nil and max_t > 0.99, "view covers the window after landing")
    check(min_dist < C.coch_view.dist_far * 0.6, "camera closes in near the cochonnet")
    local bx, by = ball_pos(b)
    local cx, cy = ball_pos(cochonnet)
    local ww, wh = window:getDimensions()
    local half = math.tan(math.rad(C.coch_view.fov / 2)) * ptq_view.dist * math.min(ww, wh) / math.sqrt(ww * ww + wh * wh)
    log("ball-cochonnet %.2f m, half view %.2f m", math.sqrt((bx - cx) ^ 2 + (by - cy) ^ 2), half)
    check(math.sqrt((bx - cx) ^ 2 + (by - cy) ^ 2) / 2 < half, "ball & cochonnet both in the view")
    wait(0.4)
    shot("m4_settled")
    wait(C.coch_view.hold + C.coch_view.expand_time + 0.4)
    check(ptq_view.t == 0 and not ptq_view.expanded, "view back to the inset after the hold")
    shot("m4_back")
    log("done")
end

-- M5: rules on scripted layouts (cochonnet at (6, 0))
function tests.m5_rules ()
    local C = petanque_config
    ptq.autopilot = true
    wait(0.3)
    G.state = "test"    -- the match waits
    terrain:fill(TerrainMap.DIRT)
    local rb, rc = petanque_config.sim.boule_radius, petanque_config.sim.cochonnet_radius
    local function set_left (a, b)
        for i, p in ipairs(G.teams[1].players) do p.boules_left = i <= a and 1 or 0 end
        for i, p in ipairs(G.teams[2].players) do p.boules_left = i <= b and 1 or 0 end
    end
    -- spec: { { team, gap to the cochonnet, angle (degrees) }, ... }
    local function layout (spec)
        for _, b in ipairs(G.boules) do if (balls[b.id] ~= nil) then ptq_remove_ball(b) end end
        G.boules = {}
        G.override = nil
        sim:place(cochonnet.id, 6, 0)
        for _, e in ipairs(spec) do
            local b = ptq_new_ball("boule", e[1], 1)
            local d = e[2] + rb + rc
            local a = math.rad(e[3] or (#G.boules * 47))
            sim:place(b.id, 6 + d * math.cos(a), d * math.sin(a))
            table.insert(G.boules, b)
        end
    end
    set_left(3, 3)
    layout({ { 1, 0.10, 180 }, { 2, 0.30, 90 } })
    G.last_team, G.tie_team = 2, nil
    check(ptq_who_holds_point(G) == 1, "A holds the point (0.10 vs 0.30)")
    check(ptq_next_team(G) == 2, "the team without the point throws (B)")
    G.last_team = 2
    check(ptq_next_team(G) == 2, "B keeps throwing until it takes the point back")
    set_left(3, 0)
    check(ptq_next_team(G) == 1, "B out of boules: A throws the rest")
    set_left(0, 0)
    check(ptq_next_team(G) == nil, "no boule left: mène over")
    set_left(3, 3)
    layout({ { 1, 0.20, 180 }, { 2, 0.20, 90 } })
    G.last_team, G.tie_team = 1, nil
    check(ptq_who_holds_point(G) == "tie", "equidistant: tie")
    check(ptq_next_team(G) == 1, "tie: the team that threw last throws again")
    G.last_team = 1
    check(ptq_next_team(G) == 2, "still tied: the other team (alternate)")
    layout({})
    G.last_team, G.tie_team = 1, nil
    check(ptq_next_team(G) == 2, "no boule on the court: the team that didn't throw last")
    layout({ { 1, 0.10, 180 }, { 1, 0.18, 120 }, { 1, 0.40, 60 }, { 2, 0.25, 0 }, { 2, 0.50, 240 } })
    local team, pts = ptq_score_mene(G)
    log("score example: team %s, %d points", tostring(team), pts)
    check(team == 1 and pts == 2, "A at 10, 18, 40 cm vs B's best 25 cm: A scores 2")
    shot("m5_layout_score")
    layout({ { 1, 0.10, 180 }, { 2, 0.05, 0 }, { 2, 0.30, 90 } })
    team, pts = ptq_score_mene(G)
    check(team == 2 and pts == 1, "B nearest with one boule: B scores 1")
    set_left(2, 1)
    check(ptq_score_dead_cochonnet(G) == nil, "dead cochonnet, both teams with boules: void")
    set_left(2, 0)
    team, pts = ptq_score_dead_cochonnet(G)
    check(team == 1 and pts == 2, "dead cochonnet, only A with 2 boules: A scores 2")
    -- Contests
    for _, p in ipairs(G.teams[1].players) do p.perks = {} end
    G.teams[2].players[3].perks = { "charisme" }
    G.longshots_used = { 0, 0 }
    local p, kind = ptq_contest_chance(G, 1, 0.01)
    check(kind == "window" and math.abs(p - 1 / 3) < 1e-6, string.format("gap 1 cm, no Charisme: %.1f%% (33.3%%)", p * 100))
    p, kind = ptq_contest_chance(G, 2, 0.01)
    check(kind == "window" and math.abs(p - 0.675) < 1e-6, string.format("gap 1 cm, Charisme: %.1f%% (67.5%%)", p * 100))
    p, kind = ptq_contest_chance(G, 2, 0.08)
    check(kind == "window", "Charisme widens the window to 10 cm (gap 8 cm)")
    p, kind = ptq_contest_chance(G, 1, 0.05)
    check(kind == "longshot" and p == 0.01, "outside the window: long shot 1%")
    p, kind = ptq_contest_chance(G, 2, 0.15)
    check(kind == "longshot" and p == 0.02, "long shot with Charisme: 2%")
    layout({ { 1, 0.10, 180 }, { 2, 0.25, 0 } })
    local sit = ptq_contest_situation(G)
    local won = ptq_resolve_contest(G, sit, function () return 0.5 end)
    check(not won and G.longshots_used[2] == 1, "long shot tried & lost (roll 0.5 vs 2%), spent")
    check(ptq_contest_chance(G, 2, 0.15) == nil, "long shot: once per game")
    layout({ { 1, 0.10, 180 }, { 2, 0.12, 0 } })
    sit = ptq_contest_situation(G)
    won = ptq_resolve_contest(G, sit, function () return 0.01 end)
    check(won and ptq_who_holds_point(G) == 2, "contest won: the point changes side")
    team, pts = ptq_score_mene(G)
    check(team == 2 and pts == 1, "won contest counts in the score")
    G.scores = { 13, 5 }
    check(ptq_is_match_over(G) == 1, "13 points: match over")
    G.scores = { 12, 12 }
    check(ptq_is_match_over(G) == nil, "12 - 12: match goes on")
    log("done")
end

-- M5: a whole match, AI against AI, fast
function tests.m5_match ()
    ptq.autopilot = true
    ptq_time_scale = 6
    math.randomseed(42)
    sim:seed(42)
    ptq_game_new({ ai_vs_ai = true, skip_intro = true })
    local t0 = elapsed
    local shot_hud = false
    while (G.state ~= "match_end" and elapsed - t0 < 900) do
        if (not shot_hud and G.state == "aim" and G.mene == 2) then shot_hud = true shot("m5_match_hud") end
        coroutine.yield()
    end
    log("match: %s after %.0f s, %d mènes, score %d - %d", G.state, elapsed - t0, G.mene, G.scores[1], G.scores[2])
    check(G.state == "match_end" and math.max(G.scores[1], G.scores[2]) >= 13, "match ends when a team reaches 13")
    wait(0.5)
    shot("m5_match_end")
    log("done")
end

-- M5: the player's turns (forced aims): cochonnet, a boule, thrower
-- choice, measure on demand
function tests.m5_human ()
    local C = petanque_config
    math.randomseed(7)
    ptq_game_new({ starting_team = 1, skip_intro = true })
    local function until_state (name, timeout)
        local t = elapsed + (timeout or 30)
        while (G.state ~= name and elapsed < t) do coroutine.yield() end
        return G.state == name
    end
    check(until_state("coch_aim"), "mène starts with the cochonnet throw")
    wait(0.3)
    check(ptq_throw.ready == cochonnet, "the player throws the cochonnet")
    ptq_throw.loft = 2
    local ox, oy, oz = ptq_throw_origin(2)
    local speed = sim:solveSpeed(ox, oy, oz, 0, C.lofts[2].angle, 6.5, nil, "full", "cochonnet")
    -- power for that speed
    local T = C.throw
    local power = ((speed - T.min_speed) / (C.lofts[2].max_speed - T.min_speed)) ^ (1 / T.curve)
    ptq_throw.forced = { power = power, angle = 0, release = true }
    check(until_state("aim", 20), "cochonnet valid, first boule's turn")
    check(G.thrower.team == 1 and ptq_throw.ready == G.ball, "the player's team throws the first boule")
    local before = G.thrower.player
    -- Tab: next player with boules
    G.selected[1] = nil
    local players = G.teams[1].players
    local next_p = before % 3 + 1
    G.thrower.player = next_p
    G.selected[1] = next_p
    check(G.thrower.player ~= before, "thrower changed")
    wait(0.3)
    shot("m5_human_aim")
    ptq_throw.loft = 1
    ptq_throw.forced = { power = 0.45, angle = 0, release = true }
    wait(0.2)
    check(players[next_p].boules_left == 1, "the chosen player spent a boule")
    check(until_state("choose", 20) or G.state == "aim", "turn passes after the throw settles")
    local t_end = elapsed + 60
    while (G.state ~= "aim" or G.thrower.team ~= 1) do
        if (elapsed > t_end) then break end
        coroutine.yield()
    end
    log("state %s, thrower team %s, throws %d", G.state, G.thrower and tostring(G.thrower.team) or "?", G.throws)
    check(G.throws >= 2, "the AI played in between")
    shot("m5_human_second")
    log("done")
end

-- M5b: intro (heads, arc, plasma), coin toss & its perks
function tests.m5b ()
    local C = petanque_config
    -- Toss odds by perks (100 tosses each, alternating calls)
    local function set_perks (p1, p2)
        for team, perks in ipairs({ p1, p2 }) do
            for i, p in ipairs(G.teams[team].players) do p.perks = (i == 3) and perks or {} end
        end
    end
    local function wins_of_1 ()
        local n = 0
        for k = 1, 100 do
            local w = ptq_coin_toss(G, k % 2 == 0 and "pile" or "face", math.random)
            if (w == 1) then n = n + 1 end
        end
        return n
    end
    math.randomseed(3)
    set_perks({ "chanceux" }, {})
    check(wins_of_1() == 100, "Chanceux (team 1): always wins the toss")
    set_perks({ "poissard" }, {})
    check(wins_of_1() == 0, "Poissard (team 1): always loses the toss")
    set_perks({}, { "chanceux" })
    check(wins_of_1() == 0, "Chanceux (team 2): team 1 always loses")
    set_perks({ "chanceux" }, { "poissard" })
    check(wins_of_1() == 100, "Chanceux vs Poissard agree: forced")
    set_perks({ "chanceux" }, { "chanceux" })
    local n = wins_of_1()
    log("both Chanceux: team 1 won %d / 100", n)
    check(n > 30 and n < 70, "both Chanceux cancel out: about 50/50")
    set_perks({ "poissard" }, { "poissard" })
    n = wins_of_1()
    log("both Poissard: team 1 won %d / 100", n)
    check(n > 30 and n < 70, "both Poissard cancel out: about 50/50")
    set_perks({}, {})
    n = wins_of_1()
    check(n > 30 and n < 70, "no perk: fair")
    local w, side = ptq_coin_toss(G, "pile", function () return 0.1 end)
    check(w == 1 and side == "pile", "the caller wins when the coin shows its call")

    -- The show, then the toss (forced call), Léa Chanceux in the player's team
    ptq_game_new({})
    G.teams[1].players[3].perks = { "chanceux" }
    G.teams[2].players[1].perks = {}
    check(G.state == "intro", "a new match starts with the intro")
    wait(1.4)
    shot("m5b_heads")
    wait(1.6)
    shot("m5b_arc_plasma")
    while (G.state == "intro" and not (ptq_intro_active() and C.intro.end_at < 0)) do
        if (G.timer > C.intro.end_at + 0.2) then break end
        coroutine.yield()
    end
    ptq_intro_forced_call = "pile"
    wait(0.8)
    shot("m5b_flip")
    local t = elapsed + 10
    while (G.state == "intro" and elapsed < t) do coroutine.yield() end
    ptq_intro_forced_call = nil
    log("toss done: starting team %d, state %s", G.starting_team or -1, G.state)
    check(G.starting_team == 1, "Chanceux team wins the toss")
    t = elapsed + 5
    while (G.state ~= "coch_aim" and elapsed < t) do coroutine.yield() end
    check(G.state == "coch_aim" and G.coch_team == 1, "the toss winner throws the cochonnet")
    -- Skip: a new match, Space at once
    ptq_game_new({})
    wait(0.5)
    log("done")
end

-- M6: the same throw with each power-up gives a different result
function tests.m6 ()
    local C = petanque_config
    ptq.autopilot = true
    wait(0.3)
    G.state = "test"
    if (ptq_intro_stop ~= nil) then ptq_intro_stop() end
    local loft, angle = 2, 2
    local function throw (key, side)
        terrain:fill(TerrainMap.GRAVEL)
        sim:place(cochonnet.id, 4.55, 0.42)
        sim:seed(11)
        local b = ptq_new_ball("boule", 1, 1)
        local speed = ptq_throw_speed(0.62, loft)
        ptq_throw_execute(b, angle, speed, loft, 0, false)
        local mods = key and ptq_powerup_mods(key, side) or nil
        if (mods ~= nil) then sim:setMods(b.id, mods) end
        wait_settled()
        local land
        for _, e in ipairs(ptq.events) do
            if (e.type == "land" and e.id == b.id) then land = e end
        end
        local x, y = ball_pos(b)
        local grass = land ~= nil and terrain:dominant(land.x, land.y) == TerrainMap.GRASS
        if (key == "gardener") then shot("m6_gardener") end
        ptq_remove_ball(b)
        return x, y, grass
    end
    local bx, by = throw(nil)
    log("baseline stop (%.3f, %.3f)", bx, by)
    for _, key in ipairs(C.powerup_pool) do
        local x, y, grass = throw(key, 1)
        local d = math.sqrt((x - bx) ^ 2 + (y - by) ^ 2)
        log("%-8s stop (%.3f, %.3f), %.3f m from the baseline%s", key, x, y, d, grass and ", grass at its landing" or "")
        if (key == "gardener")
        then
            check(grass, "gardener paints grass where it lands")
        elseif (key == "magnet")
        then
            local cx, cy = ball_pos(cochonnet)
            check(math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2) < math.sqrt((bx - cx) ^ 2 + (by - cy) ^ 2) - 0.03, "magnet pulls the boule toward the cochonnet")
        else
            check(d > 0.05, key .. " changes the result")
        end
        if (key == "curve")
        then
            local x2, y2 = throw(key, -1)
            check((y - by) * (y2 - by) < 0, "curve: Q / D bend to opposite sides")
        end
    end
    -- AI: picks its power-ups by situation
    G.teams[2].players[3].power, G.teams[2].players[3].power_used = "heavy", false
    local mods = ptq_ai_powerup(G, 2, "shoot", 3)
    check(mods ~= nil and mods.mass == 1.8 and G.teams[2].players[3].power_used, "AI uses Plomb to shoot")
    G.teams[2].players[1].power, G.teams[2].players[1].power_used = "heavy", false
    check(ptq_ai_powerup(G, 2, "point", 1) == nil, "AI keeps Plomb when pointing")
    log("done")
end

-- M7: the ground keeps the marks of the throws and they change later rolls
function tests.m7 ()
    local C = petanque_config
    ptq.autopilot = true
    wait(0.3)
    G.state = "test"
    if (ptq_intro_stop ~= nil) then ptq_intro_stop() end
    sim:place(cochonnet.id, 9.3, 1.4)
    local function roll (y0, speed)
        local b = ptq_new_ball("boule", 1, 1)
        sim:throw(b.id, C.circle_x, y0, b.r, 0, speed, 0, 0)
        wait_settled()
        local x, y = ball_pos(b)
        ptq_remove_ball(b)
        return x, y
    end
    -- Cost of a full recompose & of a crater's
    terrain:fill(TerrainMap.DIRT)
    terrain:update()
    local full_ms = terrain.update_ms
    terrain:stampCrater(5, 0, 0.09, 0.02, 0.22)
    terrain:update()
    local crater_ms = terrain.update_ms
    log("terrain:update full %.2f ms, after a crater %.2f ms", full_ms, crater_ms)
    check(crater_ms < full_ms and crater_ms < 4, "a crater recomposes only its rect (cheap)")

    -- A fresh crater deflects / slows a later boule rolling through it
    terrain:fill(TerrainMap.DIRT)
    local ax, ay = roll(0.04, 3.0)
    terrain:fill(TerrainMap.DIRT)
    terrain:stampCrater(3.5, 0.0, 0.09, 0.02, 0.22)
    local bx, by = roll(0.04, 3.0)
    log("roll on flat dirt stops (%.3f, %.3f), through a crater (%.3f, %.3f)", ax, ay, bx, by)
    check(math.abs(bx - ax) > 0.1 or math.abs(by - ay) > 0.03, "a crater deflects or slows the next boule")

    -- A plombée digs a crater where it lands, a roll leaves a trail
    terrain:fill(TerrainMap.DIRT)
    local b = ptq_new_ball("boule", 1, 1)
    ptq_throw_execute(b, 0, ptq_throw_speed(0.7, 3), 3, 0, false)
    local land
    while (land == nil and not sim:isSettled()) do
        for _, e in ipairs(ptq.events) do if (e.type == "land" and e.id == b.id) then land = e end end
        coroutine.yield()
    end
    wait_settled()
    local depth = land and terrain:height(land.x, land.y) or 0
    log("plombée landed at (%.2f, %.2f), ground there %.4f m", land and land.x or 0, land and land.y or 0, depth)
    check(depth < -0.004, "plombée leaves a crater")
    ptq_remove_ball(b)
    terrain:fill(TerrainMap.DIRT)
    roll(0, 2.5)
    check(terrain:disturbance(2.5, 0) > 0.01, "a rolling boule leaves a trail (disturbed ground)")
    -- Sand: the boule sinks in where it stops
    terrain:fill(TerrainMap.SAND)
    local sx, sy = roll(0, 2.0)
    log("sand: stopped at (%.2f, %.2f), ground %.4f m", sx, sy, terrain:height(sx, sy))
    check(terrain:height(sx, sy) < -0.001, "a boule stopping in sand sinks in")
    -- Healing
    terrain:fill(TerrainMap.DIRT)
    terrain:stampCrater(5, 0, 0.09, 0.02, 0.22)
    local h0 = terrain:height(5, 0)
    terrain:relax(1.0, 2.0)
    check(math.abs(terrain:height(5, 0)) < math.abs(h0) * 0.2, "relax heals the ground")

    -- Marks of a few throws
    ptq_apply_preset("Mixte", 5)
    for k = 1, 5 do
        local ball = ptq_new_ball("boule", 1 + k % 2, 1)
        ptq_throw_execute(ball, -6 + k * 2.5, ptq_throw_speed(0.55 + 0.05 * k, 1 + k % 3), 1 + k % 3, 0, false)
        wait_settled()
    end
    wait(C.coch_view.hold + C.coch_view.expand_time + 0.4)
    shot("m7_marks")
    log("done")
end

co = coroutine.create(tests[test] or function () log("unknown test %s", tostring(test)) end)

function petanque_autotest_step (dt)
    elapsed = elapsed + dt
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
