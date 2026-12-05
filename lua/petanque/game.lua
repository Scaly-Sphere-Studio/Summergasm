-- Pétanque match: the state machine of a game, team 1 (the player) against
-- team 2 (the AI). Rules in rules.lua, AI in ai.lua, HUD in hud.lua.
-- Run in the scene's environment (ptq_require).
--
-- States: mene_start -> coch_aim -> coch_flight -> choose -> aim -> in_play
-- -> measure_check [-> measure [-> contest]] -> choose ... -> mene_end
-- (final measure) -> mene_score -> mene_start | match_end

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
        team.players[i] = { name = p.name, role = p.role, portrait = p.portrait,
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
    for team = 1, 2 do
        for _, p in ipairs(G.teams[team].players) do
            p.boules_left = 2
            p.power_used = false
        end
    end
    if (ptq_assign_powerups ~= nil) then ptq_assign_powerups(G) end
    sim:pickUp(cochonnet.id)
    cochonnet.fade = 1
    -- Terrain of the mène
    if (C.terrain_per_mene == "random")
    then
        local i = math.random(1, #C.terrain_presets)
        ptq_apply_preset(i, math.random(1, 1000000))
        ptq_preset_index = i
    end
    G.coch_team = G.starting_team
    G.coch_tries = 0
    G.coch_dead = false
    G.last_team, G.tie_team, G.override = nil, nil, nil
    G.first_boule = true
    G.selected = G.selected or {}
    ptq_banner(string.format("Mène %d", G.mene), 1.8)
    log("mène %d, cochonnet thrown by team %d", G.mene, G.coch_team)
end

-- Starts the measure (end: the final one of the mène)
local function start_measure (at_end)
    G.measure_end = at_end
    G.situation = ptq_contest_situation(G)
    G.contest_offer = nil
    enter("measure")
end

local function after_measure ()
    ptq_show_tapes(nil)
    ptq_measure_text(nil)
    ptq_prompt(nil)
    if (G.measure_end) then enter("mene_score") else enter("choose") end
end

-- Input of the player's turn (before the throw controller reads the mouse):
-- the thrower (Tab or a click on a card), a measure (M)
function ptq_game_input (ww, wh)
    if (G == nil or G.state ~= "aim" or not human(G.thrower.team) or ptq_throw.aiming) then return end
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
        local card = ptq_card_under_cursor(ww, wh)
        if (card ~= nil)
        then
            -- The click picks a player, it doesn't aim
            ptq_throw.click_armed = false
            if (players[card].boules_left > 0) then pick = card end
        end
    end
    if (pick ~= nil)
    then
        G.thrower.player = pick
        G.selected[team] = pick
        G.ball.owner = pick
        if (ptq_on_thrower_changed ~= nil) then ptq_on_thrower_changed(G) end
    end
    if (window:keyIsPressed(GL.KEY_M))
    then
        if (ptq_contest_situation(G) ~= nil)
        then
            G.measure_return = "aim"
            start_measure(false)
        else
            ptq_banner("Rien à mesurer", 1.2)
        end
    end
end

-- Every frame. thrown: the ball the player just threw (throw controller)
function ptq_game_update (dt, thrown, ww, wh)
    local st = G.state
    G.timer = G.timer + dt
    local first = not G.entered
    G.entered = true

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
                ptq_prompt(string.format("Lancez le cochonnet : entre %.1f et %.1f m du cercle", R.cochonnet_min, R.cochonnet_max))
            else
                G.ai_t = ptq_lerp(C.ai.think_min, C.ai.think_max, ptq_rng())
                ptq_prompt(G.teams[team].name .. " lance le cochonnet")
            end
        end
        if (human(team))
        then
            if (thrown == cochonnet) then enter("coch_flight") end
        else
            G.ai_t = G.ai_t - dt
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
            start_measure(true)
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
            ptq_prompt("Glisser puis relâcher : lancer  -  Tab / clic : joueur  -  M : mesurer" ..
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
            G.ai_t = G.ai_t - dt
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
                G.ball.owner = G.thrower.player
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
            G.override = nil
            if (ptq_after_throw ~= nil) then ptq_after_throw(G) end
            if (sim:phase(cochonnet.id) == "dead")
            then
                G.coch_dead = true
                ptq_banner("Cochonnet mort !", 1.8)
                log("cochonnet dead")
                enter("mene_score")
            else
                enter("measure_check")
            end
        end

    elseif (st == "measure_check")
    then
        local sit = ptq_contest_situation(G)
        if (sit ~= nil and sit.gap < R.measure_threshold)
        then
            G.measure_return = "choose"
            start_measure(false)
        else
            enter("choose")
        end

    elseif (st == "measure")
    then
        local sit = G.situation
        if (first)
        then
            if (sit ~= nil)
            then
                ptq_view_follow(sit.ball)
                ptq_view.hold = R.measure_time + 0.5
                if (G.measure_end)
                then
                    -- Final measure: every boule on the court
                    local list = {}
                    for i, e in ipairs(ptq_ranking(G)) do if (i <= #ptq_tapes) then list[i] = e.ball end end
                    ptq_show_tapes(list)
                else
                    ptq_show_tapes({ sit.ball, sit.over })
                end
                ptq_measure_text(string.format("%s : %.1f cm   /   %s : %.1f cm",
                    G.teams[1].name, sit.dist[1] * 100, G.teams[2].name, sit.dist[2] * 100))
                ptq_banner(G.measure_end and "Mesure finale" or "Mesure", 1.5)
                -- The trailing team may contest
                local p, kind = ptq_contest_chance(G, sit.team, sit.gap)
                if (p ~= nil)
                then
                    if (human(sit.team))
                    then
                        G.contest_offer = { p = p, kind = kind }
                    elseif (ptq_ai_wants_contest(G, sit, G.measure_end, ptq_rng))
                    then
                        G.contest_go = true
                    end
                end
            else
                ptq_banner(G.measure_end and "Fin de la mène" or "Rien à mesurer", 1.2)
            end
        end
        if (G.contest_offer ~= nil)
        then
            local o = G.contest_offer
            local key = o.kind == "window" and "C : contester" or "B : coup de bluff (une fois par partie)"
            ptq_prompt(string.format("%s (%d%%)  -  clic : continuer", key, math.floor(o.p * 100 + 0.5)))
            if ((o.kind == "window" and window:keyIsPressed(GL.KEY_C)) or (o.kind == "longshot" and window:keyIsPressed(GL.KEY_B)))
            then
                G.contest_go = true
            end
        end
        if (G.contest_go)
        then
            G.contest_go = false
            G.contest_offer = nil
            enter("contest")
        elseif (G.timer > R.measure_time or (G.timer > 0.5 and window:clickIsPressed(GL.LEFT_CLICK)))
        then
            if (G.measure_return == "aim" and not G.measure_end)
            then
                -- Back to the player's aim (measure asked with M)
                ptq_show_tapes(nil)
                ptq_measure_text(nil)
                G.state, G.entered = "aim", true
                ptq_throw.click_armed = false
            else
                after_measure()
            end
        end

    elseif (st == "contest")
    then
        local sit = G.situation
        if (first)
        then
            local roll
            local won, p, kind = ptq_resolve_contest(G, sit, function ()
                roll = ptq_rng()
                return roll
            end)
            G.contest = { won = won, p = p, kind = kind, roll = roll }
            log("contest by team %d: %s, chance %.1f%%, roll %.3f -> %s", sit.team, kind, p * 100, roll, won and "won" or "lost")
            ptq_banner(string.format("%s conteste ! (%d%%)", G.teams[sit.team].name, math.floor(p * 100 + 0.5)), 1.4)
            ptq_prompt(nil)
        end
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
            if (G.measure_return == "aim" and not G.measure_end)
            then
                ptq_show_tapes(nil)
                ptq_measure_text(nil)
                G.state, G.entered = "aim", true
                ptq_throw.click_armed = false
            else
                after_measure()
            end
        end

    elseif (st == "mene_score")
    then
        if (first)
        then
            local team, points
            if (G.coch_dead) then team, points = ptq_score_dead_cochonnet(G) else team, points = ptq_score_mene(G) end
            G.mene_result = { team = team, points = points }
            if (team ~= nil and points > 0)
            then
                ptq_banner(string.format("+%d  %s", points, G.teams[team].name), 3)
                -- Rings on the scoring boules
                local rings = {}
                if (not G.coch_dead)
                then
                    local best = ptq_best_per_team(ptq_ranking(G))
                    local limit = best[ptq_other_team(team)] and best[ptq_other_team(team)].dist or math.huge
                    for _, e in ipairs(ptq_ranking(G)) do
                        if (e.team == team and e.dist < limit) then table.insert(rings, e.ball) end
                    end
                end
                ptq_show_rings(rings)
            else
                ptq_banner("Mène nulle", 2.5)
            end
            log("mène %d: %s", G.mene, team and string.format("team %d scores %d", team, points) or "void")
        end
        if (G.timer > 3)
        then
            ptq_show_rings(nil)
            local r = G.mene_result
            if (r.team ~= nil and r.points > 0)
            then
                G.scores[r.team] = G.scores[r.team] + r.points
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
