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
for i = 1, 14 do
    local dot = ptq_add(GL.Plane.new(aim_texture))
    dot.rotation = vec3.new(-90, 0, 0)
    dot.alpha = 0
    ptq_aim_dots[i] = dot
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

-- Origin of a throw: the circle, at the loft's release height
function ptq_throw_origin (loft)
    return C.circle_x, C.circle_y, C.lofts[loft or ptq_throw.loft].release_z
end

-- Speed of a throw at power (0-1) with a loft
function ptq_throw_speed (power, loft)
    local T = C.throw
    return ptq_lerp(T.min_speed, C.lofts[loft].max_speed, power ^ T.curve)
end

-- Throws ball now (the player's or the AI's), steered by the player if human
function ptq_throw_execute (ball, angle, speed, loft, spin, human)
    local ox, oy, oz = ptq_throw_origin(loft)
    local t = ptq_throw
    t.flying = ball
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

-- Every frame: aiming, preview, steering, side view
function ptq_throw_update (dt)
    local t = ptq_throw
    local T = C.throw
    local click = window:clickIsHeld(GL.LEFT_CLICK)
    if (not click) then t.click_armed = true end

    -- Loft: wheel or 1-2-3
    local scroll = get_scroll()
    if (scroll > 0) then t.loft = math.min(#C.lofts, t.loft + 1)
    elseif (scroll < 0) then t.loft = math.max(1, t.loft - 1) end
    for i = 1, #C.lofts do
        if (window:keyIsPressed(GL["KEY_" .. i])) then t.loft = i end
    end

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
        if (not click)
        then
            t.aiming = false
            if (t.power >= T.min_power)
            then
                thrown = b
                ptq_throw_execute(b, t.angle, ptq_throw_speed(t.power, t.loft), t.loft, t.spin, true)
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
            ptq_throw_execute(b, t.angle, ptq_throw_speed(t.power, t.loft), t.loft, t.spin, true)
        end
    end

    -- Preview: where it lands (alone on the court, no randomness)
    t.preview = nil
    local ox, oy, oz = ptq_throw_origin(t.loft)
    if (t.aiming and t.power > 0)
    then
        local points, lx, ly, sx, sy, out, landed = sim:predict(ox, oy, oz, t.angle,
            ptq_throw_speed(t.power, t.loft), C.lofts[t.loft].angle, t.spin, ptq_throw_mods, "flight")
        t.preview = { points = points, land_x = lx, land_y = ly, out = out, landed = landed }
    end
    for i, dot in ipairs(ptq_aim_dots) do
        if (t.preview ~= nil)
        then
            local u = i / (#ptq_aim_dots + 1)
            local px = ptq_lerp(ox, t.preview.land_x, u)
            local py = ptq_lerp(oy, t.preview.land_y, u)
            dot.translation = ptq_world(px, py, terrain:height(px, py) + 0.004)
            local s = 0.045 * S
            dot.scaling = vec3.new(s, s, 1)
            dot.alpha = 0.85
        else
            dot.alpha = 0
        end
    end
    if (t.preview ~= nil and t.preview.landed)
    then
        local lx, ly = t.preview.land_x, t.preview.land_y
        ptq_land_marker.translation = ptq_world(lx, ly, terrain:height(lx, ly) + 0.006)
        local s = 0.32 * S * (1 + 0.08 * math.sin(time * 6))
        ptq_land_marker.scaling = vec3.new(s, s, 1)
        ptq_land_marker.alpha = 0.95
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
    return thrown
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
        angle = t.angle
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
end
