-- Pétanque: the match intro & the coin toss.
-- Heads of both teams in a staircase (the player's on the left stepping
-- down toward the center, the AI's mirrored), a plasma ball in the middle
-- (petanque_plasma material) joined to both teams by crackling electric
-- arcs, "VS"; then the ball shrinks into a coin: pile ou face decides who
-- throws the cochonnet first (perks can rig it, see ptq_coin_toss).
-- Run in the scene's environment (ptq_require). Click / Space skips to the
-- toss.

local C = petanque_config
local I = nil      -- the running intro

local function smooth (a, b, x) return ptq_smoothstep(a, b, x) end
local function ease_out_back (u)
    u = ptq_clamp(u, 0, 1)
    local c = 1.7
    return 1 + (c + 1) * (u - 1) ^ 3 + c * (u - 1) ^ 2
end

-- Head of a player: the portrait drawn by a small SubScene framed on its
-- head (SceneRenderer: right aspect), cut round by the mask
local function make_head (portrait_id)
    local P = C.portraits[portrait_id]
    if (P == nil) then return nil end
    local h = {}
    h.cam = GL.Camera.new()
    h.cam.proj_type = GL.Projection.Perspective
    h.cam.fov = 30
    h.cam.z_near = 1
    h.cam.z_far = 10000
    h.scene = SceneRenderer.new(h.cam)
    h.scene.shadows = false
    h.scene.depth_of_field = false
    h.scene.ambient = vec3.new(1, 1, 1)
    h.plane = GL.Plane.new(P.file)
    -- Pixels as world units: width = image width (the smaller side for
    -- tall images is the width, else the height)
    local small = math.min(P.w, P.h)
    h.plane.scaling = vec3.new(small, small, 1)
    h.scene:addPlane(h.plane)
    h.scene:setCastShadow(h.plane, false)
    local hx, hy, size = P.head[1] - P.w / 2, P.h / 2 - P.head[2], P.head[3]
    h.cam.position = vec3.new(hx, hy, (size / 2) / math.tan(math.rad(15)))
    h.view = SubScene.new(256, 256)
    h.view:addRenderer(h.scene)
    h.view:setMask(petanque_tex.disc(128, 0xffffff, 0.04))
    return h
end

local function text_plane (w, h, size, color)
    local area = TR.Area.new(w, h)
    local fmt = TR.Fmt.new()
    fmt.charsize = size
    fmt.alignment = TR.Alignment.Center
    fmt.has_outline = true
    fmt.outline_size = 3
    area:setFmt(fmt)
    local plane = GL.Plane.new(area)
    plane.scaling = vec3.new(h, h, 1)
    return { area = area, plane = plane, w = w, h = h, color = color }
end

function ptq_intro_active () return I ~= nil end

function ptq_intro_stop ()
    if (I == nil) then return end
    window:removeRenderer(I.renderer)
    for _, head in ipairs(I.heads) do
        if (head.sub ~= nil) then head.sub.view:clearRenderers() end
    end
    I = nil
end

function ptq_intro_start (G)
    ptq_intro_stop()
    I = { t = 0, phase = "heads", heads = {}, arcs = {}, arc_t = 0, call = nil, flip_t = 0, click_armed = false }
    I.renderer = GL.PlaneRenderer.new(ui_cam, true)
    window:addRenderer(I.renderer)
    local planes = {}
    local function add (p) table.insert(planes, p) return p end
    I.dark = add(GL.Plane.new(ptq_color_texture(0x0a0c14)))
    -- Glow behind the ball
    I.glow = add(GL.Plane.new(petanque_tex.disc(256, 0x3a6fff, 1.0)))
    -- Arcs: strands of thin planes, 2 per side, glow below
    local core_tex = ptq_color_texture(0xe6f6ff)
    local glow_tex = ptq_color_texture(0x6fb8ff)
    for side = 1, 2 do
        for strand = 1, 2 do
            local s = { side = side, segs = {}, glows = {} }
            for k = 1, 14 do
                s.glows[k] = add(GL.Plane.new(glow_tex))
                s.glows[k].alpha = 0
            end
            for k = 1, 14 do
                s.segs[k] = add(GL.Plane.new(core_tex))
                s.segs[k].alpha = 0
            end
            table.insert(I.arcs, s)
        end
    end
    -- Plasma ball
    I.plasma = MaterialTexture.new("petanque_plasma", 384, 384)
    I.plasma:set("energy", 0)
    I.ball = add(GL.Plane.new(I.plasma.texture))
    -- Heads: backing disc (team color), head, frame ring, name, perks
    for team = 1, 2 do
        for i, p in ipairs(G.teams[team].players) do
            local cfg = C.teams[team].players[i]
            local portrait = cfg.portrait or C.teams[1].players[i].portrait
            local head = { team = team, index = i }
            head.back = add(GL.Plane.new(petanque_tex.disc(128, C.colors.team_hud[team], 0.02)))
            head.sub = make_head(portrait)
            if (head.sub ~= nil) then head.face = add(GL.Plane.new(head.sub.view.texture)) end
            head.ring = add(GL.Plane.new(petanque_tex.ring(128, team == 1 and 0xdff3ff or 0xffe2c4, 0.07)))
            head.name = text_plane(360, 96, 27)
            local perks = {}
            for _, k in ipairs(p.perks or {}) do table.insert(perks, C.perks[k] and C.perks[k].label or k) end
            head.name.area.string = ptq_colored(p.name, C.colors.team_hud[team]) ..
                (#perks > 0 and ("\n" .. ptq_colored(table.concat(perks, ", "), 0xffe28a)) or "")
            table.insert(I.heads, head)
        end
    end
    -- Names after every head: transparent planes write depth, they must not
    -- hide the next heads
    for _, head in ipairs(I.heads) do add(head.name.plane) end
    I.vs = text_plane(500, 120, 100)
    I.vs.area.string = ptq_colored("VS", 0xfff3a0)
    add(I.vs.plane)
    I.names = { text_plane(700, 60, 44), text_plane(700, 60, 44) }
    for team = 1, 2 do
        I.names[team].area.string = ptq_colored(G.teams[team].name, C.colors.team_hud[team])
        add(I.names[team].plane)
    end
    -- Coin: base disc, emblem (pile: a ring, face: a sun disc)
    I.coin = add(GL.Plane.new(petanque_tex.disc(256, 0xd9a93b, 0.02)))
    I.coin_pile = add(GL.Plane.new(petanque_tex.ring(256, 0x8a6418, 0.18)))
    I.coin_face = add(GL.Plane.new(petanque_tex.disc(256, 0xf6d36b, 0.3)))
    I.label = text_plane(1400, 110, 40)
    add(I.label.plane)
    I.renderer.planes = planes
    for _, p in ipairs(planes) do p.alpha = 0 end
    I.order = {}
    -- Heads step in alternating sides, from the top of each staircase
    for i = 1, 3 do
        table.insert(I.order, I.heads[i])
        table.insert(I.order, I.heads[3 + i])
    end
end

-- Midpoint displacement between two points: n segments (power of 2)
local function bolt (x0, y0, x1, y1, n, rough)
    local pts = { { x0, y0 }, { x1, y1 } }
    local amp = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2) * rough
    while (#pts - 1 < n) do
        local out = { pts[1] }
        for k = 1, #pts - 1 do
            local a, b = pts[k], pts[k + 1]
            local dx, dy = b[1] - a[1], b[2] - a[2]
            local len = math.sqrt(dx * dx + dy * dy)
            local off = (math.random() * 2 - 1) * amp
            table.insert(out, { (a[1] + b[1]) / 2 - dy / len * off, (a[2] + b[2]) / 2 + dx / len * off })
            table.insert(out, b)
        end
        pts = out
        amp = amp * 0.55
    end
    return pts
end

local function set_segment (plane, a, b, width, alpha, z)
    local dx, dy = b[1] - a[1], b[2] - a[2]
    plane.translation = vec3.new((a[1] + b[1]) / 2, (a[2] + b[2]) / 2, z)
    plane.rotation = vec3.new(0, 0, math.deg(math.atan(dy, dx)))
    plane.scaling = vec3.new(math.sqrt(dx * dx + dy * dy) + width * 0.5, width, 1)
    plane.alpha = alpha
end

-- Every frame while the intro runs; true once it's over (the toss done).
-- Sets G.starting_team.
function ptq_intro_update (G, dt, ww, wh)
    if (I == nil) then return true end
    local IC = C.intro
    I.t = I.t + dt
    local t = I.t
    local click = window:clickIsHeld(GL.LEFT_CLICK)
    if (not click) then I.click_armed = true end
    local pressed = I.click_armed and window:clickIsPressed(GL.LEFT_CLICK)
    if (pressed) then I.click_armed = false end

    -- Skip the show: straight to the toss
    if (I.phase == "heads" and t > 0.3 and (pressed or window:keyIsPressed(GL.KEY_SPACE)))
    then
        I.t = IC.end_at
        t = I.t
        pressed = false
    end

    local scale = wh / 1080
    local shake = (t > IC.arc_at and t < IC.arc_at + 0.5) and (1 - (t - IC.arc_at) / 0.5) * 8 * scale or 0
    local sx, sy = (math.random() - 0.5) * shake, (math.random() - 0.5) * shake

    -- Dark backdrop
    I.dark.scaling = vec3.new(ww * 1.2, wh * 1.2, 1)
    I.dark.translation = vec3.new(0, 0, 0.1)
    local fade_out = I.phase == "done" and 0 or 1
    I.dark.alpha = 0.82 * smooth(0, 0.3, t) * fade_out

    -- Heads in a staircase
    local head_size = 190 * scale
    local ball_y = -40 * scale
    local inner = {}
    for k, head in ipairs(I.order) do
        local i, team = head.index, head.team
        local side = team == 1 and -1 or 1
        local x = side * (ww * 0.42 - (i - 1) * ww * 0.11)
        local y = wh * 0.24 - (i - 1) * wh * 0.17
        if (i == 3) then inner[team] = { x, y } end
        local start = 0.4 + (k - 1) * IC.head_step
        local u = (t - start) / 0.35
        local appear = ptq_clamp(u, 0, 1)
        local pop = ease_out_back(u)
        local slide = (1 - smooth(0, 1, appear)) * side * 220 * scale
        local s = head_size * (0.6 + 0.4 * pop) * (u > 0 and 1 or 0)
        local a = appear * fade_out
        local hx, hy = x + slide + sx, y + sy
        head.back.translation = vec3.new(hx, hy, 0.3)
        head.back.scaling = vec3.new(s * 1.08, s * 1.08, 1)
        head.back.alpha = a
        if (head.face ~= nil)
        then
            -- Mirrored on the right: everyone faces the center
            head.face.translation = vec3.new(hx, hy, 0.35)
            head.face.scaling = vec3.new(team == 2 and -s or s, s, 1)
            head.face.alpha = a
            head.sub.view:render()
        end
        head.ring.translation = vec3.new(hx, hy, 0.4)
        head.ring.scaling = vec3.new(s * 1.12, s * 1.12, 1)
        head.ring.alpha = a
        local nh = head.name.h * scale
        head.name.plane.translation = vec3.new(hx, hy - head_size * 0.6 - nh * 0.45, 0.45)
        head.name.plane.scaling = vec3.new(nh, nh, 1)
        head.name.plane.alpha = a
    end

    -- Arcs & plasma ball
    local lit = smooth(IC.arc_at, IC.arc_at + 0.25, t) * (1 - smooth(IC.end_at - 0.3, IC.end_at, t))
    I.arc_t = I.arc_t - dt
    local regen = I.arc_t <= 0
    if (regen) then I.arc_t = 0.06 end
    for _, s in ipairs(I.arcs) do
        local from = inner[s.side]
        if (from ~= nil and lit > 0.01)
        then
            if (regen or s.pts == nil)
            then
                local fx = from[1] + (s.side == 1 and 1 or -1) * head_size * 0.55
                s.pts = bolt(fx, from[2], 0, ball_y, 8, 0.18)
            end
            for k = 1, #s.segs do
                local a, b = s.pts[k], s.pts[k + 1]
                if (a ~= nil and b ~= nil)
                then
                    local flick = 0.6 + 0.4 * math.random()
                    set_segment(s.glows[k], { a[1] + sx, a[2] + sy }, { b[1] + sx, b[2] + sy }, 14 * scale, 0.25 * lit * flick * fade_out, 0.5)
                    set_segment(s.segs[k], { a[1] + sx, a[2] + sy }, { b[1] + sx, b[2] + sy }, 3.5 * scale, lit * flick * fade_out, 0.55)
                else
                    s.segs[k].alpha, s.glows[k].alpha = 0, 0
                end
            end
        else
            for k = 1, #s.segs do s.segs[k].alpha, s.glows[k].alpha = 0, 0 end
        end
    end
    local grow = smooth(IC.arc_at, IC.arc_at + 0.6, t)
    local shrink = smooth(IC.end_at - 0.5, IC.end_at, t)
    local ball_size = 300 * scale * (0.2 + 0.8 * grow) * (1 - 0.75 * shrink)
    I.plasma:set("energy", grow * (1 - shrink))
    I.plasma:update(dt)
    I.ball.translation = vec3.new(sx, ball_y + sy, 0.6)
    I.ball.scaling = vec3.new(ball_size, ball_size, 1)
    I.ball.alpha = (t > IC.arc_at and 1 or 0) * fade_out * (1 - shrink)
    I.glow.translation = vec3.new(0, ball_y, 0.2)
    I.glow.scaling = vec3.new(ball_size * 2.2, ball_size * 2.2, 1)
    I.glow.alpha = 0.35 * grow * (1 - shrink) * fade_out

    -- VS & team names
    local vs = smooth(IC.vs_at, IC.vs_at + 0.2, t) * (1 - shrink) * fade_out
    I.vs.plane.translation = vec3.new(0, wh * 0.3, 0.7)
    local vs_pop = 1 + 0.4 * (1 - smooth(IC.vs_at, IC.vs_at + 0.3, t))
    I.vs.plane.scaling = vec3.new(120 * scale * vs_pop, 120 * scale * vs_pop, 1)
    I.vs.plane.alpha = vs
    for team = 1, 2 do
        local n = I.names[team]
        n.plane.translation = vec3.new((team == 1 and -1 or 1) * ww * 0.25, wh * 0.42, 0.7)
        n.plane.scaling = vec3.new(60 * scale, 60 * scale, 1)
        n.plane.alpha = vs
    end

    -- Coin toss
    local coin_a, coin_x_scale, coin_y, side = 0, 1, ball_y, "pile"
    if (t >= IC.end_at and I.phase == "heads") then I.phase = "call" end
    if (I.phase == "call")
    then
        coin_a = 1
        I.label.area.string = "Pile ou face ?   P : pile   -   F : face   (ou clic à gauche / à droite)"
        local call = nil
        if (not G.teams[1].human) then call = "face" end
        if (window:keyIsPressed(GL.KEY_P)) then call = "pile" end
        if (window:keyIsPressed(GL.KEY_F)) then call = "face" end
        if (pressed)
        then
            local cx = window:getCursorPos()
            call = cx < ww / 2 and "pile" or "face"
        end
        if (ptq_intro_forced_call ~= nil) then call = ptq_intro_forced_call end
        if (call ~= nil)
        then
            I.call = call
            I.winner, I.side, I.forced = ptq_coin_toss(G, call, ptq_rng)
            print(string.format("petanque: coin toss, team 1 calls %s: %s, team %d wins%s", call, I.side, I.winner,
                I.forced and " (rigged by perks)" or ""))
            I.phase = "flip"
            I.flip_t = 0
            I.label.area.string = (G.teams[1].human and "Vous avez dit " or (G.teams[1].name .. " dit ")) .. call .. "..."
        end
    elseif (I.phase == "flip" or I.phase == "result")
    then
        coin_a = 1
        I.flip_t = I.flip_t + dt
        local u = ptq_clamp(I.flip_t / IC.flip_time, 0, 1)
        -- Half turns: even keeps the starting side (pile), odd shows face
        local halves = I.side == "pile" and 10 or 11
        local ang = (1 - (1 - u) ^ 2) * halves * math.pi
        coin_x_scale = math.abs(math.cos(ang))
        side = (math.floor(ang / math.pi + 0.5) % 2 == 0) and "pile" or "face"
        coin_y = ball_y + math.sin(u * math.pi) * 260 * scale
        if (I.phase == "flip" and u >= 1)
        then
            I.phase = "result"
            I.result_t = 0
            local text = string.format("%s !  %s commence", I.side == "pile" and "Pile" or "Face", G.teams[I.winner].name)
            if (I.forced ~= nil)
            then
                local names = {}
                for _, f in ipairs(I.forced) do
                    local perk = C.perks[f.perk]
                    table.insert(names, (perk and perk.label or f.perk) .. " (" .. G.teams[f.team].name .. ")")
                end
                text = text .. "\n" .. ptq_colored(table.concat(names, ", ") .. " !", 0xffe28a)
            end
            I.label.area.string = text
        end
        if (I.phase == "result")
        then
            I.result_t = I.result_t + dt
            if (I.result_t > IC.result_time or (I.result_t > 0.5 and pressed))
            then
                I.phase = "done"
                G.starting_team = I.winner
            end
        end
    end
    local cs = 170 * scale
    I.coin.translation = vec3.new(0, coin_y, 0.8)
    I.coin.scaling = vec3.new(cs * coin_x_scale, cs, 1)
    I.coin.alpha = coin_a * fade_out
    I.coin_pile.translation = vec3.new(0, coin_y, 0.85)
    I.coin_pile.scaling = vec3.new(cs * 0.7 * coin_x_scale, cs * 0.7, 1)
    I.coin_pile.alpha = (side == "pile" and coin_a or 0) * fade_out
    I.coin_face.translation = vec3.new(0, coin_y, 0.85)
    I.coin_face.scaling = vec3.new(cs * 0.55 * coin_x_scale, cs * 0.55, 1)
    I.coin_face.alpha = (side == "face" and coin_a or 0) * fade_out
    I.label.plane.translation = vec3.new(0, -wh * 0.3, 0.9)
    I.label.plane.scaling = vec3.new(110 * scale, 110 * scale, 1)
    I.label.plane.alpha = coin_a * fade_out

    if (I.phase == "done")
    then
        ptq_intro_stop()
        return true
    end
    return false
end
