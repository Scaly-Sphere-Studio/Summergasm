-- Pétanque: throwing a ball. Aiming (slingshot drag + loft), its preview
-- (landing marker on the court, arc in the side view), the throw itself
-- (also used by the AI), and the steering after release (mouse held: the
-- ball's path bends, less and less, see PetanqueSim:steer).
-- Run in the scene's environment (ptq_require), after the scene created
-- sim, terrain, cam_main, scene_main, ui_renderer & ptq_add.

local C = petanque_config

ptq_throw = {
    loft = 2,               -- index in C.lofts
    ready = nil,            -- ball waiting to be thrown by the player
    aiming = false,
    drag_from = nil,
    power = 0, angle = 0, spin = 0,
    click_armed = false,
    -- Ball thrown last: its origin & angle (side view), trail of its flight
    flying = nil,
    origin = { C.circle_x, C.circle_y },
    flight_angle = 0,
    trail = {},
    trail_t = 0,
    steer_armed = false,
    steer_input = 0,
    side_alpha = 0,
    side_hold = 0,
    preview = nil,          -- last prediction while aiming
    human = true,           -- the thrown ball is steered by the player
}

-- Aim dots on the ground, the landing marker
local aim_texture = petanque_tex.disc(32, 0xffffff, 0.3)
ptq_aim_dots = {}
ptq_aim_dots_line = 14      -- (dots used for the plain line to the landing point)
for i = 1, 40 do
    local dot = ptq_add(GL.Plane.new(aim_texture))
    dot.rotation = vec3.new(-90, 0, 0)
    dot.alpha = 0
    ptq_aim_dots[i] = dot
end
-- Cochonnet range: two dotted arcs around the circle, at the rules' min &
-- max distances (shown while the cochonnet is thrown)
ptq_range = { alpha = 0, arcs = {} }
local range_texture = petanque_tex.disc(32, 0xfff1c2, 0.3)
for a = 1, 2 do
    local arc = {}
    for i = 1, 36 do
        local dot = ptq_add(GL.Plane.new(range_texture))
        dot.rotation = vec3.new(-90, 0, 0)
        dot.alpha = 0
        arc[i] = dot
    end
    ptq_range.arcs[a] = arc
end

local function range_update (dt)
    local R = C.rules
    local show = G ~= nil and (G.state == "coch_aim" or G.state == "coch_flight")
    ptq_range.alpha = ptq_clamp(ptq_range.alpha + (show and dt or -dt) / 0.3, 0, 1)
    local alpha = ptq_range.alpha * (0.6 + 0.15 * math.sin(time * 3))
    for a, arc in ipairs(ptq_range.arcs) do
        local r = a == 1 and R.cochonnet_min or R.cochonnet_max
        -- Within the court's width (and length)
        local half = math.asin(ptq_clamp((C.court_y / 2 - 0.08) / r, 0, 1))
        for i, dot in ipairs(arc) do
            if (ptq_range.alpha > 0)
            then
                local ang = ptq_lerp(-half, half, (i - 1) / (#arc - 1))
                local x, y = C.circle_x + r * math.cos(ang), C.circle_y + r * math.sin(ang)
                local inside = x < C.court_x - 0.05 and math.abs(y) < C.court_y / 2
                dot.translation = ptq_world(x, y, ptq_ground_z(x, y, 0.02) + 0.005)
                local s = 0.04 * S
                dot.scaling = vec3.new(s, s, 1)
                dot.alpha = inside and alpha or 0
            else
                dot.alpha = 0
            end
        end
    end
end

ptq_land_marker = ptq_add(GL.Plane.new(petanque_tex.ring(96, 0xffe28a, 0.18)))
ptq_land_marker.rotation = vec3.new(-90, 0, 0)
ptq_land_marker.alpha = 0

-- Steering feedback: a ring around the ball shrinking with the control
-- left, dots on the side it bends toward
ptq_steer_ring = ptq_add(GL.Plane.new(petanque_tex.ring(96, 0x8fe3ff, 0.12)))
ptq_steer_ring.rotation = vec3.new(-90, 0, 0)
ptq_steer_ring.alpha = 0
ptq_steer_dots = {}
for i = 1, 3 do
    local dot = ptq_add(GL.Plane.new(petanque_tex.disc(32, 0x8fe3ff, 0.3)))
    dot.rotation = vec3.new(-90, 0, 0)
    dot.alpha = 0
    ptq_steer_dots[i] = dot
end
ptq_steer_flash = 0

-- Side view: drawn by the sim into a texture, shown at the bottom left
ptq_side = { w = 640, h = 190 }
ptq_side.texture = GL.Texture.new()
sim:renderSide(ptq_side.texture, ptq_side.w, ptq_side.h, C.circle_x, C.circle_y, 0, nil, nil, 9, 3)
ptq_side.plane = GL.Plane.new(ptq_side.texture)
ptq_side.plane.alpha = 0
ptq_side.label_area = TR.Area.new(600, 30)
do
    local fmt = TR.Fmt.new()
    fmt.charsize = 18
    fmt.has_outline = true
    ptq_side.label_area:setFmt(fmt)
end
ptq_side.label = GL.Plane.new(ptq_side.label_area)
ptq_side.label.alpha = 0
ptq_side.label_text = nil
ui_renderer:addPlane(ptq_side.plane)
ui_renderer:addPlane(ptq_side.label)

-- Roles: which lofts a role can throw (config: role_lofts)
function ptq_loft_allowed (role, loft)
    -- The cochonnet: one loft for everyone
    if (cochonnet ~= nil and ptq_throw.ready == cochonnet and C.cochonnet_loft ~= nil)
    then
        return loft == C.cochonnet_loft
    end
    local list = role and C.role_lofts[role]
    if (list == nil) then return true end
    for _, i in ipairs(list) do
        if (i == loft) then return true end
    end
    return false
end

-- Role of the player about to throw (nil: free play, no restriction)
function ptq_thrower_role ()
    if (G == nil or G.thrower == nil) then return nil end
    local team = G.teams[G.thrower.team]
    local p = team and team.players[G.thrower.player]
    return p and p.role or nil
end

-- The loft a role can throw closest to loft
function ptq_loft_for_role (role, loft)
    local best
    for i = 1, #C.lofts do
        if (ptq_loft_allowed(role, i) and (best == nil or math.abs(i - loft) < math.abs(best - loft))) then best = i end
    end
    return best or loft
end

-- Loft icons under the side view: the ball's path in profile (a hop then a
-- roll for the roulette, a high arc for the plombée), drawn with SDF shapes.
-- A loft the role can't throw is greyed out & crossed.
local function loft_icon (apex, land, roll, enabled)
    local ground, path, ball = 0.5, 0xffe28a, 0xf4f4f4
    if (not enabled) then ground, path, ball = 0x4a4a4a, 0x6b6b6b, 0x7a7a7a end
    local shapes = {
        { shape = "circle", r = 0.97, color = 0x12161a, alpha = 0.85 },
        { shape = "segment", x1 = -0.8, y1 = 0.62, x2 = 0.8, y2 = 0.62, r = 0.035, color = ground },
    }
    -- The flight: a parabola from the hand to where it lands
    local x0, y0, steps = -0.72, 0.5, 14
    local px, py = x0, y0
    for k = 1, steps do
        local u = k / steps
        local x = ptq_lerp(x0, land, u)
        local y = y0 - 4 * apex * u * (1 - u)
        table.insert(shapes, { shape = "segment", x1 = px, y1 = py, x2 = x, y2 = y, r = 0.05, color = path })
        px, py = x, y
    end
    -- The roll after landing: dashes along the ground
    local bx = land
    if (roll > 0)
    then
        for d = 0, 2 do
            local a = land + roll * (d * 0.36 + 0.06)
            local b = land + roll * (d * 0.36 + 0.24)
            table.insert(shapes, { shape = "segment", x1 = a, y1 = 0.5, x2 = b, y2 = 0.5, r = 0.04, color = path })
        end
        bx = land + roll
    end
    table.insert(shapes, { shape = "circle", x = bx, y = 0.48, r = 0.15, color = ball })
    if (not enabled)
    then
        -- The cross: dark edge under a red one
        for _, s in ipairs({ { -0.72, -0.72, 0.72, 0.72 }, { -0.72, 0.72, 0.72, -0.72 } }) do
            table.insert(shapes, { shape = "segment", x1 = s[1], y1 = s[2], x2 = s[3], y2 = s[4], r = 0.15, color = 0x000000, alpha = 0.7 })
        end
        for _, s in ipairs({ { -0.72, -0.72, 0.72, 0.72 }, { -0.72, 0.72, 0.72, -0.72 } }) do
            table.insert(shapes, { shape = "segment", x1 = s[1], y1 = s[2], x2 = s[3], y2 = s[4], r = 0.09, color = 0xe5483c })
        end
    end
    return petanque_tex.sdf(96, shapes)
end

-- Per loft (same order as C.lofts): flight apex, landing x, roll length
local loft_icon_shapes = {
    { apex = 0.14, land = -0.3, roll = 0.85 },      -- roulette
    { apex = 0.55, land = 0.0,  roll = 0.5 },       -- demi-portée
    { apex = 1.0,  land = 0.5,  roll = 0 },         -- plombée
}
if (petanque_tex.sdf == nil) then error("petanque_tex.sdf is missing: rebuild Summergasm (src/Petanque/PetanqueLua.cpp)") end
ptq_loft_icons = { size = 56, alpha = 0, planes = {} }   -- planes: added to ui_renderer by views.lua
for i = 1, #C.lofts do
    local def = loft_icon_shapes[i]
    local icon = {}
    icon.on = GL.Plane.new(loft_icon(def.apex, def.land, def.roll, true))
    icon.off = GL.Plane.new(loft_icon(def.apex, def.land, def.roll, false))
    icon.on.alpha, icon.off.alpha = 0, 0
    -- Quad under the icon (plain texture, as the other HUD planes)
    icon.quad = GL.Plane.new(petanque_tex.disc(96, 0x12161a, 0.02))
    icon.quad.alpha = 0
    table.insert(ptq_loft_icons.planes, icon.quad)
    table.insert(ptq_loft_icons.planes, icon.on)
    table.insert(ptq_loft_icons.planes, icon.off)
    ptq_loft_icons[i] = icon
end
ptq_loft_icons.selected = GL.Plane.new(petanque_tex.ring(96, 0xffe28a, 0.09))
ptq_loft_icons.selected.alpha = 0
table.insert(ptq_loft_icons.planes, ptq_loft_icons.selected)

-- Origin of a throw: the circle, at the loft's release height
function ptq_throw_origin (loft)
    return C.circle_x, C.circle_y, ptq_circle_ground() + C.lofts[loft or ptq_throw.loft].release_z
end

-- Speed of a throw at power (0-1) with a loft
function ptq_throw_speed (power, loft)
    local T = C.throw
    return ptq_lerp(T.min_speed, C.lofts[loft].max_speed, power ^ (C.lofts[loft].curve or T.curve))
end

-- Throws ball now (the player's or the AI's), steered by the player if human
function ptq_throw_execute (ball, angle, speed, loft, spin, human)
    local ox, oy, oz = ptq_throw_origin(loft)
    local t = ptq_throw
    t.flying = ball
    if (ptq_carreau_reset ~= nil) then ptq_carreau_reset() end
    t.origin = { ox, oy }
    t.flight_angle = angle
    t.flight_loft = loft
    t.trail = { ox, oy, oz }
    t.trail_t = 0
    t.steer_armed = false
    t.steer_input = 0
    t.human = human
    t.ready = nil
    t.aiming = false
    t.side_hold = 0
    sim:throw(ball.id, ox, oy, oz, angle, speed, C.lofts[loft].angle, spin or 0)
end

-- Player's landing spread (radius, meters) for a flight landing at
-- (lx, ly) from (ox, oy): grows with the distance
-- loft & role given: 0 when the role throws that loft with full precision
-- (C.role_exact)
function ptq_throw_spread (ox, oy, lx, ly, loft, role)
    local T = C.throw
    for _, l in ipairs(role and C.role_exact[role] or {}) do
        if (l == loft) then return 0 end
    end
    return T.spread_base + T.spread_per_m * math.sqrt((lx - ox) ^ 2 + (ly - oy) ^ 2)
end

-- The player's throw: lands somewhere in the spread around the aimed
-- landing point (offset across: the angle, along: the speed, the flight
-- distance growing about as the speed squared)
local function throw_with_spread (b, t)
    local speed = ptq_throw_speed(t.power, t.loft)
    local angle = t.angle
    local ox, oy, oz = ptq_throw_origin(t.loft)
    local _, lx, ly = sim:predict(ox, oy, oz, angle, speed, C.lofts[t.loft].angle, t.spin, ptq_throw_mods, "flight")
    local d = math.sqrt((lx - ox) ^ 2 + (ly - oy) ^ 2)
    if (d > 0.05)
    then
        local rng = ptq_rng or math.random
        -- Uniform direction, radius biased toward the middle
        local r = ptq_throw_spread(ox, oy, lx, ly, t.loft, ptq_thrower_role()) * math.abs(rng() + rng() - 1)
        local a = rng() * 2 * math.pi
        local along, across = r * math.cos(a), r * math.sin(a)
        angle = angle + math.deg(math.atan(across, d))
        speed = speed * math.sqrt(math.max(0.1, (d + along) / d))
    end
    ptq_throw_execute(b, angle, speed, t.loft, t.spin, true)
end

-- The player throws ball next (aim with the mouse)
function ptq_throw_ready (ball)
    ptq_throw.ready = ball
    ptq_throw.aiming = false
    ptq_throw.power = 0
end

local function cursor_court ()
    local ww, wh = window:getDimensions()
    local cx, cy = window:getCursorPos()
    local hx, hy, hz = cursor_on_plane(cam_main, cx, cy, ww, wh, vec3.new(0, 0, 0), vec3.new(0, 1, 0))
    if (hx == nil) then return nil end
    return ptq_court(hx, hz)
end

-- The cursor on the court through the cochonnet close-up covering the window
-- (a square texture, centered, as wide as the inset plane)
local function cursor_court_close ()
    local ww, wh = window:getDimensions()
    local cx, cy = window:getCursorPos()
    local size = ptq_inset.scaling.x
    local tex = ptq_view.size
    -- The close-up renders square: SubScene rescales the camera's x by the
    -- window's ratio, but only while rendering. Out of it the projection is the
    -- window's, so the x of the cursor (in the texture's NDC) is brought back.
    local nx = ((cx - ww / 2) / size) * 2 / (ww / wh)
    local px = (nx * 0.5 + 0.5) * tex
    local py = ((cy - wh / 2) / size + 0.5) * tex
    local hx, hy, hz = cursor_on_plane(cam_coch, px, py, tex, tex, vec3.new(0, 0, 0), vec3.new(0, 1, 0))
    if (hx == nil) then return nil end
    return ptq_court(hx, hz)
end

-- The cursor on the court (x, y), through the close-up when it covers the window
function ptq_cursor_court ()
    if (ptq_view_open()) then return cursor_court_close() end
    return cursor_court()
end

-- The ball of list (balls) under the cursor (nil if none), in the main view or
-- through the close-up when it covers the window
function ptq_ball_at_cursor (list)
    local x, y
    if (ptq_view_open()) then x, y = cursor_court_close() else x, y = cursor_court() end
    if (x == nil) then return nil end
    local best, best_d
    for _, b in ipairs(list) do
        local bx, by = sim:getBall(b.id)
        if (bx ~= nil)
        then
            local d = math.sqrt((bx - x) ^ 2 + (by - y) ^ 2)
            if (d <= math.max(b.r * C.rules.pick_radius, 0.04) and (best == nil or d < best_d)) then best, best_d = b, d end
        end
    end
    return best
end

-- Cuts a predicted path (points {x, y, z, ...}, in place) at the first
-- contact of ball b with another ball (cochonnet included). Returns whether
-- the landing (lx, ly) is still on the path.
local function cut_at_contact (points, b, lx, ly, landed)
    if (b == nil) then return landed end
    local others = {}
    for _, o in ipairs(G and G.boules or {}) do if (o ~= b) then others[#others + 1] = o end end
    if (cochonnet ~= nil and cochonnet ~= b) then others[#others + 1] = cochonnet end
    local balls = {}
    for _, o in ipairs(others) do
        local x, y, z, _, _, _, phase = sim:getBall(o.id)
        if (x ~= nil and phase ~= "dead" and phase ~= "hand") then balls[#balls + 1] = { x = x, y = y, z = z, r = o.r } end
    end
    local land_i = nil
    for k = 1, #points, 3 do
        if (landed and land_i == nil and math.abs(points[k] - lx) < 1e-4 and math.abs(points[k + 1] - ly) < 1e-4) then land_i = k end
        for _, o in ipairs(balls) do
            local dx, dy, dz = points[k] - o.x, points[k + 1] - o.y, points[k + 2] - o.z
            if (dx * dx + dy * dy + dz * dz < (b.r + o.r) ^ 2)
            then
                for i = #points, k + 3, -1 do points[i] = nil end
                return landed and land_i ~= nil
            end
        end
    end
    return landed
end

-- Every frame: aiming, preview, steering, side view
function ptq_throw_update (dt)
    local t = ptq_throw
    local T = C.throw
    local click = window:clickIsHeld(GL.LEFT_CLICK)
    if (not click) then t.click_armed = true end

    -- Loft: wheel or 1-2-3
    -- (only the lofts of the thrower's role)
    local role = t.ready ~= nil and ptq_thrower_role() or nil
    local scroll = get_scroll()
    if (scroll ~= 0)
    then
        local dir = scroll > 0 and 1 or -1
        local i = t.loft + dir
        while (i >= 1 and i <= #C.lofts and not ptq_loft_allowed(role, i)) do i = i + dir end
        if (i >= 1 and i <= #C.lofts) then t.loft = i end
    end
    for i = 1, #C.lofts do
        if (window:keyIsPressed(GL["KEY_" .. i]) and ptq_loft_allowed(role, i)) then t.loft = i end
    end
    -- A new thrower (Tab / click): back to a loft of its role
    if (not ptq_loft_allowed(role, t.loft)) then t.loft = ptq_loft_for_role(role, t.loft) end

    -- Aiming: drag back from where the click started, release to throw
    local b = t.ready
    if (b ~= nil and t.click_armed and not t.aiming and window:clickIsPressed(GL.LEFT_CLICK))
    then
        local x, y = cursor_court()
        if (x ~= nil)
        then
            t.aiming = true
            t.drag_from = { x, y }
            t.power = 0
        end
    end
    local thrown = nil
    if (t.aiming and b ~= nil and t.forced == nil)
    then
        local x, y = cursor_court()
        if (x ~= nil)
        then
            local dx, dy = t.drag_from[1] - x, t.drag_from[2] - y
            local len = math.sqrt(dx * dx + dy * dy)
            t.power = ptq_clamp(len / T.max_drag, 0, 1)
            if (len > 1e-3)
            then
                t.angle = ptq_clamp(math.deg(math.atan(dy, dx)), -T.max_angle, T.max_angle)
            end
        end
        if (window:clickIsPressed(GL.RIGHT_CLICK))
        then
            -- Cancel: the throw is dropped, its aim stays shown (change the
            -- loft, see the new arc, aim again). Left click held is ignored
            -- until released.
            t.aiming = false
            t.click_armed = false
            if (t.power > 0) then t.last_aim = { power = t.power, angle = t.angle } end
            t.power = 0
        elseif (not click)
        then
            t.aiming = false
            t.last_aim = nil
            if (t.power >= T.min_power)
            then
                thrown = b
                throw_with_spread(b, t)
            end
            t.power = 0
        end
    end

    -- Debug / autotest: aiming forced ({ power =, angle =, [release = true] })
    if (t.forced ~= nil and b ~= nil)
    then
        t.aiming = true
        t.power, t.angle = t.forced.power, t.forced.angle
        if (t.forced.release)
        then
            t.forced = nil
            t.aiming = false
            thrown = b
            throw_with_spread(b, t)
        end
    end

    -- Preview: where it lands (alone on the court, no randomness)
    t.preview = nil
    local ox, oy, oz = ptq_throw_origin(t.loft)
    local pw, pa = nil, nil
    if (t.aiming and t.power > 0) then pw, pa = t.power, t.angle
    elseif (not t.aiming and t.last_aim ~= nil and b ~= nil) then pw, pa = t.last_aim.power, t.last_aim.angle end
    if (b == nil) then t.last_aim = nil end
    -- Lofts & roles that see the path: predict until it stops (or touches a ball)
    local roll_share = role ~= nil and C.roll_preview[t.loft] and C.roll_preview[t.loft][role] or nil
    if (pw ~= nil)
    then
        local mode = roll_share and "full" or "flight"
        local points, lx, ly, sx, sy, out, landed
        if (sim.ghostThrow ~= nil and b ~= nil)
        then
            -- The throw itself run ahead (other balls, the ground's random
            -- kicks, its own marks), ending at its first contact: the path
            -- the ball will take if released now
            points, lx, ly, sx, sy, out, landed = sim:ghostThrow(b.id, ox, oy, oz, pa,
                ptq_throw_speed(pw, t.loft), C.lofts[t.loft].angle, t.spin, ptq_throw_mods, mode)
        else
            -- (older executable: alone on the court, cut at the first contact)
            points, lx, ly, sx, sy, out, landed = sim:predict(ox, oy, oz, pa,
                ptq_throw_speed(pw, t.loft), C.lofts[t.loft].angle, t.spin, ptq_throw_mods,
                mode, (cochonnet ~= nil and b == cochonnet) and "cochonnet" or "boule")
            if (roll_share) then landed = cut_at_contact(points, b, lx, ly, landed) end
        end
        t.preview = { points = points, land_x = lx, land_y = ly, out = out, landed = landed }
    end
    -- Aim dots: along the ground path (roll_share), else a line to the landing
    -- point. from_landing: the line, then the roll from the landing point on.
    local from_landing = roll_share and C.roll_preview[t.loft].from_landing
    local path_n, path_len, cum, land_d = 0, 0, nil, 0
    if (t.preview ~= nil and roll_share)
    then
        local pts = t.preview.points
        local lx, ly = t.preview.land_x, t.preview.land_y
        cum = { 0 }
        for k = 4, #pts, 3 do
            local dx, dy = pts[k] - pts[k - 3], pts[k + 1] - pts[k - 2]
            path_len = path_len + math.sqrt(dx * dx + dy * dy)
            cum[#cum + 1] = path_len
            if (from_landing and land_d == 0 and math.abs(pts[k] - lx) < 1e-4 and math.abs(pts[k + 1] - ly) < 1e-4)
            then
                land_d = path_len
            end
        end
        path_n = #cum
        -- Cut in flight (contact before the landing): only the line
        if (from_landing and (not t.preview.landed or land_d == 0)) then cum = nil end
    end
    -- Dots on the path: the whole of them, or after the line's (from_landing)
    local dots = ptq_aim_dots
    local line_n = (t.preview ~= nil and (from_landing or cum == nil or path_len <= 0.05)) and ptq_aim_dots_line or 0
    local roll_len = cum ~= nil and (path_len - land_d) * roll_share or 0
    local path_dots = (cum ~= nil and roll_len > 0.05) and (#dots - line_n) or 0
    local seg = 1
    for i, dot in ipairs(dots) do
        if (t.preview ~= nil and i <= line_n + path_dots)
        then
            local px, py, a, s = nil, nil, 0.85, 0.035
            if (i > line_n)
            then
                -- The i-th of the dots spread over the shown share of the path
                local u = (i - line_n - 1) / math.max(1, path_dots - 1)
                local d = land_d + u * roll_len
                while (seg < path_n - 1 and cum[seg + 1] < d) do seg = seg + 1 end
                local span = cum[seg + 1] - cum[seg]
                local f = span > 1e-6 and ptq_clamp((d - cum[seg]) / span, 0, 1) or 0
                local pts, k = t.preview.points, (seg - 1) * 3 + 1
                px = ptq_lerp(pts[k], pts[k + 3], f)
                py = ptq_lerp(pts[k + 1], pts[k + 4], f)
                if (roll_share < 1) then a = 0.85 * (1 - u) end
            else
                local u = i / (ptq_aim_dots_line + 1)
                px = ptq_lerp(ox, t.preview.land_x, u)
                py = ptq_lerp(oy, t.preview.land_y, u)
                s = 0.045
            end
            dot.translation = ptq_world(px, py, ptq_ground_z(px, py, s / 2) + 0.004)
            dot.scaling = vec3.new(s * S, s * S, 1)
            dot.alpha = a
        else
            dot.alpha = 0
        end
    end
    if (t.preview ~= nil and t.preview.landed)
    then
        -- Marker: the landing spread, fainter as it grows
        local T = C.throw
        local lx, ly = t.preview.land_x, t.preview.land_y
        local spread = ptq_throw_spread(ox, oy, lx, ly, t.loft, role)
        local s = 2 * math.max(spread, T.marker_min) * S * (1 + 0.08 * math.sin(time * 6))
        ptq_land_marker.translation = ptq_world(lx, ly, ptq_ground_z(lx, ly, s / S / 2) + 0.006)
        ptq_land_marker.scaling = vec3.new(s, s, 1)
        ptq_land_marker.alpha = ptq_lerp(T.marker_alpha[1], T.marker_alpha[2],
            ptq_smoothstep(T.marker_min, T.marker_faint, spread))
    else
        ptq_land_marker.alpha = 0
    end

    -- The thrown ball: trail, steering
    local f = t.flying
    local steer_alpha, ring_scale = 0, 0
    if (f ~= nil)
    then
        local x, y, z, vx, vy, vz, phase = sim:getBall(f.id)
        if (x == nil or phase == "rest" or phase == "dead" or phase == "hand")
        then
            t.flying = nil
        else
            if (phase == "flight")
            then
                t.trail_t = t.trail_t + dt
                if (t.trail_t >= 1 / 30)
                then
                    t.trail_t = 0
                    local n = #t.trail
                    t.trail[n + 1], t.trail[n + 2], t.trail[n + 3] = x, y, z
                end
            end
            -- Steering: the mouse held after the throw (a new press)
            if (not click) then t.steer_armed = true end
            local authority = sim:steerAuthority(f.id)
            t.steer_input = 0
            if (t.human and t.steer_armed and click and authority > 0)
            then
                local cx, cy = cursor_court()
                local speed = math.sqrt(vx * vx + vy * vy)
                if (cx ~= nil and speed > 1e-3)
                then
                    -- Side of the cursor relative to the motion: positive left
                    local dx, dy = cx - x, cy - y
                    local side = (vx * dy - vy * dx) / speed
                    t.steer_input = ptq_clamp(side / C.steer_range, -1, 1)
                    sim:steer(f.id, t.steer_input)
                end
            end
            -- Feedback
            if (authority > 0)
            then
                steer_alpha = 0.35 + 0.5 * authority
                ring_scale = (2.2 + 4 * authority) * f.r
                f.had_control = true
            elseif (f.had_control)
            then
                f.had_control = false
                ptq_steer_flash = 0.35
            end
            local gz = terrain:height(x, y)
            ptq_steer_ring.translation = ptq_world(x, y, gz + 0.005)
            local speed = math.sqrt(vx * vx + vy * vy)
            for i, dot in ipairs(ptq_steer_dots) do
                if (math.abs(t.steer_input) > 0.05 and speed > 1e-3)
                then
                    local nx, ny = -vy / speed, vx / speed
                    local d = (0.12 + 0.1 * i) * t.steer_input
                    dot.translation = ptq_world(x + nx * d, y + ny * d, gz + 0.006)
                    local s = 0.05 * S
                    dot.scaling = vec3.new(s, s, 1)
                    dot.alpha = steer_alpha * (1 - 0.2 * i)
                else
                    dot.alpha = 0
                end
            end
        end
    end
    if (ptq_steer_flash > 0)
    then
        ptq_steer_flash = ptq_steer_flash - dt
        steer_alpha = math.max(steer_alpha, ptq_steer_flash / 0.35)
        ring_scale = math.max(ring_scale, 2.4 * (f and f.r or 0.065))
    end
    ptq_steer_ring.alpha = steer_alpha
    local rs = math.max(ring_scale, 0.001) * 2 * S
    ptq_steer_ring.scaling = vec3.new(rs, rs, 1)
    if (steer_alpha <= 0) then for _, dot in ipairs(ptq_steer_dots) do dot.alpha = 0 end end

    ptq_side_update(dt)
    ptq_loft_icons_update(dt, ptq_thrower_role())
    range_update(dt)
    return thrown
end

-- Loft icons: shown while the player throws or the side view is up; the
-- thrower's role decides which are greyed out, the chosen loft is ringed
function ptq_loft_icons_update (dt, role)
    local t, I = ptq_throw, ptq_loft_icons
    local target = (t.ready ~= nil or t.side_alpha > 0.01) and 1 or 0
    I.alpha = I.alpha + (target - I.alpha) * math.min(1, dt * 8)
    for i = 1, #C.lofts do
        local ok = ptq_loft_allowed(role, i)
        I[i].quad.alpha = I.alpha
        I[i].on.alpha = ok and I.alpha or 0
        I[i].off.alpha = ok and 0 or I.alpha
    end
    local show = t.ready ~= nil or t.flying ~= nil
    I.selected.alpha = show and I.alpha or 0
    I.selected_loft = (t.ready == nil and t.flying ~= nil) and t.flight_loft or t.loft
end

-- Side view: the predicted arc while aiming, the live trail in flight
function ptq_side_update (dt)
    local t = ptq_throw
    local f = t.flying
    local in_flight = f ~= nil and sim:phase(f.id) == "flight"
    local show = t.preview ~= nil or in_flight
    if (show) then t.side_hold = 0.8 else t.side_hold = math.max(0, t.side_hold - dt) end
    local target = (show or t.side_hold > 0) and 1 or 0
    t.side_alpha = t.side_alpha + (target - t.side_alpha) * math.min(1, dt * 8)
    ptq_side.plane.alpha = t.side_alpha
    ptq_side.label.alpha = t.side_alpha
    if (t.side_alpha < 0.01) then return end

    local points, angle, ox, oy = nil, t.flight_angle, t.origin[1], t.origin[2]
    if (t.preview ~= nil)
    then
        points = t.preview.points
        angle = t.aiming and t.angle or (t.last_aim and t.last_aim.angle or t.angle)
        ox, oy = ptq_throw_origin()
    end
    -- Heights shown: the arc's apex, at least 2.5 m
    local top = 2.5
    for _, list in ipairs({ points or {}, t.trail }) do
        for i = 3, #list, 3 do top = math.max(top, list[i] + 0.6) end
    end
    local range = math.max(L - ox + 0.4, 4)
    sim:renderSide(ptq_side.texture, ptq_side.w, ptq_side.h, ox, oy, angle, points, t.trail, range, top)

    local loft = t.preview == nil and t.flight_loft or t.loft
    local text = string.format("%s  (molette / 1-2-3)", C.lofts[loft].name)
    if (text ~= ptq_side.label_text)
    then
        ptq_side.label_text = text
        ptq_side.label_area.string = text
    end
end

-- Lays out the side view (window pixels, origin at the center)
function ptq_side_layout (ww, wh)
    local w = math.min(560, ww * 0.34)
    local h = w * ptq_side.h / ptq_side.w
    -- Planes keep their texture's ratio: the smaller side is the scaling
    ptq_side.plane.scaling = vec3.new(h, h, 1)
    ptq_side.plane.translation = vec3.new(-ww / 2 + 24 + w / 2, -wh / 2 + 70 + h / 2, 0.5)
    ptq_side.label.scaling = vec3.new(30, 30, 1)
    ptq_side.label.translation = vec3.new(-ww / 2 + 24 + 300, -wh / 2 + 70 + h + 18, 0.6)

    -- Loft icons in a row under it
    local I = ptq_loft_icons
    local s = I.size
    local y = -wh / 2 + 70 - 8 - s / 2
    for i = 1, #C.lofts do
        local x = -ww / 2 + 24 + s / 2 + (i - 1) * (s + 10)
        local pos = vec3.new(x, y, 0.55)
        -- (own depth each: transparent planes write depth, an invisible one would hide the next)
        I[i].on.scaling = vec3.new(s, s, 1)
        I[i].on.translation = pos
        I[i].off.scaling = vec3.new(s, s, 1)
        I[i].off.translation = vec3.new(x, y, 0.56)
        I[i].quad.scaling = vec3.new(s, s, 1)
        I[i].quad.translation = vec3.new(x, y, 0.54)
        if (i == I.selected_loft)
        then
            I.selected.scaling = vec3.new(s * 1.12, s * 1.12, 1)
            I.selected.translation = vec3.new(x, y, 0.58)
        end
    end
end
