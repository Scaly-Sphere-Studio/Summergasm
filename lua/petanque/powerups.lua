-- Pétanque power-ups: one per player's set of boules each mène (one charge,
-- used on either boule). Data in petanque_config.powerups: each one's
-- modifiers go to the sim (PetanqueSim:setMods) for the throw.
-- Always active, no key to arm it (Q / D: side of "Effet").
-- Run in the scene's environment (ptq_require).

local C = petanque_config

ptq_power = {
    active = false,     -- the player's power-up armed for the next throw
    spin_side = 1,      -- "Effet": 1 left, -1 right
}

-- Power-ups of the mène: one each, at random (config: powerup_pool)
function ptq_assign_powerups (G)
    local pool = C.powerup_pool
    for team = 1, 2 do
        for _, p in ipairs(G.teams[team].players) do
            p.power = (C.powerups_enabled ~= false and #pool > 0) and pool[math.random(1, #pool)] or nil
            p.power_used = false
        end
    end
    ptq_power.active = false
end

-- Mods table of a power-up for a throw (nil: none)
function ptq_powerup_mods (key, spin_side)
    local pw = C.powerups[key]
    if (pw == nil) then return nil end
    local mods = {}
    for k, v in pairs(pw.mods) do mods[k] = v end
    if (mods.spin ~= nil) then mods.spin = mods.spin * (spin_side or 1) end
    if (mods.paint_material ~= nil and type(mods.paint_material) == "string")
    then
        mods.paint_material = TerrainMap[mods.paint_material]
    end
    return mods
end

local function current_player (G)
    if (G == nil or G.thrower == nil) then return nil end
    return G.teams[G.thrower.team].players[G.thrower.player]
end

-- Player's turn: E arms / disarms, Q / D the side of the curve. Keeps
-- ptq_throw_mods (the preview & the throw use it) up to date.
function ptq_powerup_input (G)
    local p = current_player(G)
    if (p == nil or G.state ~= "aim" or not G.teams[G.thrower.team].human)
    then
        ptq_throw_mods = nil
        return
    end
    -- Always active: the character's power-up applies to every boule
    ptq_power.active = p.power ~= nil
    if (window:keyIsPressed(GL.KEY_Q)) then ptq_power.spin_side = 1 end
    if (window:keyIsPressed(GL.KEY_D)) then ptq_power.spin_side = -1 end
    ptq_throw_mods = ptq_power.active and ptq_powerup_mods(p.power, ptq_power.spin_side) or nil
end

-- Prompt part of the player's turn
function ptq_powerup_prompt (G)
    local p = current_player(G)
    if (p == nil or p.power == nil) then return "" end
    local pw = C.powerups[p.power]
    local text = "  -  Boule : " .. pw.label
    if (pw.mods.spin ~= nil)
    then
        text = text .. "  Q / D : effet " .. (ptq_power.spin_side > 0 and "gauche" or "droite")
    end
    return text
end

-- Applies the armed power-up to the ball about to be thrown (the player's)
function ptq_powerup_on_throw (G, ball)
    local p = current_player(G)
    if (p ~= nil and p.power ~= nil)
    then
        sim:setMods(ball.id, ptq_powerup_mods(p.power, ptq_power.spin_side))
        ball.power = p.power
        print("petanque: " .. p.name .. " uses " .. p.power)
    end
    ptq_power.active = false
    ptq_throw_mods = nil
end

-- AI: mods for its throw (always on: the player's power-up), nil if none.
-- (plan "shoot" | "point" is kept for the signature; the AI's choice of
-- thrower is what makes use of it, see ptq_ai_choose_player)
function ptq_ai_powerup (G, team, plan, player)
    local p = G.teams[team].players[player]
    if (p == nil or p.power == nil) then return nil end
    return ptq_powerup_mods(p.power, 1), p.power
end

-- After a throw settled: the power-up's effects end, except what persists
-- (heavy: its mass for the next collisions)
function ptq_after_throw (G)
    local b = G.ball
    if (b == nil or b.power == nil) then return end
    local pw = C.powerups[b.power]
    if (pw ~= nil and pw.persist ~= nil)
    then
        local keep = {}
        for _, k in ipairs(pw.persist) do keep[k] = pw.mods[k] end
        sim:setMods(b.id, keep)
    else
        sim:clearMods(b.id)
    end
end
