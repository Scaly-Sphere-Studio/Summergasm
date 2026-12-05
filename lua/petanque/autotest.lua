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
