-- Pétanque: relief view (config.relief_view). The ground turns into a map of
-- its relief (TerrainSurface.relief_view: heights as colors, contour lines, a
-- grid drifting downhill), spreading from the throwing circle, as a golf
-- green read before a putt. Toggled by E (or the button) on the player's
-- turn, closed once the boule is thrown. Run in the scene's environment
-- (ptq_require).

local C = petanque_config

ptq_relief = {
    on = false,
    t = 0,          -- shown 0 -> 1 (eased into surface.relief_view)
}

-- on: true / false, nil: switch
function ptq_relief_toggle (on)
    if (on == nil) then on = not ptq_relief.on end
    ptq_relief.on = on and surface ~= nil
end

function ptq_relief_shown ()
    return ptq_relief.on
end

-- Can the view be open now? The player's turn, a boule or the cochonnet to
-- throw (a match), a boule in the hand (free play)
function ptq_relief_allowed ()
    if (G ~= nil) then
        return (G.state == "aim" or G.state == "coch_aim") and G.thrower ~= nil and G.teams[G.thrower.team].human == true
    end
    local b = ptq.current
    return ptq.free and b ~= nil and sim:phase(b.id) == "hand"
end

-- Each frame
function ptq_relief_update (dt)
    local R = C.relief_view or {}
    local r = ptq_relief
    -- Free play: E anytime a boule is in the hand (a match: see ptq_game_input)
    if (G == nil and ptq.free and window:keyIsPressed(GL.KEY_E)) then ptq_relief_toggle() end
    if (r.on and not ptq_relief_allowed()) then r.on = false end
    local k = dt / math.max(R.spread_time or 0.45, 0.01)
    r.t = r.on and math.min(1, r.t + k) or math.max(0, r.t - k)
    if (surface ~= nil)
    then
        -- Eased: fast out of the circle, slowing down at the far end
        local e = 1 - (1 - r.t) ^ 2
        surface.relief_view = e
    end
    if (grass ~= nil and R.hide_grass ~= false) then grass.visible = r.t < 0.5 end
    -- The circle on its ground (the court turns when the teams swap)
    if (circle ~= nil)
    then
        circle.translation = ptq_world(C.circle_x, C.circle_y, ptq_ground_z(C.circle_x, C.circle_y, 0.25) + 0.002)
    end
end
