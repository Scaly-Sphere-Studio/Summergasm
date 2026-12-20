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
    -- Scoreboard: "Équipe" in small above each name, the score between them
    score = make_text(200, 60, 40, TR.Alignment.Center),
    names = { make_text(420, 60, 40, TR.Alignment.Right), make_text(420, 60, 40, TR.Alignment.Left) },
    tags = { make_text(420, 30, 15, TR.Alignment.Right), make_text(420, 30, 15, TR.Alignment.Left) },
    sub = make_text(900, 30, 20, TR.Alignment.Center),
    banner = make_text(1200, 64, 44, TR.Alignment.Center),
    prompt = make_text(1400, 34, 22, TR.Alignment.Center),
    measure = make_text(900, 40, 26, TR.Alignment.Center),
    banner_t = 0,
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
-- The measuring cord (both views): from the cochonnet along an angle
ptq_cord = ptq_add(GL.Plane.new(ptq_color_texture(0xe9a23b)))
ptq_cord.alpha = 0

-- Clickable buttons at the bottom of the window: { id, label, enabled }
-- (wide enough for "Contester / mesurer (T)" on one line)
local BTN_W, BTN_H, BTN_GAP = 340, 40, 16
ptq_buttons = {}
for i = 1, 3 do
    local b = { text = make_text(BTN_W, BTN_H, 21, TR.Alignment.Center), bg = GL.Plane.new(ptq_color_texture(0x2b2622, 225)),
        id = nil, enabled = true }
    b.bg.alpha = 0
    b.text.plane.alpha = 0
    ui_renderer:addPlane(b.bg)
    ptq_buttons[i] = b
end

-- list: { { id = "measure", label = "Mesurer (T)", enabled = true }, ... } or nil
function ptq_set_buttons (list)
    for i, b in ipairs(ptq_buttons) do
        local d = list and list[i]
        b.id = d and d.id or nil
        b.enabled = d == nil or d.enabled ~= false
        if (d ~= nil) then set_text(b.text, d.enabled == false and ptq_colored(d.label, 0x8a8178) or d.label) end
    end
end

-- Id of the button under the cursor (nil: none)
function ptq_button_under_cursor (ww, wh)
    local cx, cy = window:getCursorPos()
    local x, y = cx - ww / 2, wh / 2 - cy
    for _, b in ipairs(ptq_buttons) do
        local r = b.rect
        if (b.id ~= nil and b.enabled and r ~= nil and x >= r.x0 and x <= r.x1 and y >= r.y0 and y <= r.y1) then return b.id end
    end
    return nil
end

-- The cord from the cochonnet at angle (degrees), length in meters (nil: hidden)
function ptq_show_cord (angle, len)
    local cx, cy = sim:getBall(cochonnet.id)
    if (angle == nil or cx == nil or len < 0.002)
    then
        ptq_cord.alpha = 0
        return
    end
    local a = math.rad(angle)
    local mx, my = cx + math.cos(a) * len / 2, cy + math.sin(a) * len / 2
    ptq_cord.translation = ptq_world(mx, my, terrain:height(mx, my) + 0.03)
    ptq_cord.rotation = vec3.new(-90, 0, angle)
    ptq_cord.scaling = vec3.new(len * S, 0.008 * S, 1)
    ptq_cord.alpha = 1
end

-- The ruler (count measure): a clean black scale laid over the court from the
-- cochonnet's center, a graduation every 5 cm, starting from a crisp
-- (anti-aliased, distance-field) black disc.
-- (lines: the cursor's & the last ones locked, see the "ruler" state)
local RULER_LINES, RULER_TICKS = 4, 48
ptq_ruler_lines = RULER_LINES
local RULER_STEP = 0.05
local RULER_Z, RULER_DOT = 0.09, 0.011   -- height over the court, disc radius (m)
local ruler_texture = ptq_color_texture(0x000000)
ptq_ruler = { lines = {}, dot = ptq_add(GL.Plane.new(petanque_tex.disc(128, 0x000000))) }
ptq_ruler.dot.alpha = 0
for i = 1, RULER_LINES do
    local l = { line = ptq_add(GL.Plane.new(ruler_texture)), ticks = {}, shown = false }
    l.line.alpha = 0
    for k = 1, RULER_TICKS do
        local t = ptq_add(GL.Plane.new(ruler_texture))
        t.alpha = 0
        l.ticks[k] = t
    end
    ptq_ruler.lines[i] = l
end

-- Draws ruler i from (x0, y0) along angle (degrees) for len meters (nil: hidden)
function ptq_show_ruler (i, x0, y0, angle, len)
    local l = ptq_ruler.lines[i]
    l.shown = angle ~= nil and len ~= nil and len >= 0.002
    local any = false
    for _, o in ipairs(ptq_ruler.lines) do any = any or o.shown end
    local dot = ptq_ruler.dot
    if (any)
    then
        -- (the origin is the same for every line)
        dot.translation = ptq_world(x0, y0, terrain:height(x0, y0) + RULER_Z + 0.002)
        dot.rotation = vec3.new(-90, 0, 0)
        dot.scaling = vec3.new(RULER_DOT * 2 * S, RULER_DOT * 2 * S, 1)
        dot.alpha = 1
    else
        dot.alpha = 0
    end
    if (not l.shown)
    then
        l.line.alpha = 0
        for _, t in ipairs(l.ticks) do t.alpha = 0 end
        return
    end
    local a = math.rad(angle)
    local dx, dy = math.cos(a), math.sin(a)
    local mx, my = x0 + dx * len / 2, y0 + dy * len / 2
    l.line.translation = ptq_world(mx, my, terrain:height(mx, my) + RULER_Z)
    l.line.rotation = vec3.new(-90, 0, angle)
    l.line.scaling = vec3.new(len * S, 0.004 * S, 1)
    l.line.alpha = 1
    -- A graduation every 5 cm (none on the origin disc)
    for k, t in ipairs(l.ticks) do
        local d = k * RULER_STEP
        if (d > len + 1e-6)
        then
            t.alpha = 0
        else
            local tx, ty = x0 + dx * d, y0 + dy * d
            t.translation = ptq_world(tx, ty, terrain:height(tx, ty) + RULER_Z + 0.001)
            t.rotation = vec3.new(-90, 0, angle + 90)
            t.scaling = vec3.new(0.024 * S, 0.003 * S, 1)
            t.alpha = 1
        end
    end
end

-- Point particles: a "+1" rising from the scored boule & sparks flying out,
-- in the court's planes (both views). Pooled.
ptq_fx_planes = {}
local fx_texts, fx_sparks, fx_active = {}, {}, {}
for i = 1, 4 do
    local t = { w = 160, h = 80 }
    t.area = TR.Area.new(t.w, t.h)
    local fmt = TR.Fmt.new()
    fmt.charsize = 56
    fmt.alignment = TR.Alignment.Center
    fmt.has_outline = true
    fmt.outline_size = 3
    t.area:setFmt(fmt)
    t.area.string = ptq_colored("+1", 0x8dff8a)
    t.plane = ptq_add(GL.Plane.new(t.area))
    t.plane.alpha = 0
    table.insert(ptq_fx_planes, t.plane)
    fx_texts[i] = t
end
local spark_texture = ptq_color_texture(0xffe28a)
for i = 1, 40 do
    local p = ptq_add(GL.Plane.new(spark_texture))
    p.alpha = 0
    table.insert(ptq_fx_planes, p)
    fx_sparks[i] = { plane = p, busy = false }
end

-- Particles for a point on ball b; on_done runs when they end (the score
-- goes up then)
function ptq_point_fx (b, on_done)
    local x, y, z = sim:getBall(b.id)
    local text
    for _, t in ipairs(fx_texts) do if (not t.busy) then text = t break end end
    if (x == nil or text == nil)
    then
        if (on_done ~= nil) then on_done() end
        return
    end
    text.busy = true
    local fx = { x = x, y = y, z = z, t = 0, dur = C.rules.point_fx_time, text = text, sparks = {}, on_done = on_done }
    for _, s in ipairs(fx_sparks) do
        if (not s.busy and #fx.sparks < 10)
        then
            s.busy = true
            local a = math.random() * 2 * math.pi
            local v = 0.15 + 0.25 * math.random()
            s.vx, s.vy, s.vz = v * math.cos(a), v * math.sin(a), 0.25 + 0.3 * math.random()
            s.x, s.y, s.z = x, y, z
            table.insert(fx.sparks, s)
        end
    end
    table.insert(fx_active, fx)
end

-- Every frame (dt: game time)
function ptq_fx_update (dt)
    local pitch = C.camera.pitch
    for i = #fx_active, 1, -1 do
        local fx = fx_active[i]
        fx.t = fx.t + dt
        local k = math.min(1, fx.t / fx.dur)
        local tp = fx.text.plane
        local rise = 0.04 + 0.22 * (1 - (1 - k) ^ 2)
        tp.translation = ptq_world(fx.x, fx.y, fx.z + rise)
        tp.rotation = vec3.new(pitch, 0, 0)
        -- Pops in, holds, fades out
        local pop = k < 0.15 and (0.5 + 0.5 * k / 0.15) or 1
        local h = 0.09 * S * pop
        tp.scaling = vec3.new(h, h, 1)
        tp.alpha = k < 0.6 and 1 or math.max(0, 1 - (k - 0.6) / 0.4)
        for _, sp in ipairs(fx.sparks) do
            sp.x, sp.y, sp.z = sp.x + sp.vx * dt, sp.y + sp.vy * dt, sp.z + sp.vz * dt
            sp.vz = sp.vz - 1.2 * dt
            sp.plane.translation = ptq_world(sp.x, sp.y, math.max(sp.z, terrain:height(sp.x, sp.y) + 0.005))
            sp.plane.rotation = vec3.new(pitch, 0, 0)
            sp.plane.scaling = vec3.new(0.012 * S, 0.012 * S, 1)
            sp.plane.alpha = math.max(0, 1 - k * k)
        end
        if (k >= 1)
        then
            tp.alpha = 0
            fx.text.busy = false
            for _, sp in ipairs(fx.sparks) do sp.plane.alpha = 0 sp.busy = false end
            table.remove(fx_active, i)
            if (fx.on_done ~= nil) then fx.on_done() end
        end
    end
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

-- The ring of the other team's pick in the count, in that team's color (one
-- ring per team); nil: none
local pick_rings = {}
for team = 1, 2 do
    local p = ptq_add(GL.Plane.new(petanque_tex.ring(96, C.colors.team_hud[team], 0.16)))
    p.rotation = vec3.new(-90, 0, 0)
    p.alpha = 0
    pick_rings[team] = p
end
function ptq_show_ai_ring (b, team)
    for t, p in ipairs(pick_rings) do
        if (b == nil or t ~= team)
        then
            p.alpha = 0
        else
            local x, y = sim:getBall(b.id)
            p.translation = ptq_world(x, y, ptq_ground_z(x, y, b.r * 2.5) + 0.011)
            -- (a bit wider than the player's ring: both show on the same boule)
            local s = b.r * 2 * 2.5 * S
            p.scaling = vec3.new(s, s, 1)
            p.alpha = 0.6 + 0.4 * math.sin(time * 6)
        end
    end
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
            tape.translation = ptq_world(mx, my, ptq_ground_z(mx, my, len / 2) + 0.008)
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
            ring.translation = ptq_world(x, y, ptq_ground_z(x, y, b.r * 1.9) + 0.01)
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

-- Red cross (SDF): dead boules, in the team lists & on the court where they
-- touched the border
-- Arms in rgb (default red)
local function make_cross (rgb)
    return petanque_tex.sdf(64, {
        -- Soft dark halo, then plump round-capped arms, a light glint
        { shape = "segment", x1 = -0.5, y1 = -0.5, x2 = 0.5, y2 = 0.5, r = 0.3, color = 0x2a0d0d, alpha = 0.35 },
        { shape = "segment", x1 = -0.5, y1 = 0.5, x2 = 0.5, y2 = -0.5, r = 0.3, color = 0x2a0d0d, alpha = 0.35 },
        { shape = "segment", x1 = -0.48, y1 = -0.48, x2 = 0.48, y2 = 0.48, r = 0.2, color = rgb or 0xe5483c },
        { shape = "segment", x1 = -0.48, y1 = 0.48, x2 = 0.48, y2 = -0.48, r = 0.2, color = rgb or 0xe5483c },
        { shape = "segment", x1 = -0.4, y1 = -0.4, x2 = -0.16, y2 = -0.16, r = 0.06, color = 0xffffff, alpha = 0.45 },
    })
end
local cross_texture = make_cross()

-- A boule's icon (round, in its team's color; grey once thrown)
local function boule_icon (rgb, used)
    return petanque_tex.sdf(64, {
        { shape = "circle", r = 1, color = 0x101418, alpha = 0.9 },
        { shape = "circle", r = 0.82, color = used and 0x5a5e62 or rgb },
        { shape = "circle", x = -0.28, y = -0.28, r = 0.22, color = 0xffffff, alpha = used and 0.08 or 0.4 },
    })
end

-- Under each team's name: 6 boules (2 per player), grey once thrown, a red
-- cross on the dead ones
local BOULE_ICON = 22
ptq_boule_icons = {}
for team = 1, 2 do
    ptq_boule_icons[team] = {}
    local rgb = C.colors.team_hud[team]
    local tex_on, tex_used = boule_icon(rgb, false), boule_icon(rgb, true)
    for k = 1, 6 do
        local icon = { on = GL.Plane.new(tex_on), used = GL.Plane.new(tex_used), cross = GL.Plane.new(cross_texture) }
        for _, plane in ipairs({ icon.on, icon.used, icon.cross }) do
            plane.alpha = 0
            ui_renderer:addPlane(plane)
        end
        ptq_boule_icons[team][k] = icon
    end
end

-- Thrown / dead state of a team's 6 slots: false (to throw), "used", "dead"
local function boule_slots (G, team)
    local thrown = 6 - ptq_boules_left(G, team)
    local slots, k = {}, 0
    for _, b in ipairs(G.boules) do
        if (b.team == team and k < thrown)
        then
            k = k + 1
            slots[k] = b.dead and "dead" or "used"
        end
    end
    for i = 1, 6 do slots[i] = slots[i] or (i <= thrown and "used" or false) end
    return slots
end

-- Roster: one rectangular tab per character on each side of the screen
-- (team 1 left, team 2 right): | role icon | head | boules | > |.
-- A click on a tab selects the character (the others of the team gray out;
-- for the human team that's the thrower), a click on ">" opens the loadout
-- panel beside it. Click the selected tab again to deselect.
local TAB_W, TAB_H, TAB_GAP = 170, 58, 8
local PANEL_W, PANEL_H = 480, 190
local PIP = 14
local roster = { tabs = { {}, {} }, panels = {}, sel = {}, open = { false, false }, G = nil }

local function roster_reset (G)
    roster.G = G
    roster.sel = {}
    roster.open = { false, false }
end

for team = 1, 2 do
    local rgb = C.colors.team_hud[team]
    local tex_on, tex_used = boule_icon(rgb, false), boule_icon(rgb, true)
    local bg_on_tex = ptq_color_texture(rgb, 235)
    for i = 1, 3 do
        local cfg = C.teams[team].players[i]
        local portrait = cfg.portrait or C.teams[1].players[i].portrait
        local t = {
            frame = GL.Plane.new(ptq_color_texture(0xffe28a)),
            bg_on = GL.Plane.new(bg_on_tex),
            bg_off = GL.Plane.new(ptq_color_texture(0x4a4a4e, 225)),
            role = GL.Plane.new(ptq_role_icon(cfg.role)),
            head = ptq_make_head(portrait, false),
            chev = GL.Plane.new(ptq_chevron_icon(team == 1 and 1 or -1)),
            pips = { { on = GL.Plane.new(tex_on), used = GL.Plane.new(tex_used) },
                     { on = GL.Plane.new(tex_on), used = GL.Plane.new(tex_used) } },
        }
        t.face = t.head ~= nil and GL.Plane.new(t.head.view.texture) or nil
        local list = { t.frame, t.bg_on, t.bg_off, t.role, t.face, t.chev }
        for _, pip in ipairs(t.pips) do table.insert(list, pip.on) table.insert(list, pip.used) end
        for _, p in ipairs(list) do
            p.alpha = 0
            ui_renderer:addPlane(p)
        end
        roster.tabs[team][i] = t
    end
    local panel = { bg = GL.Plane.new(ptq_color_texture(0x1d1a17, 235)),
        head = make_text(PANEL_W - 52, 30, 24, TR.Alignment.Left),
        body = make_text(PANEL_W - 24, PANEL_H - 44, 16, TR.Alignment.Left),
        roles = {} }
    panel.bg.alpha = 0
    ui_renderer:addPlane(panel.bg)
    -- (one role icon per role, only the character's shows)
    for _, role in ipairs({ "pointeur", "milieu", "tireur" }) do
        local r = GL.Plane.new(ptq_role_icon(role))
        r.alpha = 0
        ui_renderer:addPlane(r)
        panel.roles[role] = r
    end
    panel.head.plane.alpha = 0
    panel.body.plane.alpha = 0
    roster.panels[team] = panel
end

-- Frees the heads' sub scenes (unloading)
function ptq_roster_free ()
    for team = 1, 2 do
        for _, t in ipairs(roster.tabs[team]) do
            if (t.head ~= nil) then t.head.view:clearRenderers() end
        end
    end
end

-- The character's loadout, as text
local function loadout_text (G, team, i)
    local p = G.teams[team].players[i]
    local lofts = C.role_lofts[p.role] or {}
    local lines = { string.format("Rôle : %s   -   Lofts : %s   -   Boules : %d/2",
        p.role, table.concat(lofts, " / "), p.boules_left) }
    local leader = p == ptq_team_leader(G, team)
    if (#(p.perks or {}) == 0)
    then
        table.insert(lines, ptq_colored("Perks : aucun", 0xb8b0a6))
    else
        table.insert(lines, ptq_colored(leader and "Perks (actifs : chef d'équipe) :" or "Perks (inactifs : seul le chef compte) :",
            leader and 0x8dff8a or 0xb8b0a6))
        for _, k in ipairs(p.perks) do
            local perk = C.perks[k]
            table.insert(lines, "  - " .. (perk and perk.label or k))
            if (perk ~= nil) then table.insert(lines, ptq_colored("      " .. perk.desc, 0xd8d0c4)) end
        end
    end
    if (p.power ~= nil)
    then
        local pw = C.powerups[p.power]
        table.insert(lines, ptq_colored("Boule : " .. (pw and pw.label or p.power) .. "  (toujours actif)", 0xffe28a))
        if (pw ~= nil) then table.insert(lines, ptq_colored("      " .. pw.desc, 0xd8d0c4)) end
    else
        table.insert(lines, ptq_colored("Boule : aucune", 0xb8b0a6))
    end
    return table.concat(lines, "\n")
end

-- Rect of tab i of a team (UI pixels, top left origin at (x0, top))
local function tab_origin (team, i, ww, wh)
    local V = C.coch_view
    local x0 = team == 1 and (-ww / 2 + 10) or (ww / 2 - 10 - TAB_W)
    local top
    if (team == 1)
    then
        top = wh / 2 - 100 - (i - 1) * (TAB_H + TAB_GAP)
    else
        -- (under the cochonnet inset)
        local small = math.min(V.inset_size, math.min(ww, wh) * 0.4)
        top = wh / 2 - V.inset_margin - small - 40 - 12 - (i - 1) * (TAB_H + TAB_GAP)
    end
    return x0, top
end

function ptq_roster_update (G, ww, wh)
    local shown = G ~= nil
    if (shown and roster.G ~= G) then roster_reset(G) end
    for team = 1, 2 do
        for i, t in ipairs(roster.tabs[team]) do
            local x0, top = tab_origin(team, i, ww, wh)
            local cy = top - TAB_H / 2
            t.rect = shown and { x0 = x0, x1 = x0 + TAB_W, y0 = top - TAB_H, y1 = top } or nil
            -- Outer to inner: role, head, boules, chevron
            local dir = team == 1 and 1 or -1
            local edge = team == 1 and x0 or (x0 + TAB_W)
            local function cx (off) return edge + dir * off end
            local k = (team - 1) * 3 + i - 1
            local z = 0.6 + k * 0.1
            local on = shown and (roster.sel[team] == nil or roster.sel[team] == i)
            local selected = shown and roster.sel[team] == i
            local p = shown and G.teams[team].players[i] or nil
            local function put (plane, x, y, w, h, dz, alpha)
                plane.translation = vec3.new(x, y, z + dz)
                plane.scaling = vec3.new(w, h, 1)
                plane.alpha = shown and alpha or 0
            end
            put(t.frame, x0 + TAB_W / 2, cy, TAB_W + 6, TAB_H + 6, 0, selected and 1 or 0)
            put(t.bg_on, x0 + TAB_W / 2, cy, TAB_W, TAB_H, 0.01, on and 1 or 0)
            put(t.bg_off, x0 + TAB_W / 2, cy, TAB_W, TAB_H, 0.02, on and 0 or 1)
            local icon_a = on and 1 or 0.35
            put(t.role, cx(6 + 17), cy, 34, 34, 0.03, icon_a)
            if (t.face ~= nil) then put(t.face, cx(6 + 34 + 6 + 23), cy, 46, 46, 0.04, icon_a) end
            for n, pip in ipairs(t.pips) do
                local has = p ~= nil and n <= p.boules_left
                local py = cy + (n == 1 and 9 or -9)
                put(pip.on, cx(6 + 34 + 6 + 46 + 8 + PIP / 2), py, PIP, PIP, 0.05 + n * 0.01, (has and 1 or 0) * icon_a)
                put(pip.used, cx(6 + 34 + 6 + 46 + 8 + PIP / 2), py, PIP, PIP, 0.07 + n * 0.01, (has or p == nil) and 0 or icon_a)
            end
            local chev_cx = cx(TAB_W - 6 - 15)
            put(t.chev, chev_cx, cy, 30, 30, 0.09, (roster.open[team] and selected) and 1 or 0.7)
            t.chev_rect = { x0 = chev_cx - 20, x1 = chev_cx + 20, y0 = top - TAB_H, y1 = top }
        end
        -- Loadout panel, beside the selected tab
        local panel = roster.panels[team]
        local i = roster.sel[team]
        local vis = shown and roster.open[team] and i ~= nil
        if (vis)
        then
            local x0, top = tab_origin(team, i, ww, wh)
            local px = team == 1 and (x0 + TAB_W + 8) or (x0 - 8 - PANEL_W)
            local py = top
            local z = 1.7 + (team - 1) * 0.2
            local p = G.teams[team].players[i]
            panel.bg.scaling = vec3.new(PANEL_W, PANEL_H, 1)
            panel.bg.translation = vec3.new(px + PANEL_W / 2, py - PANEL_H / 2, z)
            panel.bg.alpha = 1
            for role, r in pairs(panel.roles) do
                r.translation = vec3.new(px + 22, py - 22, z + 0.02 + (role == "pointeur" and 0 or role == "milieu" and 0.01 or 0.02))
                r.scaling = vec3.new(30, 30, 1)
                r.alpha = role == p.role and 1 or 0
            end
            set_text(panel.head, ptq_colored(p.name .. (p == ptq_team_leader(G, team) and "  *" or ""), C.colors.team_hud[team]))
            set_text(panel.body, loadout_text(G, team, i))
            place(panel.head, px + 42, py - 6, z + 0.04)
            place(panel.body, px + 12, py - 40, z + 0.06)
            panel.head.plane.alpha = 1
            panel.body.plane.alpha = 1
        else
            panel.bg.alpha = 0
            for _, r in pairs(panel.roles) do r.alpha = 0 end
            panel.head.plane.alpha, panel.body.plane.alpha = 0, 0
        end
    end
end

-- The tab under the cursor: team, player, part ("icon" or "toggle"); nil if none
function ptq_roster_under_cursor (ww, wh)
    local cx, cy = window:getCursorPos()
    local x, y = cx - ww / 2, wh / 2 - cy
    for team = 1, 2 do
        for i, t in ipairs(roster.tabs[team]) do
            local r = t.rect
            if (r ~= nil and x >= r.x0 and x <= r.x1 and y >= r.y0 and y <= r.y1)
            then
                local c = t.chev_rect
                return team, i, (x >= c.x0 and x <= c.x1) and "toggle" or "icon"
            end
        end
    end
    return nil
end

-- A click on a tab (see ptq_roster_under_cursor)
function ptq_roster_select (G, team, i, part)
    if (roster.G ~= G) then roster_reset(G) end
    if (part == "toggle")
    then
        if (roster.sel[team] == i and roster.open[team])
        then
            roster.open[team] = false
        else
            roster.sel[team], roster.open[team] = i, true
        end
    elseif (roster.sel[team] == i)
    then
        roster.sel[team], roster.open[team] = nil, false
    else
        roster.sel[team] = i
    end
end

-- The thrower changed (Tab, a click or the next turn): the roster follows
function ptq_on_thrower_changed (G)
    if (roster.G ~= G) then roster_reset(G) end
    if (G.thrower ~= nil) then roster.sel[G.thrower.team] = G.thrower.player end
end

-- Crosses on the court at the border spot where a ball died, kept until the
-- next mène: in the boule's team color (red: the cochonnet)
local out_cross = { make_cross(C.colors.team_hud[1]), make_cross(C.colors.team_hud[2]) }
local out_marks, out_marks_n = {}, 0
for i = 1, 16 do
    local m = ptq_add(GL.Plane.new(cross_texture))
    m.rotation = vec3.new(-90, 0, 0)
    m.alpha = 0
    out_marks[i] = m
end
function ptq_out_mark (x, y, team)
    out_marks_n = out_marks_n % #out_marks + 1
    local m = out_marks[out_marks_n]
    m.texture = out_cross[team] or cross_texture
    m.translation = ptq_world(x, y, ptq_ground_z(x, y, C.fx.out_mark_size / 2) + 0.01)
    local s = C.fx.out_mark_size * S
    m.scaling = vec3.new(s, s, 1)
    m.rotation = vec3.new(-90, 0, math.random(-15, 15))
    m.alpha = 1
end
function ptq_out_marks_clear ()
    for _, m in ipairs(out_marks) do m.alpha = 0 end
end

function ptq_hud_update (G, dt, ww, wh)
    local H = ptq_hud
    if (G ~= nil)
    then
        set_text(H.score, string.format("%d - %d", G.scores[1], G.scores[2]))
        for team = 1, 2 do
            set_text(H.names[team], ptq_colored(G.teams[team].name, C.colors.team_hud[team]))
            set_text(H.tags[team], ptq_colored("ÉQUIPE", C.colors.team_hud[team]))
        end
        set_text(H.sub, string.format("Mène %d  -  %d points pour gagner", G.mene, C.rules.target_score))
    end
    place(H.score, -H.score.w / 2, wh / 2 - 30)
    place(H.names[1], -H.score.w / 2 - 10 - H.names[1].w, wh / 2 - 30)
    place(H.names[2], H.score.w / 2 + 10, wh / 2 - 30)
    place(H.tags[1], -H.score.w / 2 - 10 - H.tags[1].w, wh / 2 + 4)
    place(H.tags[2], H.score.w / 2 + 10, wh / 2 + 4)
    place(H.sub, -H.sub.w / 2, wh / 2 - 118)
    -- Boule icons: a row under each name (team 1 ends at the gap, team 2 starts there)
    for team = 1, 2 do
        local slots = G ~= nil and boule_slots(G, team) or {}
        local row_w = 6 * BOULE_ICON + 5 * 4
        local x0 = team == 1 and (-H.score.w / 2 - 10 - row_w) or (H.score.w / 2 + 10)
        for k = 1, 6 do
            local icon = ptq_boule_icons[team][k]
            local st = slots[k]
            local pos = vec3.new(x0 + (k - 1) * (BOULE_ICON + 4) + BOULE_ICON / 2, wh / 2 - 104, 1)
            -- (own depth each: transparent planes write depth)
            local z = 1.5
            for _, plane in ipairs({ icon.on, icon.used, icon.cross }) do
                plane.translation = vec3.new(pos.x, pos.y, z)
                plane.scaling = vec3.new(BOULE_ICON, BOULE_ICON, 1)
                z = z + 0.05
            end
            icon.on.alpha = (G ~= nil and not st) and 1 or 0
            icon.used.alpha = (G ~= nil and st) and 1 or 0
            icon.cross.alpha = st == "dead" and 1 or 0
        end
    end
    ptq_roster_update(G, ww, wh)

    -- Buttons: a centered row above the prompt
    local shown = {}
    for _, b in ipairs(ptq_buttons) do if (b.id ~= nil) then table.insert(shown, b) end end
    local row_w = #shown * BTN_W + math.max(0, #shown - 1) * BTN_GAP
    local hover = ptq_button_under_cursor(ww, wh)
    for i, b in ipairs(ptq_buttons) do
        local visible = b.id ~= nil
        b.bg.alpha = visible and (hover == b.id and 1 or 0.85) or 0
        b.text.plane.alpha = visible and 1 or 0
        b.rect = nil
    end
    for i, b in ipairs(shown) do
        local x0 = -row_w / 2 + (i - 1) * (BTN_W + BTN_GAP)
        local top = -wh / 2 + 200
        b.rect = { x0 = x0, x1 = x0 + BTN_W, y0 = top - BTN_H, y1 = top }
        b.bg.scaling = vec3.new(BTN_W, BTN_H, 1)
        b.bg.translation = vec3.new(x0 + BTN_W / 2, top - BTN_H / 2, 1.0)
        place(b.text, x0, top, 1.5)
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
