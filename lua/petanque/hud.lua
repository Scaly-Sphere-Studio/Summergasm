-- Pétanque HUD: score, both teams' players (boules left, perks, power-up,
-- who throws), a banner for what's happening, prompts, the measure (tape
-- lines on the court & distances) and the contest gauge.
-- Run in the scene's environment (ptq_require), after the UI renderer.

local C = petanque_config

-- TR colors are 0xBBGGRR
function ptq_tr_color (rgb)
    local r, g, b = (rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff
    return (b << 16) | (g << 8) | r
end
function ptq_colored (text, rgb)
    return '{{"text_color":' .. ptq_tr_color(rgb) .. '}}' .. text
end

-- Text plane: TR area of w x h pixels, updated only when changed
local function make_text (w, h, size, align, outline)
    local t = { w = w, h = h, text = nil }
    t.area = TR.Area.new(w, h)
    local fmt = TR.Fmt.new()
    fmt.charsize = size
    fmt.alignment = align or TR.Alignment.Left
    fmt.has_outline = outline ~= false
    fmt.outline_size = 2
    t.area:setFmt(fmt)
    t.plane = GL.Plane.new(t.area)
    t.plane.scaling = vec3.new(h, h, 1)
    ui_renderer:addPlane(t.plane)
    return t
end
local function set_text (t, text)
    if (text ~= t.text)
    then
        t.text = text
        t.area.string = text
    end
end
-- Top left corner at (x, y) in UI pixels (origin at the center, y up)
local function place (t, x, y, z)
    t.plane.translation = vec3.new(x + t.w / 2, y - t.h / 2, z or 1)
end

ptq_hud = {
    score = make_text(900, 60, 40, TR.Alignment.Center),
    sub = make_text(900, 30, 20, TR.Alignment.Center),
    teams = { make_text(520, 150, 21, TR.Alignment.Left), make_text(520, 150, 21, TR.Alignment.Right) },
    banner = make_text(1200, 64, 44, TR.Alignment.Center),
    prompt = make_text(1400, 34, 22, TR.Alignment.Center),
    measure = make_text(900, 40, 26, TR.Alignment.Center),
    banner_t = 0,
    -- Card rects of the human team (UI pixels), for clicks
    cards = {},
}

-- Contest gauge: frame, chance zone, roll marker
ptq_gauge = {
    frame = GL.Plane.new(ptq_color_texture(0x1d1a17, 220)),
    zone = GL.Plane.new(ptq_color_texture(0x6fcf6f)),
    marker = GL.Plane.new(ptq_color_texture(0xffffff)),
    alpha = 0,
}
for _, p in ipairs({ ptq_gauge.frame, ptq_gauge.zone, ptq_gauge.marker }) do
    p.alpha = 0
    ui_renderer:addPlane(p)
end

-- Tape lines on the court (both views)
ptq_tapes = {}
local tape_texture = ptq_color_texture(0xfff3c4)
for i = 1, 8 do
    local p = ptq_add(GL.Plane.new(tape_texture))
    p.alpha = 0
    ptq_tapes[i] = p
end
-- Rings around the scoring boules
ptq_score_rings = {}
local ring_texture = petanque_tex.ring(96, 0x7dff8a, 0.16)
for i = 1, 6 do
    local p = ptq_add(GL.Plane.new(ring_texture))
    p.rotation = vec3.new(-90, 0, 0)
    p.alpha = 0
    ptq_score_rings[i] = p
end

-- Tape from the cochonnet to each ball of list (nil: none)
function ptq_show_tapes (balls, alpha)
    local cx, cy = sim:getBall(cochonnet.id)
    for i, tape in ipairs(ptq_tapes) do
        local b = balls and balls[i]
        if (b ~= nil and cx ~= nil)
        then
            local x, y = sim:getBall(b.id)
            local dx, dy = x - cx, y - cy
            local len = math.sqrt(dx * dx + dy * dy)
            local mx, my = (x + cx) / 2, (y + cy) / 2
            tape.translation = ptq_world(mx, my, terrain:height(mx, my) + 0.008)
            tape.rotation = vec3.new(-90, 0, math.deg(math.atan(dy, dx)))
            tape.scaling = vec3.new(math.max(len, 0.001) * S, 0.012 * S, 1)
            tape.alpha = alpha or 0.9
        else
            tape.alpha = 0
        end
    end
end

-- Rings around balls (scoring boules), nil: none
function ptq_show_rings (balls)
    for i, ring in ipairs(ptq_score_rings) do
        local b = balls and balls[i]
        if (b ~= nil)
        then
            local x, y = sim:getBall(b.id)
            ring.translation = ptq_world(x, y, terrain:height(x, y) + 0.01)
            local s = b.r * 2 * 1.9 * S
            ring.scaling = vec3.new(s, s, 1)
            ring.alpha = 0.6 + 0.4 * math.sin(time * 6)
        else
            ring.alpha = 0
        end
    end
end

function ptq_banner (text, duration)
    set_text(ptq_hud.banner, text)
    ptq_hud.banner_t = duration or 2
end

function ptq_prompt (text)
    set_text(ptq_hud.prompt, text or "")
end

function ptq_measure_text (text)
    set_text(ptq_hud.measure, text or "")
end

-- Contest gauge: chance p (0-1), roll (0-1, nil while rolling), alpha
function ptq_show_gauge (p, roll, alpha)
    ptq_gauge.alpha = alpha
    ptq_gauge.p = p
    ptq_gauge.roll = roll
end

local function team_text (G, team)
    local T = G.teams[team]
    local color = C.colors.team_hud[team]
    local lines = { ptq_colored(T.name, color) }
    for i, p in ipairs(T.players) do
        local mark = (G.thrower ~= nil and G.thrower.team == team and G.thrower.player == i) and "> " or "   "
        local boules = string.rep("o", p.boules_left) .. string.rep(".", 2 - p.boules_left)
        local extras = {}
        for _, k in ipairs(p.perks or {}) do
            local perk = C.perks[k]
            table.insert(extras, perk and perk.label or k)
        end
        if (p.power ~= nil)
        then
            local pw = C.powerups[p.power]
            local label = pw and pw.label or p.power
            table.insert(extras, p.power_used and ("(" .. label .. ")") or ("+" .. label))
        end
        local line = string.format("%s%s - %s  [%s]", mark, p.name, p.role, boules)
        if (#extras > 0) then line = line .. "  " .. table.concat(extras, ", ") end
        if (mark ~= "   ") then line = ptq_colored(line, 0xffe28a) end
        table.insert(lines, line)
    end
    return table.concat(lines, "\n")
end

function ptq_hud_update (G, dt, ww, wh)
    local H = ptq_hud
    if (G ~= nil)
    then
        set_text(H.score, string.format("%s  %d - %d  %s",
            ptq_colored(G.teams[1].name, C.colors.team_hud[1]), G.scores[1], G.scores[2],
            ptq_colored(G.teams[2].name, C.colors.team_hud[2])))
        set_text(H.sub, string.format("Mène %d  -  %d points pour gagner", G.mene, C.rules.target_score))
        set_text(H.teams[1], team_text(G, 1))
        set_text(H.teams[2], team_text(G, 2))
    end
    place(H.score, -H.score.w / 2, wh / 2 - 8)
    place(H.sub, -H.sub.w / 2, wh / 2 - 66)
    place(H.teams[1], -ww / 2 + 20, wh / 2 - 100)
    -- (right panel left of the cochonnet inset)
    place(H.teams[2], ww / 2 - H.teams[2].w - 20 - math.min(C.coch_view.inset_size, math.min(ww, wh) * 0.4) - 30, wh / 2 - 100)
    -- Clickable cards: one line each under the team name (human team)
    H.cards = {}
    local line_h = 150 / 5
    for i = 1, 3 do
        local top = wh / 2 - 100 - line_h * i
        H.cards[i] = { x0 = -ww / 2 + 20, x1 = -ww / 2 + 20 + 420, y0 = top - line_h, y1 = top }
    end

    H.banner_t = math.max(0, H.banner_t - dt)
    local ba = math.min(1, H.banner_t * 3)
    H.banner.plane.alpha = ba
    -- (z: over the panels, transparent planes write depth)
    place(H.banner, -H.banner.w / 2, wh / 2 - 150, 1.6)
    place(H.prompt, -H.prompt.w / 2, -wh / 2 + 104, 1.5)
    place(H.measure, -H.measure.w / 2, -wh / 2 + 150, 1.5)

    -- Gauge: centered, below the banner
    local g = ptq_gauge
    local gw, gh = 520, 26
    local gy = wh / 2 - 240
    for _, p in ipairs({ g.frame, g.zone, g.marker }) do p.alpha = g.alpha end
    g.frame.scaling = vec3.new(gw + 8, gh + 8, 1)
    g.frame.translation = vec3.new(0, gy, 1.1)
    local p = g.p or 0
    g.zone.scaling = vec3.new(math.max(gw * p, 0.5), gh, 1)
    g.zone.translation = vec3.new(-gw / 2 + gw * p / 2, gy, 1.2)
    local roll = g.roll or (0.5 + 0.5 * math.sin(time * 9))
    g.marker.scaling = vec3.new(4, gh + 14, 1)
    g.marker.translation = vec3.new(-gw / 2 + gw * roll, gy, 1.3)
end

-- Index of the human team's card under the cursor (nil if none)
function ptq_card_under_cursor (ww, wh)
    local cx, cy = window:getCursorPos()
    local x, y = cx - ww / 2, wh / 2 - cy
    for i, r in ipairs(ptq_hud.cards) do
        if (x >= r.x0 and x <= r.x1 and y >= r.y0 and y <= r.y1) then return i end
    end
    return nil
end
