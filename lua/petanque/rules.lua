-- Pétanque rules, as functions of the match state (no rendering, no input).
-- Run in the scene's environment (ptq_require).
--
-- Match state G (see game.lua): G.teams[1|2].players[i] = { name, role,
-- perks = { "charisme", ... }, boules_left }, G.boules = { ball, ... } (the
-- boules thrown this mène, ball.team set), cochonnet, G.override (a won
-- contest: { ball = id, over = id }), G.last_team (threw last), G.tie_team.

local C = petanque_config

-- Boules on the court (not dead) with their gap to the cochonnet, nearest
-- first. A won contest puts its ball just ahead of the one it beat.
-- perceived: the order the eye gives (may be wrong for close boules), unless
-- the court was measured; else the true order.
function ptq_ranking (G, perceived)
    local list = {}
    local cphase = sim:phase(cochonnet.id)
    if (cphase == "dead" or cphase == "hand" or cphase == "none") then return list end
    for _, b in ipairs(G.boules) do
        local phase = sim:phase(b.id)
        -- (a counted boule has left the court: it scored)
        if (phase ~= "dead" and phase ~= "hand" and phase ~= "none" and not b.counted)
        then
            table.insert(list, { ball = b, team = b.team, dist = sim:distance(b.id, cochonnet.id) })
        end
    end
    local o = G.override
    if (o ~= nil)
    then
        local over_dist
        for _, e in ipairs(list) do if (e.ball.id == o.over) then over_dist = e.dist end end
        for _, e in ipairs(list) do
            -- Ahead by more than a tie
            if (e.ball.id == o.ball and over_dist ~= nil) then e.dist = over_dist - 2 * C.rules.tie_eps end
        end
    end
    table.sort(list, function (a, b) return a.dist < b.dist end)
    if (perceived and not G.measured) then list = ptq_perceive_order(G, list) end
    return list
end

-- Hidden dice of the eye: two boules whose gaps to the cochonnet are within
-- perceive_margin of each other may look in the wrong order. One roll per
-- pair, favouring the truly nearer with perceive_p, kept (G.percv) until a
-- ball moves or the court is measured. A won contest forces its pair.
local function perceived_before (G, a, b)
    local R = C.rules
    local o = G.override
    if (o ~= nil and a.ball.id == o.ball and b.ball.id == o.over) then return true end
    if (o ~= nil and b.ball.id == o.ball and a.ball.id == o.over) then return false end
    local diff = math.abs(a.dist - b.dist)
    local truth = a.dist < b.dist
    if (diff >= R.perceive_margin * math.max(math.min(a.dist, b.dist), R.perceive_floor)) then return truth end
    G.percv = G.percv or {}
    local lo, hi = a, b
    if (a.ball.id > b.ball.id) then lo, hi = b, a end
    local key = lo.ball.id .. ":" .. hi.ball.id
    local lo_first = G.percv[key]
    if (lo_first == nil)
    then
        local lo_truth = lo.dist < hi.dist
        local right = ptq_rng() < R.perceive_p
        if (right) then lo_first = lo_truth else lo_first = not lo_truth end
        G.percv[key] = lo_first
    end
    if (a == lo) then return lo_first else return not lo_first end
end

-- A pair was measured with the cord: its true order is known for good (until
-- a ball moves). Returns true when ball b is nearer than ball a.
function ptq_reveal_pair (G, a, b)
    local da, db = sim:distance(a.id, cochonnet.id), sim:distance(b.id, cochonnet.id)
    local lo, hi, dlo, dhi = a, b, da, db
    if (a.id > b.id) then lo, hi, dlo, dhi = b, a, db, da end
    G.percv = G.percv or {}
    G.percv[lo.id .. ":" .. hi.id] = dlo < dhi
    -- (measured: no more doubt on this pair, see ptq_count_claim)
    G.percv["m:" .. lo.id .. ":" .. hi.id] = true
    -- A contest won on this pair is void now that it was measured
    local o = G.override
    if (o ~= nil and (o.ball == a.id or o.ball == b.id or o.over == a.id or o.over == b.id)) then G.override = nil end
    return db < da
end

-- Insertion sort (the pairwise looks need not be transitive)
function ptq_perceive_order (G, sorted)
    local out = {}
    for _, e in ipairs(sorted) do
        local i = #out + 1
        while (i > 1 and perceived_before(G, e, out[i - 1])) do i = i - 1 end
        table.insert(out, i, e)
    end
    return out
end

-- Each team's nearest entry of the ranking (nil if none on the court)
function ptq_best_per_team (ranking)
    local best = {}
    for _, e in ipairs(ranking) do
        if (best[e.team] == nil) then best[e.team] = e end
    end
    return best
end

function ptq_other_team (team) return 3 - team end

function ptq_boules_left (G, team)
    local n = 0
    for _, p in ipairs(G.teams[team].players) do n = n + p.boules_left end
    return n
end

-- The team's leader: the player flagged `leader`, else the first one
function ptq_team_leader (G, team)
    local players = G.teams[team].players
    for _, p in ipairs(players) do
        if (p.leader) then return p end
    end
    return players[1]
end

-- Every player has perks, but only the leader's apply (to the whole team)
function ptq_team_has_perk (G, team, perk)
    for _, k in ipairs(ptq_team_leader(G, team).perks or {}) do
        if (k == perk) then return true end
    end
    return false
end

-- Team holding the point: its boule is the nearest. nil if no boule is on
-- the court; "tie" if both teams' nearest are equidistant.
function ptq_who_holds_point (G, true_dist)
    local rank = ptq_ranking(G, not true_dist)
    local best = ptq_best_per_team(rank)
    local a, b = best[1], best[2]
    if (a == nil and b == nil) then return nil end
    if (a == nil) then return 2 end
    if (b == nil) then return 1 end
    if (math.abs(a.dist - b.dist) < C.rules.tie_eps) then return "tie" end
    return rank[1].team
end

-- Team throwing next, nil when no boule is left (mène over):
-- - a team out of boules: the other throws the rest
-- - the team NOT holding the point throws (until it takes it back)
-- - tie: the team that threw last throws again, then they alternate
-- - no boule on the court: the team that didn't throw last
function ptq_next_team (G)
    local left = { ptq_boules_left(G, 1), ptq_boules_left(G, 2) }
    if (left[1] == 0 and left[2] == 0) then return nil end
    if (left[1] == 0) then return 2 end
    if (left[2] == 0) then return 1 end
    local holder = ptq_who_holds_point(G)
    if (holder == nil)
    then
        if (G.last_team == nil) then return G.coch_team end
        return ptq_other_team(G.last_team)
    end
    if (holder == "tie")
    then
        -- First tie: whoever threw last again; still tied after it: alternate
        if (G.tie_team == nil)
        then
            G.tie_team = G.last_team
            return G.last_team
        end
        return ptq_other_team(G.last_team)
    end
    G.tie_team = nil
    return ptq_other_team(holder)
end

-- Is the cochonnet's spot valid (alive, in range of the circle)?
function ptq_cochonnet_valid ()
    local x, y, z, _, _, _, phase = sim:getBall(cochonnet.id)
    if (x == nil or phase == "dead" or phase == "hand") then return false, "hors jeu" end
    local d = math.sqrt((x - C.circle_x) ^ 2 + (y - C.circle_y) ^ 2)
    if (d < C.rules.cochonnet_min) then return false, "trop court" end
    if (d > C.rules.cochonnet_max) then return false, "trop long" end
    return true
end

-- Points of the mène: team, points (team nil: nobody scores).
-- Only the team holding the point scores: one point per boule nearer than
-- the other team's best. All boules thrown & stopped.
-- perceived: counted in the perceived order (the game's count, which may be
-- wrong unless measured): the leader's boules before the first of the other.
function ptq_score_mene (G, perceived)
    local ranking = ptq_ranking(G, perceived)
    local best = ptq_best_per_team(ranking)
    if (best[1] == nil and best[2] == nil) then return nil, 0 end
    if (best[1] and best[2] and math.abs(best[1].dist - best[2].dist) < C.rules.tie_eps) then return nil, 0 end
    local winner = ranking[1].team
    local points = 0
    for _, e in ipairs(ranking) do
        if (e.team ~= winner) then break end
        points = points + 1
    end
    return winner, points
end

-- The count at the end of the mène: the leader's boules in the perceived
-- order, one by one, up to the first boule of the other team. nil: nothing
-- to count (no boule, or a tie). trailer: that first boule (nil if none).
function ptq_count_plan (G)
    local rank = ptq_ranking(G, true)
    if (#rank == 0) then return nil end
    local best = ptq_best_per_team(rank)
    if (best[1] and best[2] and math.abs(best[1].dist - best[2].dist) < C.rules.tie_eps) then return nil end
    local plan = { team = rank[1].team, steps = {} }
    for _, e in ipairs(rank) do
        if (e.team ~= plan.team) then plan.trailer = e break end
        table.insert(plan.steps, e)
    end
    return plan
end

-- Contest of step k of the count: the trailing team claims its boule is
-- nearer than the k-th counted one. nil if it has none on the court.
function ptq_count_situation (G, plan, k)
    if (plan.trailer == nil or plan.steps[k] == nil) then return nil end
    return {
        team = plan.trailer.team,
        ball = plan.trailer.ball,
        over = plan.steps[k].ball,
        gap = math.max(0, plan.trailer.dist - plan.steps[k].dist),
        dist = { plan.steps[k].dist, plan.trailer.dist },
    }
end

-- The count: ball is picked to score next, both teams' picks agreeing on its
-- team. In the perceived order:
-- - run: the boules of its team ranked before it, up to the first boule of the
--   other team: they obviously score first, nobody contests them
-- - rival: the other team's nearest entry (nil if none); ahead: ranked before
--   ball (then the run stops there)
-- - in_range: the rival's team may dispute ball: its boule looks nearer, or
--   is within its contest window. Not once the pair was measured: then
--   rival_wins tells if the rival is truly nearer.
function ptq_count_claim (G, ball)
    local rank = ptq_ranking(G, true)
    local claim = { run = {}, ahead = false }
    for _, e in ipairs(rank) do
        if (e.ball == ball) then claim.mine = e
        elseif (e.team ~= ball.team and claim.rival == nil)
        then
            claim.rival = e
            if (claim.mine == nil) then claim.ahead = true end
        elseif (e.team == ball.team and claim.mine == nil and claim.rival == nil)
        then
            table.insert(claim.run, e)
        end
    end
    local r, m = claim.rival, claim.mine
    if (r == nil or m == nil) then claim.in_range = false return claim end
    local lo, hi = m.ball.id, r.ball.id
    if (lo > hi) then lo, hi = hi, lo end
    local measured = G.percv ~= nil and G.percv["m:" .. lo .. ":" .. hi]
    if (measured)
    then
        claim.in_range = false
        claim.rival_wins = r.dist < m.dist
    else
        claim.in_range = claim.ahead or (r.dist - m.dist < ptq_contest_window(G, r.team))
    end
    return claim
end

-- Dead cochonnet: void mène if both teams still have boules (or neither),
-- else the team with boules left scores one point per boule
function ptq_score_dead_cochonnet (G)
    local left = { ptq_boules_left(G, 1), ptq_boules_left(G, 2) }
    if (left[1] > 0 and left[2] == 0) then return 1, left[1] end
    if (left[2] > 0 and left[1] == 0) then return 2, left[2] end
    return nil, 0
end

function ptq_is_match_over (G)
    for team = 1, 2 do
        if (G.scores[team] >= C.rules.target_score) then return team end
    end
    return nil
end

-- Contest: chance (0-1) of the trailing team to win it, given the gap
-- between both teams' nearest boules. Inside the window: weighted roll
-- (unlimited), outside: the once-per-game long shot (nil if spent).
-- Returns chance, kind ("window" | "longshot")
-- Gap (meters) under which team may contest with a real chance (its window)
function ptq_contest_window (G, team)
    local R = C.rules
    return ptq_team_has_perk(G, team, "charisme") and R.contest_window_charisme or R.contest_window
end

function ptq_contest_chance (G, team, gap)
    local R = C.rules
    local charisme = ptq_team_has_perk(G, team, "charisme")
    local window = ptq_contest_window(G, team)
    if (gap < window)
    then
        local p = 0.5 * (1 - gap / window)
        if (charisme) then p = math.min(p * R.charisme_mult, R.contest_p_cap) end
        return p, "window"
    end
    if ((G.longshots_used[team] or 0) < R.longshot_per_game)
    then
        return charisme and R.longshot_p_charisme or R.longshot_p, "longshot"
    end
    return nil
end

-- Who may contest now: the team not holding the point, with the two
-- contested boules & their gap. nil if there's nothing to contest.
function ptq_contest_situation (G)
    local best = ptq_best_per_team(ptq_ranking(G))
    if (best[1] == nil or best[2] == nil) then return nil end
    local leader = best[1].dist <= best[2].dist and 1 or 2
    local trailer = ptq_other_team(leader)
    return {
        team = trailer,
        ball = best[trailer].ball,
        over = best[leader].ball,
        gap = best[trailer].dist - best[leader].dist,
        dist = { best[1].dist, best[2].dist },
    }
end

-- The contest against a boule about to be counted: the team it doesn't belong
-- to challenges it with its nearest boule on the court. nil if there is none,
-- or if either boule was already contested (once per boule).
function ptq_tied_situation (G, ball)
    local rank = ptq_ranking(G, true)
    local tied, trailer
    for _, e in ipairs(rank) do if (e.ball == ball) then tied = e end end
    if (tied == nil) then return nil end
    for _, e in ipairs(rank) do
        if (e.team ~= tied.team) then trailer = e break end
    end
    if (trailer == nil) then return nil end
    local used = G.contested or {}
    if (used[tied.ball.id] or used[trailer.ball.id]) then return nil end
    return {
        team = trailer.team,
        ball = trailer.ball,
        over = tied.ball,
        gap = math.max(0, trailer.dist - tied.dist),
        dist = { tied.dist, trailer.dist },
    }
end

-- The count's disagreement: both teams designated the next boule to score and
-- they differ. The contesting team (it picked h, the other team's pick is a)
-- tries to impose its pick with a charisma check, nobody measures. If h is
-- truly nearer, it calls out a mistake or a bluff (callout_p, helped by
-- Charisme); else it tries to win a point it hasn't earned (the gap decides:
-- inside the window, or the once-per-game long shot).
-- Returns chance, kind ("callout" | "window" | "longshot"); nil: can't contest
-- (one of the boules was already contested, or no long shot left).
function ptq_pick_contest_chance (G, team, h, a)
    local R = C.rules
    local used = G.contested or {}
    if (used[h.id] or used[a.id]) then return nil end
    local dh, da = sim:distance(h.id, cochonnet.id), sim:distance(a.id, cochonnet.id)
    if (dh < da - R.tie_eps)
    then
        local p = R.callout_p
        if (ptq_team_has_perk(G, team, "charisme")) then p = math.min(p * R.charisme_mult, R.contest_p_cap) end
        return p, "callout"
    end
    return ptq_contest_chance(G, team, math.max(0, dh - da))
end

-- Rolls a contest (rng: a function returning 0-1). Spends the long shot.
-- Returns won, chance, kind.
function ptq_resolve_contest (G, situation, rng)
    local p, kind = ptq_contest_chance(G, situation.team, situation.gap)
    if (p == nil) then return false, 0, nil end
    if (kind == "longshot")
    then
        G.longshots_used[situation.team] = (G.longshots_used[situation.team] or 0) + 1
    end
    local won = rng() < p
    if (won)
    then
        G.override = { ball = situation.ball.id, over = situation.over.id }
    end
    return won, p, kind
end

-- Coin toss (pile ou face) deciding who throws the cochonnet first. Team 1
-- calls ("pile" | "face"). Perks rig it: chanceux always wins, poissard
-- always loses; opposite forces cancel out (both chanceux, both poissard:
-- fair). Returns the winning team, the side that shows, and the perks that
-- forced it ({ { team =, perk = }, ... }) or nil when fair.
function ptq_coin_toss (G, call, rng)
    local vote, forced = 0, {}
    for team = 1, 2 do
        local sign = team == 1 and 1 or -1
        if (ptq_team_has_perk(G, team, "chanceux"))
        then
            vote = vote + sign
            table.insert(forced, { team = team, perk = "chanceux" })
        end
        if (ptq_team_has_perk(G, team, "poissard"))
        then
            vote = vote - sign
            table.insert(forced, { team = team, perk = "poissard" })
        end
    end
    local winner
    if (vote > 0) then winner = 1
    elseif (vote < 0) then winner = 2
    else
        winner = rng() < 0.5 and 1 or 2
        forced = nil
    end
    local other = call == "pile" and "face" or "pile"
    return winner, winner == 1 and call or other, forced
end
