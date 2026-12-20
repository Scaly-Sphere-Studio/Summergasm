-- Pétanque match: the state machine of a game, team 1 (the player) against
-- team 2 (the AI). Rules in rules.lua, AI in ai.lua, HUD in hud.lua.
-- Run in the scene's environment (ptq_require).
--
-- States: mene_start -> coch_aim -> coch_flight -> choose -> aim [-> cord
-- (T / button: the cord measure) -> aim] -> in_play -> choose ... -> count
-- (the player's cord: click the cochonnet, sweep, confirm each point; a
-- boule scores and leaves) [-> contest [-> cord] -> count] -> mene_score ->
-- mene_start | match_end

local C = petanque_config
local R = C.rules

local function log (fmt, ...)
    print("petanque: " .. string.format(fmt, ...))
end

-- Random numbers of the match (0-1), seedable for tests
function ptq_rng ()
    return math.random()
end

local function copy_team (t, human)
    local team = { name = t.name, human = human, players = {} }
    for i, p in ipairs(t.players) do
        team.players[i] = { name = p.name, role = p.role, portrait = p.portrait, leader = p.leader,
            perks = p.perks or {}, boules_left = 2, power = nil, power_used = false }
    end
    return team
end

-- New match. opts: { ai_vs_ai = bool, starting_team = 1 | 2 (no toss),
-- skip_intro = bool }
function ptq_game_new (opts)
    opts = opts or {}
    if (ptq_intro_stop ~= nil) then ptq_intro_stop() end
    local intro = C.intro.enabled and not opts.skip_intro and opts.starting_team == nil
    G = {
        state = intro and "intro" or "mene_start", timer = 0, mene = 0, scores = { 0, 0 },
        starting_team = opts.starting_team or 1,
        teams = { copy_team(C.teams[1], not opts.ai_vs_ai), copy_team(C.teams[2], false) },
        boules = {}, last_team = nil, tie_team = nil, override = nil,
        longshots_used = { 0, 0 }, throws = 0,
        thrower = nil, ball = nil,
    }
    -- No free-play boule left in the hand
    if (ptq.current ~= nil) then ptq_remove_ball(ptq.current) ptq.current = nil end
    return G
end

local function enter (state)
    G.state = state
    G.timer = 0
    G.entered = false
end

local function human (team) return G.teams[team].human end

-- Default thrower of the player's team: keeps the selection if it still has
-- boules, else the first one who has
local function default_player (team)
    local players = G.teams[team].players
    local cur = G.selected and G.selected[team]
    if (cur ~= nil and players[cur].boules_left > 0) then return cur end
    for i, p in ipairs(players) do if (p.boules_left > 0) then return i end end
    return 1
end

local function setup_mene ()
    G.mene = G.mene + 1
    for _, b in ipairs(G.boules) do
        if (balls[b.id] ~= nil) then ptq_remove_ball(b) end
    end
    G.boules = {}
    ptq_out_marks_clear()
    for team = 1, 2 do
        for _, p in ipairs(G.teams[team].players) do
            p.boules_left = 2
            p.power_used = false
        end
    end
    if (ptq_assign_powerups ~= nil) then ptq_assign_powerups(G) end
    sim:pickUp(cochonnet.id)
    cochonnet.fade = 1
    -- Terrain: the same all match, the court turned at each new
    -- mène (the players switch ends)
    if (G.mene == 1)
    then
        -- Fixed terrain (default_preset), back to its starting side
        ptq_apply_preset(C.default_preset, 1)
        if (grass ~= nil) then grass:clearTrail() end
    else
        if (C.terrain_swap_sides)
        then
            terrain:turn()
            if (grass ~= nil) then grass:turnTrail() end
        end
        if (C.terrain_reset_marks)
        then
            terrain:resetHeight()
            if (grass ~= nil) then grass:clearTrail() end
        else
            -- The impacts smudged (see rake.lua)
            ptq_rake_smudge()
        end
    end
    -- The circle drawn at a new spot, the ground scuffed under it (the
    -- last mène's patch gone, see circle.lua)
    ptq_circle_new_mene()
    G.coch_team = G.starting_team
    G.coch_tries = 0
    G.coch_dead = false
    G.last_team, G.tie_team, G.override = nil, nil, nil
    G.percv, G.measured, G.count, G.contested = {}, false, nil, {}
    G.first_boule = true
    G.selected = G.selected or {}
    ptq_banner(string.format("Mène %d", G.mene), 1.8)
    log("mène %d, cochonnet thrown by team %d", G.mene, G.coch_team)
end

local function any_human () return G.teams[1].human or G.teams[2].human end

-- Of two balls, (the one the eye puts nearer, the other)
local function perceived_first (x, y)
    for _, e in ipairs(ptq_ranking(G, true)) do
        if (e.ball == x) then return x, y end
        if (e.ball == y) then return y, x end
    end
    return x, y
end

-- The cord measure of balls a (suspected nearest) & b; back: "aim" | "count"
local function start_cord (a, b, back)
    G.cord = { a = a, b = b, back = back }
    -- The boule in the player's hand waits: clicks don't throw during the measure
    if (back == "aim" and ptq_throw.ready ~= nil) then ptq_throw.ready = nil end
    ptq_throw.aiming = false
    enter("cord")
end

-- Asks for a measure during the round: the contested pair (the nearest boule
-- of each team, as the eye sees them)
local function ask_measure (back)
    local rank = ptq_ranking(G, true)
    local best = ptq_best_per_team(rank)
    if (best[1] == nil or best[2] == nil)
    then
        ptq_banner("Rien à mesurer", 1.2)
        return
    end
    start_cord(rank[1].ball, best[ptq_other_team(rank[1].team)].ball, back or "aim")
end

-- Playground (debug, N): a fresh match state with the cochonnet and 12 boules
-- (6 per team) laid at random around it, straight to the count. Tuned to feel
-- the measures: T measures the contested pair, clicks measure boules, and
-- when the count ends a new layout comes.
function ptq_playground ()
    if (G ~= nil)
    then
        for _, b in ipairs(G.boules) do if (balls[b.id] ~= nil) then ptq_remove_ball(b) end end
    end
    ptq_show_rings(nil)
    ptq_show_cord(nil)
    ptq_show_gauge(0, 0, 0)
    ptq_prompt(nil)
    ptq_game_new({ skip_intro = true, starting_team = 1 })
    G.playground = true
    G.mene = 1
    for _, team in ipairs(G.teams) do
        for _, p in ipairs(team.players) do p.boules_left = 0 end
    end
    local cx = C.circle_x + R.cochonnet_min + (R.cochonnet_max - R.cochonnet_min) * math.random()
    local cy = C.circle_y + (math.random() - 0.5) * 0.8
    sim:place(cochonnet.id, cx, cy)
    cochonnet.fade = 1
    local placed = {}
    for i = 1, 12 do
        local b = ptq_new_ball("boule", i % 2 + 1, 1)
        local x, y
        for _ = 1, 80 do
            -- Mostly close (squared random), up to 60 cm from the cochonnet
            local gap = 0.005 + 0.6 * math.random() ^ 2
            local d = gap + b.r + cochonnet.r
            local a = math.random() * 2 * math.pi
            x, y = cx + d * math.cos(a), cy + d * math.sin(a)
            local free = true
            for _, o in ipairs(placed) do
                if ((o[1] - x) ^ 2 + (o[2] - y) ^ 2 < (2 * b.r + 0.004) ^ 2) then free = false break end
            end
            if (free) then break end
        end
        sim:place(b.id, x, y)
        table.insert(placed, { x, y })
        table.insert(G.boules, b)
    end
    G.last_team = 2
    enter("count")
    ptq_banner("Terrain de test  -  N : nouveau", 2)
    log("playground: cochonnet at (%.2f, %.2f), 12 boules", cx, cy)
end

-- Does the cord, at ang (degrees), touch ball b? (c: the cord's geometry)
local function cord_touches (c, ang)
    local a = math.rad(ang)
    local dx, dy = math.cos(a), math.sin(a)
    local t = ptq_clamp((c.bx - c.cx) * dx + (c.by - c.cy) * dy, 0, c.len)
    local px, py = c.cx + dx * t, c.cy + dy * t
    return (c.bx - px) ^ 2 + (c.by - py) ^ 2 <= c.b.r ^ 2
end

-- Buttons of the moment (clickable, bottom of the window)
local function refresh_buttons ()
    local list
    if (G.state == "aim" and G.thrower ~= nil and human(G.thrower.team))
    then
        list = { { id = "measure", label = "Contester / mesurer (T)", enabled = ptq_contest_situation(G) ~= nil },
            { id = "coch_view", label = ptq_view.manual and "Vue terrain (V)" or "Vue cochonnet (V)" } }
        if (surface ~= nil)
        then
            table.insert(list, { id = "relief", label = ptq_relief_shown() and "Masquer le relief (E)" or "Lire le terrain (E)" })
        end
    elseif (G.state == "count" and G.count ~= nil and any_human() and ptq_view_open() and not G.count.finishing)
    then
        local c = G.count
        if (c.mode == "decide")
        then
            -- (no odds shown: they'd tell who is right)
            list = { { id = "accept", label = "Accepter l'IA (A)" } }
            table.insert(list, { id = "ruler", label = "Mesurer (T)" })
            if (c.can_contest) then table.insert(list, { id = "contest", label = "Contester (C)" }) end
        end
    end
    ptq_set_buttons(list)
end

-- Back to the player's aim after a measure. If the true order says the
-- other team should throw, the boule in hand is put back and it's re-chosen.
local function back_to_aim ()
    -- (the order the game believes, now with the measured pair known)
    local holder = ptq_who_holds_point(G)
    local team = (holder == 1 or holder == 2) and ptq_other_team(holder) or nil
    -- Only if the team in the right still has boules (else the other throws anyway)
    if (team ~= nil and ptq_boules_left(G, team) == 0) then team = nil end
    if (team ~= nil and team ~= G.thrower.team and G.ball ~= nil)
    then
        table.remove(G.boules, #G.boules)
        ptq_remove_ball(G.ball)
        if (ptq.current == G.ball) then ptq.current = nil end
        G.ball = nil
        ptq_banner("Erreur ! " .. G.teams[team].name .. " joue", 1.8)
        enter("choose")
    else
        G.state, G.entered = "aim", true
        ptq_throw_ready(G.ball)
    end
    ptq_throw.click_armed = false
end

-- Input of the player's turn (before the throw controller reads the mouse):
-- the thrower (Tab or a click on a card), a measure (T or the button)
function ptq_game_input (ww, wh)
    if (G ~= nil) then refresh_buttons() end
    if (G ~= nil and C.debug_playground and window:keyIsPressed(GL.KEY_N))
    then
        ptq_playground()
        return
    end
    if (G == nil) then return end
    -- Roster tabs: a click selects / inspects a character (any side, any time)
    local rteam, rplayer, rpart
    if (not ptq_throw.aiming and window:clickIsPressed(GL.LEFT_CLICK))
    then
        rteam, rplayer, rpart = ptq_roster_under_cursor(ww, wh)
        if (rteam ~= nil)
        then
            -- (the click doesn't aim)
            ptq_throw.click_armed = false
            ptq_roster_select(G, rteam, rplayer, rpart)
        end
    end
    local my_turn = G.state == "aim" and human(G.thrower.team)
    if (not my_turn) then ptq_view_close_manual() end
    -- Relief view (E, also while dragging a throw or throwing the cochonnet)
    if (ptq_relief_allowed() and window:keyIsPressed(GL.KEY_E)) then ptq_relief_toggle() end
    if (not my_turn or ptq_throw.aiming) then return end
    -- Cochonnet view (V / button): opens over the court, a click anywhere closes it.
    -- No aiming while it's open (the click doesn't aim).
    local btn = window:clickIsPressed(GL.LEFT_CLICK) and ptq_button_under_cursor(ww, wh) or nil
    if (window:keyIsPressed(GL.KEY_V) or btn == "coch_view"
        or (ptq_view.manual and btn == nil and window:clickIsPressed(GL.LEFT_CLICK)))
    then
        ptq_view_toggle()
        ptq_throw.click_armed = false
        return
    end
    if (ptq_view.manual) then ptq_throw.click_armed = false end
    if (btn == "relief")
    then
        -- (the click doesn't aim)
        ptq_relief_toggle()
        ptq_throw.click_armed = false
        return
    end
    local team = G.thrower.team
    local players = G.teams[team].players
    local pick = nil
    if (window:keyIsPressed(GL.KEY_TAB))
    then
        local i = G.thrower.player
        for _ = 1, #players do
            i = i % #players + 1
            if (players[i].boules_left > 0) then pick = i break end
        end
    end
    if (window:clickIsPressed(GL.LEFT_CLICK))
    then
        if (ptq_button_under_cursor(ww, wh) == "measure")
        then
            -- (the click doesn't aim)
            ptq_throw.click_armed = false
            ask_measure()
            return
        end
        -- A click on a tab of the thrower's team picks that player (not on ">")
        if (rteam == team and rpart == "icon" and rplayer ~= G.thrower.player
            and players[rplayer].boules_left > 0) then pick = rplayer end
    end
    if (pick ~= nil)
    then
        G.thrower.player = pick
        G.selected[team] = pick
        ptq_set_ball_owner(G.ball, pick)
        if (ptq_on_thrower_changed ~= nil) then ptq_on_thrower_changed(G) end
    end
    if (window:keyIsPressed(GL.KEY_T)) then ask_measure() end
end

-- A point is confirmed on ball b: it leaves with a "+1", the score goes up when
-- the particles end. The first counted boule makes its team the leader; a
-- boule of the other team ends the count (no point). Returns true if scored.
local function count_award (c, b)
    c.mode, c.pick, c.ai_pick = "pick", nil, nil
    if (c.leader == nil) then c.leader = b.team end
    if (b.team ~= c.leader)
    then
        c.finishing = true
        return false
    end
    c.points = c.points + 1
    b.counted, b.vanish = true, true
    local g, team = G, b.team
    c.pending = c.pending + 1
    ptq_point_fx(b, function ()
        if (G == g) then G.scores[team] = G.scores[team] + 1 end
        c.pending = c.pending - 1
    end)
    -- Nothing of the leader's left on the court: done
    local left = false
    for _, e in ipairs(ptq_ranking(G, true)) do if (e.team == c.leader) then left = true end end
    if (not left) then c.finishing = true end
    return true
end

-- Both picks agree on the team of ball (see ptq_count_claim): its team's
-- boules ranked before it score at once, nobody contests them. Then ball
-- itself: it scores, unless the other team's nearest boule is within reach
-- of disputing it. Then that team (the AI: the player made the claim)
-- contests when it can & it's worth it, else measures with the cord when its
-- boule looks nearer, else accepts. After a measure the claim
-- is settled by the truth (c.reclaim).
-- conceded: the other team picked ball itself, nothing to dispute.
local function count_claim (c, ball, conceded)
    c.reclaim = nil
    local claim = ptq_count_claim(G, ball)
    for _, e in ipairs(claim.run) do
        count_award(c, e.ball)
        if (c.finishing) then return end
    end
    local r = claim.rival
    if (conceded or r == nil)
    then
        count_award(c, ball)
        return
    end
    if (claim.rival_wins)
    then
        log("count: ball %d measured behind ball %d", ball.id, r.ball.id)
        count_award(c, r.ball)
        return
    end
    if (not claim.in_range)
    then
        count_award(c, ball)
        return
    end
    local p, kind = ptq_pick_contest_chance(G, r.team, r.ball, ball)
    local can_contest = p ~= nil and ptq_team_has_perk(G, r.team, "charisme")
    log("count: ball %d within reach of ball %d (gap %.1f cm%s), contest %s", ball.id, r.ball.id,
        (r.dist - claim.mine.dist) * 100, claim.ahead and ", looks nearer" or "",
        can_contest and string.format("%.0f%% %s", p * 100, kind) or "impossible")
    -- (the player made the claim: the other team, disputing it, is the AI)
    -- (it goes by what it sees: the true order stays hidden)
    if (can_contest and (claim.ahead or (kind ~= "longshot" and p >= C.ai.contest_min_chance)))
    then
        G.pick = { h = r.ball, a = ball, team = r.team }
        enter("contest")
    elseif (claim.ahead)
    then
        c.reclaim = ball
        start_cord(ball, r.ball, "count")
    else
        count_award(c, ball)
    end
end

-- Every frame. thrown: the ball the player just threw (throw controller)
function ptq_game_update (dt, thrown, ww, wh)
    local st = G.state
    G.timer = G.timer + dt
    local first = not G.entered
    G.entered = true
    ptq_fx_update(dt)

    -- The score resolution (count, contest, cord, score) is seen from the
    -- cochonnet close-up: at least count_zoom_min meters around it, wider if
    -- a boule lies farther
    if ((st == "count" or st == "cord" or st == "ruler" or st == "contest" or st == "mene_score") and not G.coch_dead)
    then
        local far = 0
        for _, e in ipairs(ptq_ranking(G, true)) do far = math.max(far, e.dist + 2 * e.ball.r) end
        ptq_view_hold(math.min(R.count_zoom_max, math.max(R.count_zoom_min, far + 0.1)))
    end

    if (st == "intro")
    then
        -- Heads, arc & plasma ball, then the coin toss (intro.lua)
        if (first) then ptq_intro_start(G) end
        if (ptq_intro_update(G, dt, ww, wh)) then enter("mene_start") end

    elseif (st == "mene_start")
    then
        setup_mene()
        enter("coch_aim")

    elseif (st == "coch_aim")
    then
        local team = G.coch_team
        if (first)
        then
            G.thrower = { team = team, player = 1 }
            G.ball = cochonnet
            sim:pickUp(cochonnet.id)
            cochonnet.fade = 1
            if (human(team))
            then
                ptq_throw_ready(cochonnet)
                ptq_prompt(string.format("Lancez le cochonnet : entre %.1f et %.1f m du cercle  -  E : lire le terrain", R.cochonnet_min, R.cochonnet_max))
            else
                G.ai_t = ptq_lerp(C.ai.think_min, C.ai.think_max, ptq_rng())
                ptq_prompt(G.teams[team].name .. " lance le cochonnet")
            end
        end
        if (human(team))
        then
            if (thrown == cochonnet) then enter("coch_flight") end
        else
            -- Thinks once the close-up on the cochonnet is over
            if (not ptq_view_busy()) then G.ai_t = G.ai_t - dt end
            if (G.ai_t <= 0)
            then
                local angle, speed, loft = ptq_ai_cochonnet(ptq_rng)
                ptq_throw_execute(cochonnet, angle, speed, loft, 0, false)
                enter("coch_flight")
            end
        end

    elseif (st == "coch_flight")
    then
        if (first) then ptq_prompt(nil) end
        if (G.timer > 0.5 and sim:isSettled())
        then
            local ok, why = ptq_cochonnet_valid()
            if (ok)
            then
                ptq_banner("Cochonnet valide", 1.2)
                log("cochonnet valid")
                enter("choose")
            else
                G.coch_tries = G.coch_tries + 1
                log("cochonnet %s (try %d)", why, G.coch_tries)
                if (G.coch_tries >= R.cochonnet_tries)
                then
                    G.coch_team = ptq_other_team(G.coch_team)
                    G.coch_tries = 0
                    ptq_banner("Cochonnet " .. why .. " : à l'autre équipe", 1.8)
                else
                    ptq_banner("Cochonnet " .. why .. " : on recommence", 1.5)
                end
                enter("coch_aim")
            end
        end

    elseif (st == "choose")
    then
        local team
        if (G.first_boule) then team = G.coch_team else team = ptq_next_team(G) end
        if (team == nil)
        then
            enter("count")
            return
        end
        local holder = ptq_who_holds_point(G)
        log("throw %d: team %d (point: %s, boules left %d/%d, threw last: %s)", G.throws + 1, team,
            tostring(holder), ptq_boules_left(G, 1), ptq_boules_left(G, 2), tostring(G.last_team))
        G.first_boule = false
        if (team ~= G.last_team or G.throws == 0)
        then
            ptq_banner(G.teams[team].name .. " joue", 1.4)
        end
        local player = human(team) and default_player(team) or 1
        G.thrower = { team = team, player = player }
        local b = ptq_new_ball("boule", team, player)
        table.insert(G.boules, b)
        G.ball = b
        if (human(team))
        then
            ptq_throw_ready(b)
            -- The court back in view to aim
            if (ptq_view.expanded) then ptq_view.hold = math.min(ptq_view.hold, 0.15) end
            if (ptq_on_thrower_changed ~= nil) then ptq_on_thrower_changed(G) end
        else
            G.ai_t = ptq_lerp(C.ai.think_min, C.ai.think_max, ptq_rng())
        end
        enter("aim")

    elseif (st == "aim")
    then
        local team = G.thrower.team
        if (human(team))
        then
            ptq_prompt("Glisser puis relâcher : lancer  -  Tab / clic : joueur  -  T : contester / mesurer" ..
                (ptq_powerup_prompt and ptq_powerup_prompt(G) or ""))
            if (thrown == G.ball)
            then
                if (ptq_powerup_on_throw ~= nil) then ptq_powerup_on_throw(G, G.ball) end
                local p = G.teams[team].players[G.thrower.player]
                p.boules_left = p.boules_left - 1
                G.last_team = team
                G.throws = G.throws + 1
                ptq_prompt(nil)
                enter("in_play")
            end
        else
            ptq_prompt(nil)
            -- Thinks once the close-up on the cochonnet is over
            if (not ptq_view_busy()) then G.ai_t = G.ai_t - dt end
            if (G.ai_t <= 0)
            then
                local d = ptq_ai_decide(G, team, ptq_rng, nil)
                -- Power-up: the same plan, solved with its modifiers
                local mods, key = nil, nil
                if (ptq_ai_powerup ~= nil and d.player ~= nil) then mods, key = ptq_ai_powerup(G, team, d.plan, d.player) end
                if (mods ~= nil)
                then
                    d = ptq_ai_decide(G, team, ptq_rng, mods, d.plan, d.target, d.player)
                    G.ball.power = key
                end
                G.thrower.player = d.player or 1
                ptq_set_ball_owner(G.ball, G.thrower.player)
                local p = G.teams[team].players[G.thrower.player]
                p.boules_left = p.boules_left - 1
                G.last_team = team
                G.throws = G.throws + 1
                log("AI %s: %s, loft %s, angle %.1f, speed %.2f", p.name, d.plan, C.lofts[d.loft].name, d.angle, d.speed)
                ptq_throw_execute(G.ball, d.angle, d.speed, d.loft, 0, false)
                if (mods ~= nil) then sim:setMods(G.ball.id, mods) end
                enter("in_play")
            end
        end

    elseif (st == "in_play")
    then
        if (G.timer > 0.8 and sim:isSettled())
        then
            -- Balls moved: a contest won before no longer holds
            -- (and so is what was measured or seen)
            G.override, G.measured, G.percv = nil, false, {}
            if (ptq_after_throw ~= nil) then ptq_after_throw(G) end
            if (sim:phase(cochonnet.id) == "dead")
            then
                G.coch_dead = true
                ptq_banner("Cochonnet mort !", 1.8)
                log("cochonnet dead")
                enter("mene_score")
            else
                -- Nothing is measured unless asked (M) or contested
                enter("choose")
            end
        end

    elseif (st == "cord")
    then
        -- The cord measure: tightened from the cochonnet on the suspected
        -- nearest boule (a), then swung around the cochonnet towards the other
        -- (b). Touching b on the way: b is nearer. Else the cord passes it.
        local c = G.cord
        if (first)
        then
            local cx, cy = sim:getBall(cochonnet.id)
            local ax, ay = sim:getBall(c.a.id)
            local bx, by = sim:getBall(c.b.id)
            c.cx, c.cy, c.bx, c.by = cx, cy, bx, by
            c.ang_a = math.deg(math.atan(ay - cy, ax - cx))
            local ang_b = math.deg(math.atan(by - cy, bx - cx))
            c.delta = (ang_b - c.ang_a + 180) % 360 - 180
            -- To the near edge of a
            c.len = math.sqrt((ax - cx) ^ 2 + (ay - cy) ^ 2) - c.a.r
            -- The truth, kept for good: the pair's order is known now
            c.closer = ptq_reveal_pair(G, c.a, c.b)
            c.stop, c.done = nil, nil
            ptq_view_follow(c.a)
            ptq_view.hold = R.cord_tighten + math.abs(c.delta) / R.cord_speed + R.cord_hold
            ptq_banner("Mesure", 1.2)
            ptq_prompt(nil)
            log("cord: ball %d against ball %d, %s", c.a.id, c.b.id, c.closer and "touches (nearer)" or "passes (farther)")
        end
        local t = G.timer
        local ang, len = c.ang_a, c.len
        if (t < R.cord_tighten)
        then
            len = c.len * ptq_smoothstep(0, 1, t / R.cord_tighten)
        else
            local sign = c.delta >= 0 and 1 or -1
            local full = math.abs(c.delta)
            local travelled = c.stop or math.min(full, (t - R.cord_tighten) * R.cord_speed)
            if (c.stop == nil and c.closer)
            then
                if (cord_touches(c, c.ang_a + sign * travelled)) then c.stop = travelled
                elseif (travelled >= full) then c.stop = full end
            end
            ang = c.ang_a + sign * travelled
            if (c.done == nil and (c.stop ~= nil or travelled >= full))
            then
                c.done = t
                ptq_banner(c.closer and "La corde touche : plus proche !" or "La corde passe : plus loin", R.cord_hold)
            end
        end
        ptq_show_cord(ang, len)
        if (c.done ~= nil and t > c.done + R.cord_hold)
        then
            ptq_show_cord(nil)
            if (c.back == "count")
            then
                G.count.resume = true
                enter("count")
            else
                back_to_aim()
            end
        end

    elseif (st == "ruler")
    then
        -- The count's measure, by the player: a black ruler laid over the court
        -- from the cochonnet's center, following the cursor. Clicking any
        -- boule on the court locks a ruler on it (snapped to its near edge):
        -- the true order of every pair of measured boules is known for good.
        -- The disputed pair (c.a, c.b) measured: its verdict is announced.
        -- Right click / Enter: back to the count. The distance shown is the
        -- gap between the surfaces.
        local c = G.ruler
        local lines = ptq_ruler_lines or 2
        local function hide_rulers ()
            for k = 1, lines do ptq_show_ruler(k, 0, 0, nil, nil) end
        end
        if (first)
        then
            c.cx, c.cy = sim:getBall(cochonnet.id)
            c.locked = {}
            c.done_at = nil
            ptq_banner("Mesure", 1.0)
            log("ruler: player measures (ball %d against ball %d disputed)", c.a.id, c.b.id)
        end
        local function ruler_text (len, b)
            local gap = math.max(0, len - cochonnet.r) * 100
            return ptq_colored(string.format("%.1f cm", gap), b and C.colors.team_hud[b.team] or 0xffffff)
        end
        -- Boules that can be measured: on the court, not counted yet, not locked
        local todo = {}
        for _, e in ipairs(ptq_ranking(G, true)) do
            local done = false
            for _, l in ipairs(c.locked) do if (l.ball == e.ball) then done = true end end
            if (not done) then todo[#todo + 1] = e.ball end
        end
        -- Rulers: the last locked ones (the cursor's line is the last)
        local parts = {}
        local first_shown = math.max(1, #c.locked - (lines - 2))
        for i = first_shown, #c.locked do
            local l = c.locked[i]
            ptq_show_ruler(i - first_shown + 1, c.cx, c.cy, l.ang, l.len)
        end
        for i = #c.locked - first_shown + 2, lines do ptq_show_ruler(i, 0, 0, nil, nil) end
        -- Texts: every measured boule, nearest first
        local sorted = {}
        for _, l in ipairs(c.locked) do sorted[#sorted + 1] = l end
        table.sort(sorted, function (x, y) return x.len < y.len end)
        for _, l in ipairs(sorted) do parts[#parts + 1] = ruler_text(l.len, l.ball) end
        ptq_prompt("Déplacez la règle, clic sur une boule pour la mesurer  -  clic droit / Entrée : terminer")
        if (window:clickIsPressed(GL.RIGHT_CLICK) or window:keyIsPressed(GL.KEY_ENTER))
        then
            hide_rulers()
            ptq_measure_text(nil)
            ptq_prompt(nil)
            G.count.resume = true
            enter("count")
            return
        end
        local hover = ptq_ball_at_cursor(todo)
        local ang, len
        if (hover ~= nil)
        then
            local bx, by = sim:getBall(hover.id)
            ang = math.deg(math.atan(by - c.cy, bx - c.cx))
            len = math.sqrt((bx - c.cx) ^ 2 + (by - c.cy) ^ 2) - hover.r
        else
            local mx, my = ptq_cursor_court()
            if (mx ~= nil)
            then
                ang = math.deg(math.atan(my - c.cy, mx - c.cx))
                len = math.min(1.5, math.sqrt((mx - c.cx) ^ 2 + (my - c.cy) ^ 2))
            end
        end
        if (ang ~= nil)
        then
            ptq_show_ruler(math.min(lines, #c.locked - first_shown + 2), c.cx, c.cy, ang, len)
            parts[#parts + 1] = "->  " .. ruler_text(len, hover)
            if (hover ~= nil and window:clickIsPressed(GL.LEFT_CLICK) and not first)
            then
                -- Known now: its order against every boule measured before
                for _, l in ipairs(c.locked) do ptq_reveal_pair(G, l.ball, hover) end
                table.insert(c.locked, { ang = ang, len = len, ball = hover })
                log("ruler: ball %d at %.1f cm", hover.id, math.max(0, len - cochonnet.r) * 100)
                -- The disputed pair: the verdict
                local la, lb
                for _, l in ipairs(c.locked) do
                    if (l.ball == c.a) then la = l end
                    if (l.ball == c.b) then lb = l end
                end
                if (la ~= nil and lb ~= nil and (hover == c.a or hover == c.b))
                then
                    local nearer = la.len <= lb.len and la.ball or lb.ball
                    ptq_banner(G.teams[nearer.team].name .. " est plus proche !", 1.6)
                end
            end
        end
        ptq_measure_text(table.concat(parts, "     "))

    elseif (st == "count")
    then
        -- End-of-mène count: each turn, the player clicks the boule they think
        -- scores next, and the AI designates its own. Same boule: it counts,
        -- nobody measures. Different: the player accepts the AI's, or contests
        -- with a charisma check (calling a mistake or a bluff, or trying to win
        -- a point): the winner's boule counts. A boule scores and leaves with a
        -- "+1", then the score goes up. The leader's chain ends on the first
        -- boule of the other team.
        local c = G.count
        if (first)
        then
            if (c == nil or not c.resume)
            then
                c = { mode = "pick", leader = nil, points = 0, pending = 0, finishing = false, step_at = 0, pick = nil }
                G.count = c
                ptq_banner("Décompte", 1.2)
                log("count starts")
            else
                c.resume = false
                c.mode, c.pick, c.ai_pick = "pick", nil, nil
                -- Back from a measure of a claimed boule: the truth settles it
                if (c.reclaim ~= nil and not c.finishing)
                then
                    local ball = c.reclaim
                    c.reclaim = nil
                    if (sim:phase(ball.id) ~= "dead" and not ball.counted)
                    then
                        count_claim(c, ball, false)
                        if (G.state ~= "count") then return end
                    end
                end
            end
        end
        -- Counted boules fade out
        for _, b in ipairs(G.boules) do
            if (b.vanish) then b.fade = math.max(0, b.fade - dt * 2.2) end
        end

        local rank = ptq_ranking(G, true)
        if (#rank == 0) then c.finishing = true end
        if (c.finishing)
        then
            ptq_show_rings(nil)
            ptq_show_ai_ring(nil)
            ptq_prompt(nil)
            -- Waits for the last "+1" to land
            if (c.pending <= 0)
            then
                c.finished = true
                enter("mene_score")
            end
            return
        end

        if (not any_human())
        then
            -- AI vs AI: the count goes by itself, nearest first as the game sees it
            if (G.timer - c.step_at > R.count_step_time)
            then
                c.step_at = G.timer
                count_award(c, rank[1].ball)
            end
            return
        end

        if (not ptq_view_open()) then return end
        local ww2, wh2 = window:getDimensions()
        local pressed = window:clickIsPressed(GL.LEFT_CLICK)
        local btn = pressed and ptq_button_under_cursor(ww2, wh2) or nil
        local human_team = G.teams[1].human and 1 or 2
        local ai_team = ptq_other_team(human_team)

        if (c.mode == "pick")
        then
            ptq_prompt("Cliquez sur la prochaine boule qui prend le point  -  anneau de la couleur de l'IA : son choix")
            local list = {}
            for _, e in ipairs(rank) do table.insert(list, e.ball) end
            local hover = ptq_ball_at_cursor(list)
            ptq_show_rings(hover and { hover } or nil)
            -- The AI has already designated its boule: ringed in its team's color
            -- before the player chooses
            if (c.ai_pick == nil)
            then
                local a, bluffed = ptq_ai_pick(G, ai_team, ptq_rng)
                c.ai_pick = { ball = a, bluffed = bluffed }
            end
            ptq_show_ai_ring(c.ai_pick.ball, ai_team)
            if (pressed and btn == nil and hover ~= nil)
            then
                local pk = { h = hover, a = c.ai_pick.ball, bluffed = c.ai_pick.bluffed, team = human_team }
                c.ai_pick = nil
                if (c.leader ~= nil and pk.h.team ~= c.leader and pk.a.team ~= c.leader)
                then
                    -- Both picks belong to the team that isn't scoring: both
                    -- end the count, nothing to contest
                    ptq_show_ai_ring(nil)
                    count_award(c, pk.h)
                elseif (pk.a.team == pk.h.team)
                then
                    -- Agreed on the team (the same boule, or two of its
                    -- boules): the player's pick & its team's boules before
                    -- it score, a contest only if the other team's nearest
                    -- is within reach of it
                    ptq_show_ai_ring(nil)
                    ptq_show_rings(nil)
                    -- (the player picked a boule of the AI's: conceded; the AI
                    -- picked the player's very boule: agreed)
                    count_claim(c, pk.h, pk.h.team ~= human_team or pk.a == pk.h)
                    if (G.state ~= "count") then return end
                else
                    c.pick = pk
                    c.p, c.kind = ptq_pick_contest_chance(G, human_team, pk.h, pk.a)
                    -- Only a team with Charisme may contest; the others can only measure
                    c.can_contest = c.p ~= nil and ptq_team_has_perk(G, human_team, "charisme")
                    c.mode = "decide"
                    ptq_banner("Désaccord !", 1.4)
                    log("count: disagreement, player %d vs AI %d%s, contest %s", pk.h.id, pk.a.id,
                        pk.bluffed and " (bluff)" or "", c.p and string.format("%.0f%% %s", c.p * 100, c.kind) or "impossible")
                end
            end
        elseif (c.mode == "decide")
        then
            local pk = c.pick
            ptq_show_rings({ pk.h })
            ptq_show_ai_ring(pk.a, ai_team)
            ptq_prompt("Anneau vert : votre choix  -  anneau de la couleur de l'IA : son choix  -  A : accepter  -  T : mesurer" ..
                (c.can_contest and "  -  C : contester" or ""))
            local contest = c.can_contest and (btn == "contest" or window:keyIsPressed(GL.KEY_C)
                or (c.kind == "longshot" and window:keyIsPressed(GL.KEY_B)))
            if (btn == "ruler" or window:keyIsPressed(GL.KEY_T))
            then
                ptq_show_ai_ring(nil)
                ptq_show_rings(nil)
                G.ruler = { a = pk.h, b = pk.a }
                enter("ruler")
            elseif (contest)
            then
                G.pick = pk
                ptq_show_ai_ring(nil)
                enter("contest")
            elseif (btn == "accept" or window:keyIsPressed(GL.KEY_A))
            then
                ptq_show_ai_ring(nil)
                count_award(c, pk.a)
            end
        end

    elseif (st == "contest")
    then
        local pk = G.pick
        if (first)
        then
            local p, kind = ptq_pick_contest_chance(G, pk.team, pk.h, pk.a)
            -- Once per boule
            G.contested = G.contested or {}
            G.contested[pk.h.id], G.contested[pk.a.id] = true, true
            if (kind == "longshot") then G.longshots_used[pk.team] = (G.longshots_used[pk.team] or 0) + 1 end
            local roll = ptq_rng()
            G.contest = { won = roll < p, p = p, kind = kind, roll = roll }
            log("contest by team %d: %s, chance %.1f%%, roll %.3f -> %s", pk.team, kind, p * 100, roll, G.contest.won and "won" or "lost")
            ptq_banner(string.format("%s conteste !", G.teams[pk.team].name), 1.4)
            ptq_prompt(nil)
        end
        -- Both picks stay ringed during the roll
        ptq_show_rings({ pk.h })
        ptq_show_ai_ring(pk.a, ptq_other_team(pk.team))
        local c = G.contest
        local rolling = G.timer < 1.2
        ptq_show_gauge(c.p, rolling and nil or c.roll, 1)
        if (not rolling and not G.contest_shown)
        then
            G.contest_shown = true
            ptq_banner(c.won and "Contestation réussie !" or "Contestation ratée", 1.6)
        end
        if (G.timer > 2.6)
        then
            G.contest_shown = false
            ptq_show_gauge(0, 0, 0)
            ptq_show_rings(nil)
            ptq_show_ai_ring(nil)
            -- The winner's boule counts
            count_award(G.count, c.won and pk.h or pk.a)
            G.count.resume = true
            enter("count")
        end

    elseif (st == "mene_score")
    then
        if (first)
        then
            local team, points
            -- After the player's count the points are already in the score
            local applied = G.count ~= nil and G.count.finished == true
            if (applied) then team, points = G.count.leader, G.count.points
            elseif (G.coch_dead) then team, points = ptq_score_dead_cochonnet(G)
            else team, points = ptq_score_mene(G, true) end
            G.mene_result = { team = team, points = points, applied = applied }
            if (team ~= nil and points > 0)
            then
                ptq_banner(applied and string.format("Mène : %d point%s pour %s", points, points > 1 and "s" or "", G.teams[team].name)
                    or string.format("+%d  %s", points, G.teams[team].name), applied and 2 or 3)
                -- Rings on the scoring boules
                local rings = {}
                if (not G.coch_dead and not applied)
                then
                    for _, e in ipairs(ptq_ranking(G, true)) do
                        if (e.team ~= team) then break end
                        table.insert(rings, e.ball)
                    end
                end
                ptq_show_rings(rings)
            else
                ptq_banner("Mène nulle", 2.5)
            end
            log("mène %d: %s", G.mene, team and string.format("team %d scores %d", team, points) or "void")
        end
        if (G.timer > (G.mene_result.applied and 2 or 3))
        then
            ptq_show_rings(nil)
            ptq_view_release()
            -- Playground: another layout, no score kept
            if (G.playground) then ptq_playground() return end
            local r = G.mene_result
            if (r.team ~= nil and r.points > 0)
            then
                if (not r.applied) then G.scores[r.team] = G.scores[r.team] + r.points end
                G.starting_team = r.team
            end
            log("score %d - %d", G.scores[1], G.scores[2])
            local winner = ptq_is_match_over(G)
            if (winner ~= nil) then G.winner = winner enter("match_end") else enter("mene_start") end
        end

    elseif (st == "match_end")
    then
        if (first)
        then
            ptq_banner("Victoire : " .. G.teams[G.winner].name .. " !", 1e9)
            log("match over: team %d wins %d - %d", G.winner, G.scores[1], G.scores[2])
        end
        ptq_prompt("Entrée : rejouer  -  Échap : menu")
        if (window:keyIsPressed(GL.KEY_ENTER))
        then
            ptq_banner("", 0)
            ptq_game_new({})
        end
    end
end
