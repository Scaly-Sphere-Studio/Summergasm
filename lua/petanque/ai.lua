-- Pétanque AI: picks who throws, whether to point (get close to the
-- cochonnet) or shoot (knock away the opponent's best boule), solves the
-- throw with the sim's prediction, then adds noise by skill.
-- Run in the scene's environment (ptq_require).

local C = petanque_config

local function gaussian (rng)
    local u = math.max(rng(), 1e-7)
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * rng())
end

local function skill () return C.ai.skills[C.ai.skill] or C.ai.skills.normal end

-- Shoot or point? Returns "shoot" | "point" and the target boule (shoot)
function ptq_ai_plan (G, team, rng)
    local ranking = ptq_ranking(G)
    local best = ptq_best_per_team(ranking)
    local opp = best[ptq_other_team(team)]
    local mine = best[team]
    local left = ptq_boules_left(G, team)
    local holds = opp ~= nil and (mine == nil or opp.dist < mine.dist)
    if (holds and opp.dist < C.ai.shoot_under and (left >= 2 or opp.dist < C.ai.shoot_always_under)
        and rng() < skill().shoot_bias)
    then
        return "shoot", opp.ball
    end
    return "point", nil
end

-- Player of the team throwing: the tireur shoots, the pointeur (then the
-- milieu) points; whoever has boules left otherwise
function ptq_ai_choose_player (G, team, plan)
    local players = G.teams[team].players
    local wanted = plan == "shoot" and { "tireur", "milieu", "pointeur" } or { "pointeur", "milieu", "tireur" }
    for _, role in ipairs(wanted) do
        for i, p in ipairs(players) do
            if (p.role == role and p.boules_left > 0) then return i end
        end
    end
    for i, p in ipairs(players) do
        if (p.boules_left > 0) then return i end
    end
    return nil
end

-- Throw toward a court point: angle, speed, loft (index); mode "full" to
-- stop there, "flight" to land there. Avoids throws dying on a border.
local function solve (x, y, loft, mode, mods)
    local ox, oy, oz = ptq_throw_origin(loft)
    local la = C.lofts[loft].angle
    -- Reads the green: aims at (ax, ay), moved by the predicted miss each
    -- pass (the relief bends & stretches the roll)
    -- Kept: the first pass, then any closer one that stays in
    local ax, ay = x, y
    local best
    for pass = 1, 4 do
        local angle = math.deg(math.atan(ay - oy, ax - ox))
        local dist = math.sqrt((ax - ox) ^ 2 + (ay - oy) ^ 2)
        -- No faster than the player can throw
        local speed = math.min(sim:solveSpeed(ox, oy, oz, angle, la, dist, mods, mode), C.lofts[loft].max_speed)
        local _, lx, ly, sx, sy, out = sim:predict(ox, oy, oz, angle, speed, la, 0, mods, "full")
        local px, py = lx, ly
        if (mode == "full") then px, py = sx, sy end
        local ex, ey = x - (px or x), y - (py or y)
        local miss = ex * ex + ey * ey
        if (best == nil or (not out and (best.out or miss < best.miss)))
        then
            best = { angle = angle, speed = speed, out = out, miss = miss }
        end
        if (out or px == nil or miss < 0.01 ^ 2) then break end
        ax, ay = ax + ex, ay + ey
    end
    return best.angle, best.speed, best.out
end
-- (for the autotests)
ptq_ai_solve = solve

-- The whole decision: { plan, player, angle, speed, loft }. plan / player
-- given: kept (re-solving with power-up mods)
function ptq_ai_decide (G, team, rng, mods, plan, target, player)
    if (plan == nil) then plan, target = ptq_ai_plan(G, team, rng) end
    player = player or ptq_ai_choose_player(G, team, plan)
    local cx, cy = sim:getBall(cochonnet.id)
    local angle, speed, loft, out
    -- Only the lofts of the player's role
    local role = player and G.teams[team].players[player].role
    local function fit (l) return ptq_loft_for_role(role, l) end
    if (plan == "shoot")
    then
        -- Carreau: land right on the boule (plombée)
        local tx, ty = sim:getBall(target.id)
        loft = fit(3)
        angle, speed, out = solve(tx, ty, loft, "flight", mods)
    else
        -- Point: stop just short of the cochonnet. Sandy line: plombée,
        -- else demi-portée (sometimes roulette when the line is clear)
        local ox, oy = C.circle_x, C.circle_y
        local dx, dy = cx - ox, cy - oy
        local d = math.sqrt(dx * dx + dy * dy)
        local short = C.ai.point_short
        local tx, ty = cx - dx / d * short, cy - dy / d * short
        local sand = 0
        for k = 1, 8 do
            local u = k / 9
            if (terrain:dominant(ox + dx * u, oy + dy * u) == TerrainMap.SAND) then sand = sand + 1 end
        end
        loft = fit(sand >= 2 and 3 or (rng() < 0.2 and 1 or 2))
        angle, speed, out = solve(tx, ty, loft, "full", mods)
        if (out) then loft = fit(3) angle, speed = solve(tx, ty, loft, "full", mods) end
    end
    -- Skill: noise on the angle & the speed
    local s = skill()
    angle = angle + gaussian(rng) * s.angle_sigma
    speed = speed * (1 + gaussian(rng) * s.speed_sigma)
    return { plan = plan, target = target, player = player, angle = angle, speed = speed, loft = loft }
end

-- Cochonnet throw: a random distance in the valid range
function ptq_ai_cochonnet (rng)
    local R = C.rules
    local d = ptq_lerp(R.cochonnet_min + 0.4, R.cochonnet_max - 0.6, rng())
    local loft = 2
    local ox, oy, oz = ptq_throw_origin(loft)
    -- Across: around the court's middle, pulled toward the circle's side
    local y = 0.5 * oy + (rng() - 0.5) * (L > 0 and W * 0.4 or 1)
    local tx = ox + math.sqrt(math.max(d * d - (y - oy) ^ 2, 0))
    local angle = math.deg(math.atan(y - oy, tx - ox))
    local speed = sim:solveSpeed(ox, oy, oz, angle, C.lofts[loft].angle, math.sqrt((tx - ox) ^ 2 + (y - oy) ^ 2), nil, "full", "cochonnet")
    local s = skill()
    return angle + gaussian(rng) * s.angle_sigma, speed * (1 + gaussian(rng) * s.speed_sigma * 0.5), loft
end

-- The AI designates the next boule that scores, in the count: what it sees
-- (the game's perceived order). Rarely it bluffs: it claims its own nearest
-- boule while another team's is next. Returns ball, bluffed.
function ptq_ai_pick (G, team, rng)
    local rank = ptq_ranking(G, true)
    if (#rank == 0) then return nil end
    local first = rank[1]
    local trait = C.teams[team] and C.teams[team].bluff
    local p = trait or C.ai.bluff_p
    if (first.team ~= team and rng() < p)
    then
        for _, e in ipairs(rank) do
            if (e.team == team) then return e.ball, true end
        end
    end
    return first.ball, false
end

-- Does the AI contest? (inside the window when the chance is worth it, the
-- long shot only when the mène's points are big & it's the end)
function ptq_ai_wants_contest (G, situation, at_end, rng)
    local p, kind = ptq_contest_chance(G, situation.team, situation.gap)
    if (p == nil) then return false end
    if (kind == "window") then return p >= C.ai.contest_min_chance end
    if (not at_end) then return false end
    local _, points = ptq_score_mene(G, true)
    return points >= 2 and rng() < 0.5
end
