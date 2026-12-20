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
    -- Sampled during the knock: the camera stays on the cochonnet's old spot, unzoomed
    local knock_t = elapsed + 15
    local froze, zoomed_after = false, false
    wait(0.1)
    while (not sim:isSettled() and elapsed < knock_t) do
        coroutine.yield()
        if (ptq_view.frozen ~= nil) then froze = true end
        if (froze and ptq_view.expanded) then zoomed_after = true end
    end
    wait(0.2)
    local after_x, after_y, _, cphase = ball_pos(cochonnet)
    local moved = after_x and math.sqrt((after_x - before_x) ^ 2 + (after_y - before_y) ^ 2) or 0
    log("cochonnet moved %.3f m, phase %s, hits %d", moved, cphase, events_of("hit"))
    check(events_of("hit") > 0 and (moved > 0.05 or cphase == "dead"), "boule knocks the cochonnet")
    check(froze and not zoomed_after, "camera holds the cochonnet's old spot and unzooms after a knock")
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
    check(results[TerrainMap.GRASS].dist > results[TerrainMap.DIRT].dist, "grass slides a little: rolls farther than dirt")
    -- Live edit: stickier dirt
    terrain:fill(TerrainMap.DIRT)
    terrain:setMaterial(TerrainMap.DIRT, { roll_friction = 0.3 })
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
    local landed_t, max_t, min_radius = nil, 0, 99
    local t0 = elapsed
    -- (until settled, and the close-up done growing if it started)
    while (not sim:isSettled() or elapsed - t0 < 0.3 or (ptq_view.expanded and ptq_view.t < 1 and elapsed - t0 < 10)) do
        if (landed_t == nil and ptq_view.expanded) then landed_t = elapsed - t0 end
        max_t = math.max(max_t, ptq_view.t)
        if (ptq_view.expanded) then min_radius = math.min(min_radius, ptq_view.radius) end
        if (ptq_view.t > 0.99 and not ptq.shot_rolling) then ptq.shot_rolling = true shot("m4_expanded_rolling") end
        coroutine.yield()
    end
    log("view grew %.2f s after the throw, max t %.2f, smallest radius %.2f m", landed_t or -1, max_t, min_radius)
    check(landed_t ~= nil and max_t > 0.99, "view covers the window when the boule ends near")
    check(math.abs(min_radius - C.coch_view.radius_close) < 0.05, "camera closes in to the close-up radius")
    local bx, by = ball_pos(b)
    local cx, cy = ball_pos(cochonnet)
    log("ball-cochonnet %.2f m, camera on (%.2f, %.2f)", math.sqrt((bx - cx) ^ 2 + (by - cy) ^ 2), ptq_view.tx, ptq_view.ty)
    check(math.abs(ptq_view.tx - cx) < 0.02 and math.abs(ptq_view.ty - cy) < 0.02, "centered on the cochonnet away from the borders")
    wait(0.4)
    shot("m4_settled")
    wait(C.coch_view.hold + C.coch_view.expand_time + 0.4)
    check(ptq_view.t == 0 and not ptq_view.expanded, "view back to the inset after the hold")
    shot("m4_back")

    -- A boule stopping 2 m short: no close-up
    ptq_remove_ball(b)
    dist = math.sqrt((6 - ox) ^ 2 + (0.2 - oy) ^ 2) - 2
    speed = sim:solveSpeed(ox, oy, oz, angle, C.lofts[loft].angle, dist, nil, "full")
    b = ptq_new_ball("boule", 1, 1)
    ptq.current = b
    ptq_throw_execute(b, angle, speed, loft, 0, false)
    local grew = false
    t0 = elapsed
    while (not sim:isSettled() or elapsed - t0 < 0.3) do
        grew = grew or ptq_view.expanded
        coroutine.yield()
    end
    check(not grew, "no close-up when the boule stops far from the cochonnet")

    -- Cochonnet near a border: the close-up stays on the court, off center
    ptq_remove_ball(b)
    sim:place(cochonnet.id, 6, C.court_y / 2 - 0.1)
    wait(0.2)
    ptq_view_follow(cochonnet)
    ptq_view.hold = 99
    wait(C.coch_view.expand_time + 1.5)
    local ww, wh = window:getDimensions()
    local half_y = C.coch_view.radius_close * wh / math.min(ww, wh)
    log("cochonnet y %.2f, camera y %.2f, half view %.2f", C.court_y / 2 - 0.1, ptq_view.ty, half_y)
    check(ptq_view.ty + half_y <= C.court_y / 2 + C.coch_view.border_margin + 0.02, "view stays on the court near a border")
    check(ptq_view.t == 1 and ptq_view.ty < C.court_y / 2 - 0.1 - 0.1, "off center toward the court")
    shot("m4_border")
    ptq_view.hold = 0
    wait(C.coch_view.hold + C.coch_view.expand_time + 0.4)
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
    for _, p in ipairs(G.teams[2].players) do p.leader = (p == G.teams[2].players[3]) end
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
    -- Perceived order: hidden dice for close boules, truth for far ones
    G.override, G.measured = nil, false
    local right, trials = 0, 400
    for _ = 1, trials do
        layout({ { 1, 0.20, 180 }, { 2, 0.21, 0 } })
        G.percv = {}
        if (ptq_ranking(G, true)[1].team == 1) then right = right + 1 end
    end
    check(right > trials * 0.7 and right < trials * 0.9,
        string.format("close pair (20 vs 21 cm): perceived right %d/%d (about 80%%)", right, trials))
    right = 0
    for _ = 1, trials do
        layout({ { 1, 0.20, 180 }, { 2, 0.40, 0 } })
        G.percv = {}
        if (ptq_ranking(G, true)[1].team == 1) then right = right + 1 end
    end
    check(right == trials, "far pair (20 vs 40 cm): always the true order")
    layout({ { 1, 0.20, 180 }, { 2, 0.21, 0 } })
    local first = ptq_ranking(G, true)[1].team
    local stable = true
    for _ = 1, 20 do if (ptq_ranking(G, true)[1].team ~= first) then stable = false end end
    check(stable, "the look of a pair is kept until a ball moves")
    local wrong = 0
    for _ = 1, 100 do
        layout({ { 1, 0.20, 180 }, { 2, 0.21, 0 } })
        G.percv, G.measured = {}, true
        if (ptq_ranking(G, true)[1].team ~= 1) then wrong = wrong + 1 end
    end
    check(wrong == 0, "measured: the true order")
    G.measured = false
    -- The cord reveals a pair for good
    local revealed_ok = true
    for _ = 1, 50 do
        layout({ { 1, 0.20, 180 }, { 2, 0.21, 0 } })
        G.percv = {}
        ptq_reveal_pair(G, G.boules[1], G.boules[2])
        if (ptq_ranking(G, true)[1].team ~= 1) then revealed_ok = false end
    end
    check(revealed_ok, "a measured pair is in its true order")
    layout({ { 1, 0.20, 180 }, { 2, 0.21, 0 } })
    check(ptq_reveal_pair(G, G.boules[1], G.boules[2]) == false, "cord from the nearer boule: the other doesn't touch")
    check(ptq_reveal_pair(G, G.boules[2], G.boules[1]) == true, "cord from the farther boule: the other touches")
    -- Contest against a tied boule: once per boule, counted boules are gone
    G.contested, G.override, G.percv = {}, nil, {}
    layout({ { 1, 0.10, 180 }, { 1, 0.30, 120 }, { 2, 0.35, 0 } })
    local tsit = ptq_tied_situation(G, G.boules[2])
    check(tsit ~= nil and tsit.team == 2 and tsit.over == G.boules[2] and tsit.ball == G.boules[3], "tied boule 2 (A, 30 cm) is challenged by B's boule")
    G.contested[G.boules[3].id] = true
    check(ptq_tied_situation(G, G.boules[2]) == nil, "a boule that was contested can't be contested again")
    G.boules[1].counted = true
    check(ptq_ranking(G, true)[1].ball == G.boules[2], "a counted boule has left the ranking")
    G.boules[1].counted = nil
    -- Disagreement in the count: charisma check, no measuring
    G.contested, G.longshots_used, G.override = {}, { 0, 0 }, nil
    layout({ { 1, 0.10, 180 }, { 2, 0.12, 0 } })
    local pc, pk = ptq_pick_contest_chance(G, 1, G.boules[1], G.boules[2])
    check(pk == "callout" and math.abs(pc - 0.6) < 1e-6, "picking the truly nearer boule: callout, 60%")
    pc, pk = ptq_pick_contest_chance(G, 2, G.boules[2], G.boules[1])
    check(pk == "window" and pc > 0, "picking a farther boule 2 cm behind: a chance in the window")
    G.contested[G.boules[1].id] = true
    check(ptq_pick_contest_chance(G, 1, G.boules[1], G.boules[2]) == nil, "once per boule: no second contest")
    G.contested = {}
    local pick, bluffed = ptq_ai_pick(G, 2, function () return 0 end)
    check(pick == G.boules[2] and bluffed, "AI bluffs only when its roll is under the bluff chance (claims its own boule)")
    pick, bluffed = ptq_ai_pick(G, 2, function () return 0.5 end)
    check(pick == G.boules[1] and not bluffed, "AI is honest otherwise: the boule it sees nearest")
    -- Count: leader's boules in the perceived order, up to the first of the other
    layout({ { 1, 0.10, 180 }, { 1, 0.30, 120 }, { 2, 0.60, 0 }, { 1, 0.90, 60 } })
    local plan = ptq_count_plan(G)
    check(plan ~= nil and plan.team == 1 and #plan.steps == 2 and plan.trailer.team == 2, "count: A's two boules, then B's")
    local csit = ptq_count_situation(G, plan, 2)
    check(csit.team == 2 and csit.gap > 0.29 and csit.gap < 0.31, "count contest of step 2: B's boule 30 cm behind")
    layout({ { 1, 0.20, 180 }, { 2, 0.20, 0 } })
    check(ptq_count_plan(G) == nil, "count: a tie has nothing to count")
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

-- Boule icons under the team names & the red crosses: the player's first
-- boule goes out (sideways), then the AI plays
function tests.m5_out ()
    local C = petanque_config
    math.randomseed(7)
    ptq_game_new({ starting_team = 1, skip_intro = true })
    local function until_state (name, timeout)
        local t = elapsed + (timeout or 30)
        while (G.state ~= name and elapsed < t) do coroutine.yield() end
        return G.state == name
    end
    until_state("coch_aim")
    wait(0.3)
    ptq_throw.loft = 2
    local ox, oy, oz = ptq_throw_origin(2)
    local speed = sim:solveSpeed(ox, oy, oz, 0, C.lofts[2].angle, 6.5, nil, "full", "cochonnet")
    local T = C.throw
    local power = ((speed - T.min_speed) / (C.lofts[2].max_speed - T.min_speed)) ^ (1 / T.curve)
    ptq_throw.forced = { power = power, angle = 0, release = true }
    until_state("aim", 20)
    wait(0.3)
    ptq_throw.loft = 1
    ptq_throw.forced = { power = 1, angle = 70, release = true }
    wait(3)
    local dead = 0
    for _, b in ipairs(G.boules) do if (b.dead) then dead = dead + 1 end end
    check(dead == 1, "the boule that touched the border is dead")
    shot("m8_out")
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

-- Rolling through the materials (Carte: gravel, sand, dirt, grass along x):
-- a roulette crosses the sand at full power, a lob landing in sand dies
-- there, one landing on grass rolls on
function tests.roll_materials ()
    local C = petanque_config
    ptq.autopilot = true
    local function predict (loft, power)
        local ox, oy, oz = ptq_throw_origin(loft)
        local _, lx, ly, sx, sy, out, landed = sim:predict(ox, oy, oz, 0, ptq_throw_speed(power, loft), C.lofts[loft].angle, 0, nil, "full")
        return lx, sx, out
    end
    for _, turned in ipairs({ false, true }) do
        ptq_apply_preset("Carte", 1)
        while (ptq_terrain_pending()) do coroutine.yield() end
        if (turned) then terrain:turn() end
        local name = turned and "grass/dirt/sand/gravel" or "gravel/sand/dirt/grass"
        local row, far, mono, last = {}, 0, true, 0
        for p = 0.3, 1.001, 0.05 do
            local lx, sx, out = predict(1, p)
            local d = out and 99 or sx - C.circle_x
            row[#row + 1] = string.format("%.2f:%.1f", p, d)
            if (not out) then far = math.max(far, d) end
            if (d < last - 0.3) then mono = false end
            last = d
        end
        log("roulette %s: %s", name, table.concat(row, " "))
        check(far > 7, "roulette reaches past 7 m (" .. name .. ")")
        check(mono, "roulette goes farther with more power (" .. name .. ")")
        -- Demi-portée landing in the sand strip (2.5-5 m, or 5-7.5 turned)
        local target = turned and 6.2 or 3.7
        local best
        for p = 0.2, 1.0, 0.01 do
            local lx, sx = predict(2, p)
            if (best == nil and lx >= target) then best = { lx, sx } end
        end
        if (best ~= nil)
        then
            log("demi-portée into the sand: lands %.2f, stops %.2f", best[1], best[2])
            check(best[2] - best[1] < 0.35, "a lob landing in sand almost stops (" .. name .. ")")
        end
    end
    -- Grass: landing on it, the boule rolls on (vs sand)
    ptq_apply_preset("Carte", 1)
    while (ptq_terrain_pending()) do coroutine.yield() end
    local best
    for p = 0.2, 1.0, 0.01 do
        local lx, sx = predict(2, p)
        if (best == nil and lx >= 7.8) then best = { lx, sx } end
    end
    log("demi-portée onto the grass: lands %.2f, stops %.2f", best[1], best[2])
    check(best[2] - best[1] > 0.4, "a lob landing on grass rolls on")
    log("done")
end

-- Impacts (demi-portée vs plombée, dirt vs sand), a demi-portée rolling a
-- little out of the sand, the smudge between mènes
function tests.impacts ()
    local C = petanque_config
    ptq.autopilot = true
    if (ptq.current ~= nil) then ptq_remove_ball(ptq.current) end
    ptq.current = nil
    sim:place(cochonnet.id, 9.5, 1.5)
    -- Throws loft at a landing ~4 m out, on a flat court of mat; returns
    -- the dent's depth at the landing, landing & stop x
    local function throw_on (mat, loft)
        terrain:fill(mat)
        local ox, oy, oz = ptq_throw_origin(loft)
        local speed
        for s = 2, 12, 0.02 do
            local _, lx = sim:predict(ox, oy, oz, 0, s, C.lofts[loft].angle, 0, nil, "flight")
            if (lx >= 5) then speed = s break end
        end
        local _, lx, _, sx = sim:predict(ox, oy, oz, 0, speed, C.lofts[loft].angle, 0, nil, "full")
        local b = ptq_new_ball("boule", 1, 1)
        sim:throw(b.id, ox, oy, oz, 0, speed, C.lofts[loft].angle, 0)
        wait_settled()
        local bx = ball_pos(b)
        local depth = -terrain:height(lx, 0)
        ptq_remove_ball(b)
        return depth, lx, bx, sx
    end
    local d = {}
    for _, mat in ipairs({ "DIRT", "SAND" }) do
        for _, loft in ipairs({ 2, 3 }) do
            local depth, lx, bx, sx = throw_on(TerrainMap[mat], loft)
            d[mat .. loft] = { depth = depth, roll = bx - lx }
            log("%s %s: dent %.1f mm, lands %.2f, stops %.2f (predicted %.2f)", mat, C.lofts[loft].name, depth * 1000, lx, bx, sx)
            check(math.abs(bx - sx) < 0.1, "stops where predicted (" .. mat .. " " .. C.lofts[loft].name .. ")")
        end
    end
    check(d.DIRT2.depth < d.DIRT3.depth and d.SAND2.depth < d.SAND3.depth, "a demi-portée digs less than a plombée")
    check(d.DIRT2.depth < d.SAND2.depth and d.DIRT3.depth < d.SAND3.depth, "dirt dents less than sand")
    check(d.SAND2.roll > 0.1 and d.SAND2.roll < 0.6, "a demi-portée rolls a little out of the sand")
    check(d.SAND3.roll < 0.15, "a plombée stays where it lands in sand")

    -- A dent deflects a boule rolling past its side
    terrain:fill(TerrainMap.DIRT)
    local ox, oy, oz = ptq_throw_origin(1)
    local _, _, _, _, sy0 = sim:predict(ox, oy, oz, 0, 4, C.lofts[1].angle, 0, nil, "full")
    terrain:stampCrater(4, 0.06, 0.09, 0.012, 0.22)
    local _, _, _, _, sy1 = sim:predict(ox, oy, oz, 0, 4, C.lofts[1].angle, 0, nil, "full")
    log("roll past a dent: lateral %.3f -> %.3f m", sy0, sy1)
    check(math.abs(sy1 - sy0) > 0.02, "a dent deflects a passing boule (and the preview)")

    -- The rake: relief kept, dents blurred & shallower
    ptq_apply_preset("Carte", 1)
    while (ptq_terrain_pending()) do coroutine.yield() end
    local e = terrain:elevation(4, 0.06)
    terrain:stampCrater(4, 0.06, 0.09, 0.015, 0.22)
    local before = terrain:height(4, 0.06) - e
    ptq_rake_smudge()
    local after = terrain:height(4, 0.06) - terrain:elevation(4, 0.06)
    log("smudge: dent %.1f mm -> %.1f mm", -before * 1000, -after * 1000)
    check(math.abs(terrain:elevation(4, 0.06) - e) < 1e-6, "the smudge keeps the relief")
    check(after < 0 and -after < -before * 0.6, "the smudge blurs the dent")
    wait(0.3)
    shot("smudged")
    log("done")
end

-- Relief view in a match: E (faked key press) on the player's turn
function tests.relief_match ()
    local C = petanque_config
    math.randomseed(7)
    ptq_game_new({ starting_team = 1, skip_intro = true })
    local function until_state (name, timeout)
        local t = elapsed + (timeout or 30)
        while (G.state ~= name and elapsed < t) do coroutine.yield() end
        return G.state == name
    end
    until_state("coch_aim")
    wait(0.3)
    local ox, oy, oz = ptq_throw_origin(2)
    local speed = sim:solveSpeed(ox, oy, oz, 0, C.lofts[2].angle, 6.5, nil, "full", "cochonnet")
    local T = C.throw
    ptq_throw.forced = { power = ((speed - T.min_speed) / (C.lofts[2].max_speed - T.min_speed)) ^ (1 / T.curve), angle = 0, release = true }
    check(until_state("aim", 20) and G.thrower.team == 1, "the player's turn")
    wait(0.5)
    -- E pressed for one frame (window proxied: keyIsPressed(KEY_E) true)
    local real = window
    local press = true
    window = setmetatable({}, { __index = function (_, k)
        local v = real[k]
        if (type(v) ~= "function") then return v end
        return function (_, key, ...)
            if (k == "keyIsPressed" and key == GL.KEY_E and press) then return true end
            return v(real, key, ...)
        end
    end })
    coroutine.yield()
    press = false
    window = real
    log("after E: on %s, state %s", tostring(ptq_relief.on), G.state)
    wait(0.8)
    check(ptq_relief.on and surface.relief_view > 0.99, "E opens the relief view in a match")
    shot("relief_match")
    ptq_relief_toggle(false)
    log("done")
end

-- M5b: intro (heads, arc, plasma), coin toss & its perks
function tests.m5b ()
    local C = petanque_config
    -- Toss odds by perks (100 tosses each, alternating calls)
    local function set_perks (p1, p2)
        for team, perks in ipairs({ p1, p2 }) do
            for i, p in ipairs(G.teams[team].players) do p.perks = (i == 3) and perks or {}; p.leader = (i == 3) end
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
    for _, p in ipairs(G.teams[1].players) do p.leader = (p == G.teams[1].players[3]) end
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
            -- Only bends a rolling boule, never adds speed: a roulette passing
            -- beside the cochonnet ends closer, a plombée barely changes
            local function magnet_throw (loft, tx, ty, magnet)
                terrain:fill(TerrainMap.DIRT)
                sim:place(cochonnet.id, 4.55, 0.42)
                sim:seed(11)
                local ob = ptq_new_ball("boule", 1, 1)
                local ox, oy, oz = ptq_throw_origin(loft)
                local ang = math.deg(math.atan(ty - oy, tx - ox))
                local dist = math.sqrt((tx - ox) ^ 2 + (ty - oy) ^ 2)
                local sp = sim:solveSpeed(ox, oy, oz, ang, C.lofts[loft].angle, dist, nil, "full")
                ptq_throw_execute(ob, ang, sp, loft, 0, false)
                if (magnet) then sim:setMods(ob.id, ptq_powerup_mods("magnet", 1)) end
                wait_settled()
                local sx, sy = ball_pos(ob)
                ptq_remove_ball(ob)
                local cx, cy = ball_pos(cochonnet)
                log("  magnet throw loft %d%s: boule (%.3f, %.3f), cochonnet (%.3f, %.3f)", loft, magnet and " +magnet" or "", sx, sy, cx, cy)
                return math.sqrt((sx - cx) ^ 2 + (sy - cy) ^ 2)
            end
            local r0 = magnet_throw(1, 4.95, 0.0, false)
            local r1 = magnet_throw(1, 4.95, 0.0, true)
            local p0 = magnet_throw(#C.lofts, 4.45, 0.15, false)
            local p1 = magnet_throw(#C.lofts, 4.45, 0.15, true)
            log("magnet roulette %.3f -> %.3f m, plombée %.3f -> %.3f m from the cochonnet", r0, r1, p0, p1)
            check(r1 < r0 - 0.05, "magnet bends a rolling boule toward the cochonnet")
            check(math.abs(p1 - p0) < 0.03, "magnet barely affects a plombée")
        else
            check(d > 0.05, key .. " changes the result")
        end
        if (key == "curve")
        then
            local x2, y2 = throw(key, -1)
            check((y - by) * (y2 - by) < 0, "curve: Q / D bend to opposite sides")
        end
    end
    -- AI: power-ups are always active
    G.teams[2].players[3].power = "heavy"
    local mods = ptq_ai_powerup(G, 2, "shoot", 3)
    check(mods ~= nil and mods.mass == 1.8, "AI's Plomb is always on")
    G.teams[2].players[1].power = nil
    check(ptq_ai_powerup(G, 2, "point", 1) == nil, "no power-up, no mods")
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

-- Player's landing spread: lobs land around the aimed point, within the
-- marker's circle, wider the farther they fly
function tests.spread ()
    local C = petanque_config
    ptq.autopilot = true
    wait(0.3)
    if (ptq.current ~= nil) then ptq_remove_ball(ptq.current) ptq.current = nil end
    terrain:fill(TerrainMap.DIRT)
    local function scatter (loft, power)
        ptq_throw.loft = loft
        local ox, oy, oz = ptq_throw_origin(loft)
        local _, lx, ly = sim:predict(ox, oy, oz, 0, ptq_throw_speed(power, loft), C.lofts[loft].angle, 0, nil, "flight")
        local spread = ptq_throw_spread(ox, oy, lx, ly)
        local worst, sum, n = 0, 0, 8
        for k = 1, n do
            local b = ptq_new_ball("boule", 1, 1)
            ptq_throw.ready = b
            ptq_throw.spin = 0
            ptq_throw.forced = { power = power, angle = 0, release = true }
            coroutine.yield()
            local land
            local t = elapsed + 5
            repeat
                coroutine.yield()
                for _, e in ipairs(ptq.events) do if (e.type == "land" and e.id == b.id) then land = e end end
            until (land ~= nil or elapsed > t)
            local x, y = land and land.x or 99, land and land.y or 99
            local d = math.sqrt((x - lx) ^ 2 + (y - ly) ^ 2)
            worst, sum = math.max(worst, d), sum + d
            ptq_throw.ready = nil
            ptq_remove_ball(b)
        end
        log("%s, power %.2f: lands %.2f m out, spread %.2f m, off by %.2f avg, %.2f worst",
            C.lofts[loft].name, power, lx - ox, spread, sum / n, worst)
        return spread, worst, sum / n
    end
    local s_near, w_near = scatter(3, 0.35)
    local s_far, w_far, avg_far = scatter(3, 0.8)
    check(s_far > s_near * 1.5, "spread grows with the distance")
    check(w_near <= s_near + 0.03 and w_far <= s_far + 0.03, "landings within the spread")
    check(avg_far > 0.02, "long lobs are not exact")
    ptq_throw.loft = 3
    ptq_throw.ready = ptq_new_ball("boule", 1, 1)
    ptq_throw.forced = { power = 0.8, angle = 0 }
    wait(0.3)
    while (ptq_view_busy()) do coroutine.yield() end
    log("marker alpha %.2f", ptq_land_marker.alpha)
    check(ptq_land_marker.alpha < C.throw.marker_alpha[1] - 0.2, "far marker is fainter")
    shot("spread_marker")
    log("done")
end

-- FX: collision particles (tap, hit, carreau), screen shake, carreau detection
function tests.fx ()
    ptq.autopilot = true
    terrain:fill(TerrainMap.DIRT)
    wait(1.0)
    -- Shake: the cameras move, then settle back
    ptq_shake(1)
    local max = 0
    for _ = 1, 6 do
        coroutine.yield()
        max = math.max(max, math.abs(ptq_shake_vec.x) + math.abs(ptq_shake_vec.y))
    end
    log("shake offset up to %.3f (world units)", max)
    check(max > 0, "shake moves the camera")
    wait(1.0)
    check(ptq_shake_vec.x == 0 and ptq_shake_vec.y == 0, "shake settles back")
    -- Bursts next to the cochonnet (kept in the close-up view)
    local cx, cy = ball_pos(cochonnet)
    ptq_burst(cx - 0.3, cy, 0.04, "tap", 0.3)
    ptq_burst(cx, cy + 0.25, 0.04, "hit", 1)
    wait(0.2)
    shot("fx_hits")
    wait(1.0)
    -- Carreau, from synthetic events: a team 1 shooter hits a team 2 boule
    -- hard, stops on its spot, the other one goes away
    local shooter = ptq.current
    local target = ptq_new_ball("boule", 2, 1)
    sim:place(target.id, cx + 0.5, cy)
    ptq_throw.flying = shooter
    local before = ptq_carreau_count
    ptq_particles_event({ type = "hit", id = shooter.id, other = target.id, x = cx + 0.46, y = cy, z = 0.04, speed = 5 })
    sim:place(target.id, cx + 1.5, cy)
    ptq_particles_event({ type = "stop", id = shooter.id, x = cx + 0.48, y = cy, z = 0.04, speed = 0 })
    check(ptq_carreau_count == before + 1, "carreau detected")
    wait(0.3)
    shot("fx_carreau")
    -- Not a carreau: the shooter stops far from the impact
    ptq_particles_event({ type = "hit", id = shooter.id, other = target.id, x = cx + 1.46, y = cy, z = 0.04, speed = 5 })
    ptq_particles_event({ type = "stop", id = shooter.id, x = cx + 0.9, y = cy, z = 0.04, speed = 0 })
    check(ptq_carreau_count == before + 1, "no carreau when the shooter rolls on")
    wait(1.5)
    -- In the close-up covering the window: the same pixel size, on the spot
    ptq_view_toggle()
    wait(1.0)
    check(ptq_view_open(), "close-up open")
    ptq_burst(cx + 0.1, cy, 0.04, "hit", 1)
    wait(0.2)
    shot("fx_close")
    ptq_view_toggle()
    wait(1.0)
    log("done")
end

-- Cochonnet knocks: typical throws hitting it, in a sim of their own (dirt,
-- fresh each time): how far it goes & how high it jumps
function tests.coch_knock ()
    local C = petanque_config
    local function run (name, loft_i, target, mode, speed_override)
        local t = TerrainMap.new(C.cells_x, C.cells_y, L, W, C.display_scale)
        t:fill(TerrainMap.DIRT)
        local s = PetanqueSim.new(t)
        s:setParams(C.sim)
        local coch = s:addBall("cochonnet")
        s:place(coch, 6, 0)
        local b = s:addBall("boule", 1, 1)
        local loft = C.lofts[loft_i]
        local ox, oz = 0.5, loft.release_z
        local speed = speed_override or s:solveSpeed(ox, 0, oz, 0, loft.angle, target - ox, nil, mode, "boule")
        s:throw(b, ox, 0, oz, 0, speed, loft.angle)
        local max_z, hit_speed = 0, 0
        for _ = 1, 60 * 12 do
            s:step(1 / 60)
            for _, e in ipairs(s:pollEvents()) do
                if (e.type == "hit") then hit_speed = math.max(hit_speed, math.abs(e.speed or 0)) end
            end
            local _, _, z = s:getBall(coch)
            if (z ~= nil) then max_z = math.max(max_z, z - s:radius(coch)) end
            if (s:isSettled()) then break end
        end
        local x, y, _, _, _, _, phase = s:getBall(coch)
        local d = x and math.sqrt((x - 6) ^ 2 + y ^ 2) or -1
        log("%-22s speed %.2f, hit %.2f m/s: cochonnet %.2f m away, up to %.0f cm, %s",
            name, speed, hit_speed, d, max_z * 100, phase or "gone")
        return d, max_z, phase
    end
    local d = run("roulette, touches", 1, 6.4, "full")
    check(d > 0.05 and d < 0.8, "a boule rolling into it nudges it (under 0.8 m)")
    run("demi-portee, touches", 2, 6.3, "full")
    local phase
    d, _, phase = run("plombee onto it", 3, 6.0, "flight")
    check(phase ~= "dead" and d < 2, "a plombée landing on it sends it under 2 m")
    d, _, phase = run("demi-portee onto it", 2, 6.0, "flight")
    check(phase ~= "dead" and d < 2, "a demi-portée landing on it sends it under 2 m")
    d = run("tir roulette (6 m/s)", 1, 0, nil, 6)
    check(d > 0.8, "a shot still sends it away")
    log("done")
end

-- Grass: spawn mask (patch's heart, edges, planks), blades laid down by a
-- rolling boule, wide & close-up views
function tests.grass ()
    local C = petanque_config
    ptq.autopilot = true
    -- The preset's image loads in the background
    local t = elapsed + 5
    while (ptq_terrain_pending() and elapsed < t) do coroutine.yield() end
    wait(0.3)
    check(grass ~= nil, "grass field created")
    if (grass == nil) then return end
    local L, W = C.court_x, C.court_y
    log("blades %d, grass at (8.75, 0): %s", grass.blade_count, tostring(terrain:dominant(8.75, 0) == TerrainMap.GRASS))
    check(grass.blade_count > 1000, "blades spawned")
    check(grass:mask(8.75, 0) > 0.99, "mask full in the patch's heart")
    check(grass:mask(5, 0) == 0, "no mask off the grass")
    check(grass:mask(7.52, 0) < 0.3, "mask fades at the patch's edge")
    check(grass:mask(8.75, W / 2 - 0.02) > 0.99 and grass:mask(L - 0.02, 0) > 0.99, "planks are not an edge")
    sim:place(cochonnet.id, 3, 0.5)
    wait(0.5)
    shot("grass_wide")

    -- Close-up on the patch (the 3/4 view's angle)
    local frame = ptq_frame_camera
    local target = { 8.6, -0.2 }
    function ptq_frame_camera ()
        local pitch = math.rad(-C.camera.pitch)
        local d = 160
        local tw = ptq_world(target[1], target[2], 0)
        cam_main.position = vec3.new(tw.x, tw.y + d * math.sin(pitch), tw.z + d * math.cos(pitch))
    end
    wait(0.3)
    shot("grass_close")

    -- A boule rolling through: the blades lie down along its path
    local b = ptq.current
    local ox, oy = 7.0, -0.3
    local speed = sim:solveSpeed(ox, oy, b.r, 0, 0, 2.2, nil, "full")
    sim:throw(b.id, ox, oy, b.r, 0, speed, 0, 0)
    wait(0.4)
    shot("grass_rolling")
    wait_settled()
    local x, y = ball_pos(b)
    log("boule stopped at (%.3f, %.3f), trail at 8.0: %.2f, beside: %.2f", x, y,
        grass:trailAmount(8.0, oy), grass:trailAmount(8.0, oy + 0.3))
    check(grass:trailAmount(8.0, oy) > 0.5, "blades laid down on the path")
    check(grass:trailAmount(8.0, oy + 0.3) == 0, "blades standing off the path")
    shot("grass_trail")
    -- A diagonal one
    b = ptq_next_boule()
    sim:throw(b.id, 7.2, 0.9, b.r, -35, sim:solveSpeed(7.2, 0.9, b.r, -35, 0, 1.6, nil, "full"), 0, 0)
    wait_settled()
    shot("grass_trail2")
    -- Recovering
    local before = grass:trailAmount(8.0, oy)
    wait(2)
    log("trail at 8.0 after 2 s: %.2f (was %.2f)", grass:trailAmount(8.0, oy), before)
    check(C.grass.trail_recover <= 0 or grass:trailAmount(8.0, oy) < before, "blades stand back up")
    -- Court turned: the trail turns with it
    terrain:turn()
    grass:turnTrail()
    wait(0.3)
    check(grass:trailAmount(L - 8.0, -oy) > 0.3, "trail turned with the court")
    ptq_frame_camera = frame
    wait(0.3)
    shot("grass_turned")
    log("done")
end

-- Relief: the preset's elevation, kept by the marks' healing, turning with
-- the court; rolls bending down its slopes, the AI aiming for it; the
-- ground mesh on it & the relief view
function tests.relief ()
    local C = petanque_config
    local L, W = C.court_x, C.court_y
    ptq.autopilot = true
    ptq_apply_preset("Carte", 1)
    local t = elapsed + 5
    while (ptq_terrain_pending() and elapsed < t) do coroutine.yield() end
    wait(0.3)
    check(surface ~= nil, "ground mesh (TerrainSurface) created")

    local lo, hi = terrain:elevationRange()
    log("elevation %.4f to %.4f m", lo, hi)
    check(hi - lo > 0.02 and hi - lo < 0.12, "a relief of a few centimeters")
    local max_g, sum_g, n = 0, 0, 0
    for x = 0.2, L - 0.2, 0.05 do
        for y = -W / 2 + 0.2, W / 2 - 0.2, 0.05 do
            local gx, gy = terrain:gradient(x, y)
            local g = math.sqrt(gx * gx + gy * gy)
            max_g, sum_g, n = math.max(max_g, g), sum_g + g, n + 1
        end
    end
    log("slopes: mean %.4f, max %.4f m/m", sum_g / n, max_g)
    check(max_g < 0.08, "slopes a boule can stop on")
    local gx, gy = terrain:gradient(C.circle_x, C.circle_y)
    check(math.sqrt(gx * gx + gy * gy) < 0.003, "the throwing circle is level")

    -- Marks over the relief: dug, healed back to it, the relief kept
    local e = terrain:elevation(5, 0.3)
    terrain:stampCrater(5, 0.3, 0.07, 0.01, 0.3)
    check(terrain:height(5, 0.3) < e - 0.005, "a crater digs into the relief")
    terrain:relax(10, 5)
    check(math.abs(terrain:height(5, 0.3) - e) < 1e-4, "healed back to the relief")
    terrain:resetHeight()
    check(math.abs(terrain:elevation(5, 0.3) - e) < 1e-6, "resetHeight keeps the relief")
    terrain:turn()
    check(math.abs(terrain:elevation(L - 5, -0.3) - e) < 1e-5, "the relief turns with the court")
    terrain:turn()

    -- A roulette straight along x drifts off its line
    local ox, oy, oz = ptq_throw_origin(1)
    local la = C.lofts[1].angle
    local speed = sim:solveSpeed(ox, oy, oz, 0, la, 6, nil, "full")
    local _, _, _, sx, sy = sim:predict(ox, oy, oz, 0, speed, la, 0, nil, "full")
    log("roulette along x: stops at (%.3f, %.3f)", sx, sy)
    check(math.abs(sy - oy) > 0.02, "the roll drifts down the slopes")
    -- The AI reads it: its throw stops at the target (prediction), and
    -- (with the sim's randomness) near it for real
    local tx, ty = 6.5, 0.4
    local oz2 = select(3, ptq_throw_origin(2))
    local angle, aspeed, out = ptq_ai_solve(tx, ty, 2, "full")
    local _, _, _, px, py = sim:predict(ox, oy, oz2, angle, aspeed, C.lofts[2].angle, 0, nil, "full")
    local miss = math.sqrt((px - tx) ^ 2 + (py - ty) ^ 2)
    log("AI demi-portée to (%.2f, %.2f): angle %.2f, predicted stop (%.3f, %.3f), miss %.3f", tx, ty, angle, px, py, miss)
    check(not out and miss < 0.05, "the AI aims for the relief")
    local b = ptq.current
    sim:throw(b.id, ox, oy, oz2, angle, aspeed, C.lofts[2].angle, 0)
    wait_settled()
    local bx, by = ball_pos(b)
    log("thrown: stopped at (%.3f, %.3f), %.3f from the target", bx, by, math.sqrt((bx - tx) ^ 2 + (by - ty) ^ 2))
    check(math.sqrt((bx - tx) ^ 2 + (by - ty) ^ 2) < 0.3, "the real throw ends near the target")
    local _, _, bz = ball_pos(b)
    check(math.abs(bz - b.r - terrain:height(bx, by)) < 0.005, "the boule rests on the relief")
    shot("relief_ground")

    -- Relief view (a boule in the hand)
    ptq_next_boule()
    wait(0.2)
    ptq_relief_toggle(true)
    wait(0.15)
    shot("relief_view_spreading")
    wait(1.0)
    check(surface.relief_view > 0.99, "relief view shown")
    shot("relief_view")
    wait(0.5)
    shot("relief_view_later")

    -- Low view across the court: the ground on its relief
    local frame = ptq_frame_camera
    function ptq_frame_camera ()
        set_camera_rotation(cam_main, -20, 0)
        cam_main.position = ptq_world(6.0, -W / 2 - 2.6, 1.15)
    end
    wait(0.3)
    shot("relief_view_low")
    ptq_relief_toggle(false)
    wait(1.0)
    check(surface.relief_view < 0.01, "relief view hidden")
    shot("relief_low")
    ptq_frame_camera = frame
    set_camera_rotation(cam_main, C.camera.pitch, 0)
    log("done")
end

-- The aim preview's ghost throw: the real throw follows its path exactly
-- (gravel's random kicks, other balls), and the sim is left untouched
function tests.ghost ()
    local C = petanque_config
    ptq.autopilot = true
    wait(0.3)
    if (sim.ghostThrow == nil) then check(false, "sim:ghostThrow exists (rebuild)") return end
    terrain:fill(TerrainMap.GRAVEL)
    sim:place(cochonnet.id, 7, 0.4)
    local b = ptq.current
    local loft = 1
    local ox, oy, oz = ptq_throw_origin(loft)
    local la = C.lofts[loft].angle
    local function run (angle, speed, what)
        sim:pickUp(b.id)
        local cx0, cy0 = sim:getBall(cochonnet.id)
        local rev0 = terrain.revision
        local pts, lx, ly, sx, sy, out, landed, contact = sim:ghostThrow(b.id, ox, oy, oz, angle, speed, la, 0, nil, "full")
        local cx1, cy1 = sim:getBall(cochonnet.id)
        check(sim:phase(b.id) == "hand" and cx0 == cx1 and cy0 == cy1 and terrain.revision == rev0,
            what .. ": the ghost leaves the sim as it was")
        local _, _, _, px, py = sim:predict(ox, oy, oz, angle, speed, la, 0, nil, "full")
        ptq.events = {}
        sim:throw(b.id, ox, oy, oz, angle, speed, la, 0)
        local hit = nil
        local t = elapsed + 15
        while (elapsed < t and not sim:isSettled()) do
            coroutine.yield()
            for _, e in ipairs(ptq.events) do
                if (hit == nil and e.type == "hit" and (e.id == b.id or e.other == b.id)) then hit = e end
            end
        end
        local bx, by = ball_pos(b)
        return { pts = pts, sx = sx, sy = sy, contact = contact, bx = bx, by = by, px = px, py = py, hit = hit }
    end
    -- Alone on gravel: the stop, to the millimeter
    local r = run(2, 6.0, "gravel roll")
    local err = math.sqrt((r.bx - r.sx) ^ 2 + (r.by - r.sy) ^ 2)
    local perr = math.sqrt((r.bx - r.px) ^ 2 + (r.by - r.py) ^ 2)
    log("gravel roll: stopped (%.4f, %.4f), ghost (%.4f, %.4f) error %.5f m, predict error %.4f m", r.bx, r.by, r.sx, r.sy, err, perr)
    check(not r.contact and err < 0.001, "the ghost's stop is the real stop")
    shot("ghost_gravel")
    -- Into the cochonnet: the path ends where the boule touches it
    terrain:fill(TerrainMap.DIRT)
    sim:place(cochonnet.id, ox + 1.6, oy)
    r = run(0, 6.0, "into the cochonnet")
    local n = #r.pts
    local hx, hy = r.pts[n - 2], r.pts[n - 1]
    log("contact %s, ghost path ends (%.3f, %.3f), real hit %s", tostring(r.contact), hx, hy,
        r.hit and string.format("(%.3f, %.3f)", r.hit.x, r.hit.y) or "none")
    check(r.contact and r.hit ~= nil, "the ghost sees the contact the throw makes")
    check(r.hit ~= nil and math.abs(hx - r.hit.x) < b.r + cochonnet.r, "the path ends at the contact")
    log("done")
end

-- A plombée's dent shows on the court as it lands, not once the boule
-- stopped (or rolled out of it); the boule rolls on as if it weren't there
function tests.crater_timing ()
    local C = petanque_config
    ptq.autopilot = true
    wait(0.3)
    for _, mat in ipairs({ "DIRT", "SAND" }) do
        terrain:fill(TerrainMap[mat])
        sim:place(cochonnet.id, 9, 1.2)
        local b = ptq.current
        sim:pickUp(b.id)
        local loft = 3
        local ox, oy, oz = ptq_throw_origin(loft)
        local speed = ptq_throw_speed(0.55, loft)
        local _, _, _, sx, sy = sim:predict(ox, oy, oz, 0, speed, C.lofts[loft].angle, 0, nil, "full")
        ptq.events = {}
        sim:throw(b.id, ox, oy, oz, 0, speed, C.lofts[loft].angle, 0)
        local t0 = elapsed
        local land, land_t, dent_t, stop_t
        while (elapsed < t0 + 10 and (stop_t == nil or dent_t == nil)) do
            coroutine.yield()
            for _, e in ipairs(ptq.events) do
                if (land == nil and e.type == "land" and e.id == b.id) then land, land_t = e, elapsed end
            end
            if (land ~= nil and dent_t == nil and terrain:displayHeight(land.x, land.y) < -0.001) then dent_t = elapsed end
            if (stop_t == nil and sim:isSettled()) then stop_t = elapsed end
        end
        local bx, by = ball_pos(b)
        log("%s plombée: landed %.2f s, dent shown %s s after, stopped %.2f s after, stop error vs predict %.4f m", mat,
            (land_t or 0) - t0, dent_t and string.format("%.2f", dent_t - land_t) or "never", (stop_t or 0) - (land_t or 0),
            math.sqrt((bx - sx) ^ 2 + (by - sy) ^ 2))
        check(dent_t ~= nil and dent_t - land_t < 0.05, mat .. ": the dent shows as it lands")
        check(math.sqrt((bx - sx) ^ 2 + (by - sy) ^ 2) < 0.05, mat .. ": the boule stops where predicted (not trapped in its dent)")
        wait(0.1)
        if (land ~= nil)
        then
            local shown, felt = terrain:displayHeight(land.x, land.y), terrain:height(land.x, land.y)
            log("%s: at the landing, shown %.4f m, felt %.4f m", mat, shown, felt)
            check(math.abs(shown - felt) < 1e-5 and felt < -0.001, mat .. ": once stopped, the dent is felt as shown")
        end
        ptq_remove_ball(b)
        ptq_next_boule()
        wait(0.2)
    end
    log("done")
end

-- The count: picks agreeing on a team score its boules ahead at once, a
-- contest only when the other team's nearest is within reach
function tests.count_claim ()
    local C = petanque_config
    ptq.autopilot = true
    wait(0.3)
    G.state = "test"
    terrain:fill(TerrainMap.DIRT)
    local rb, rc = C.sim.boule_radius, C.sim.cochonnet_radius
    local function layout (spec)
        for _, b in ipairs(G.boules) do if (balls[b.id] ~= nil) then ptq_remove_ball(b) end end
        G.boules, G.override, G.percv = {}, nil, {}
        sim:place(cochonnet.id, 6, 0)
        for _, e in ipairs(spec) do
            local b = ptq_new_ball("boule", e[1], 1)
            local d = e[2] + rb + rc
            local a = math.rad(e[3])
            sim:place(b.id, 6 + d * math.cos(a), d * math.sin(a))
            table.insert(G.boules, b)
        end
    end
    for _, team in ipairs(G.teams) do for _, p in ipairs(team.players) do p.perks = {} end end
    -- A at 5 & 15 cm, B at 60 cm: A's second boule is obvious
    layout({ { 1, 0.05, 180 }, { 1, 0.15, 120 }, { 2, 0.60, 0 } })
    local claim = ptq_count_claim(G, G.boules[2])
    check(#claim.run == 1 and claim.run[1].ball == G.boules[1], "the boule ahead of the pick (same team) scores with it")
    check(claim.rival ~= nil and claim.rival.ball == G.boules[3] and not claim.in_range, "B's boule far behind: no contest")
    -- B at 16 cm: within B's window (3 cm) of the pick
    layout({ { 1, 0.05, 180 }, { 1, 0.15, 120 }, { 2, 0.16, 0 } })
    claim = ptq_count_claim(G, G.boules[2])
    check(#claim.run == 1 and claim.in_range, "B 1 cm behind the pick: it may contest it")
    -- Measured: settled
    ptq_reveal_pair(G, G.boules[2], G.boules[3])
    claim = ptq_count_claim(G, G.boules[2])
    check(not claim.in_range and not claim.rival_wins, "measured: the pick holds, no contest")
    -- B between A's boules: the run stops at it, B ahead of the pick
    layout({ { 1, 0.05, 180 }, { 2, 0.10, 0 }, { 1, 0.30, 120 } })
    claim = ptq_count_claim(G, G.boules[3])
    check(#claim.run == 1 and claim.ahead and claim.in_range, "a B boule before the pick: only the boules before it score")
    log("done")
end

-- The throwing circle: a new spot each mène (on the court, in its range),
-- the ground scuffed under it, the old patch gone
function tests.circle ()
    local C = petanque_config
    local L, W = C.court_x, C.court_y
    ptq.autopilot = true
    math.randomseed(3)
    check(terrain.has_scuff, "free play: the circle's home spot is scuffed")
    check(C.circle_x == C.circle_home.x and C.circle_y == C.circle_home.y, "free play: the circle at home")
    wait(0.5)
    shot("circle_home")
    local R, ys, inside = C.circle_range, {}, true
    for i = 1, 40 do
        local x, y = ptq_circle_new_mene()
        ys[#ys + 1] = y
        inside = inside and x > 0.3 and x < L / 2 and math.abs(y) < W / 2 - 0.3
            and math.abs(x - C.circle_home.x) <= R.x + 1e-6 and math.abs(y - C.circle_home.y) <= R.y + 1e-6
    end
    table.sort(ys)
    log("circle y over 40 mènes: %.2f to %.2f", ys[1], ys[#ys])
    check(inside, "the circle stays in its range, its scuff on the court")
    check(ys[#ys] - ys[1] > 1.2, "the circle moves up & down the court")
    for k, y in ipairs({ 1.1, -1.1 }) do
        ptq_circle_place(C.circle_home.x, y)
        wait(0.4)
        local ox, oy = ptq_throw_origin(1)
        check(ox == C.circle_x and oy == C.circle_y, "throws start from the moved circle")
        shot("circle_moved_" .. k)
    end
    -- On grass: no blades in the circle, the scuff alone leaves them
    if (grass ~= nil)
    then
        local x, y = C.circle_home.x, 0
        terrain:paintCircle(TerrainMap.GRASS, x, y, 1.2, 1, 0.1)
        grass:clearBareSpot()
        grass:update(0)
        local n0 = grass.blade_count
        local rev = terrain.revision
        ptq_circle_place(x, y)
        check(terrain.revision == rev, "the scuff is only drawn (the terrain's layout untouched)")
        grass:update(0)
        local n1 = grass.blade_count
        log("grass blades: %d without the bare spot, %d with it", n0, n1)
        check(n1 < n0 - 100, "no grass blades in the circle")
        check(grass.blade_count > 0, "grass kept around it")
        wait(0.4)
        shot("circle_on_grass")
    end
    terrain:clearScuff()
    check(not terrain.has_scuff, "scuff cleared")
    wait(0.3)
    shot("circle_cleared")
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
