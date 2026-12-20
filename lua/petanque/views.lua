-- Pétanque: the cochonnet view. A second SceneRenderer (scene_coch, same
-- planes as the main view, see ptq_add) on its own top-down camera, drawn by
-- a SubScene into a texture shown in a round inset at the top right. When a
-- thrown boule is going to stop near the cochonnet (re-predicted while it
-- moves), the inset grows to cover the window and closes in on the
-- cochonnet (V.radius_close around it, off center near the borders); once
-- everything stopped (plus a moment), it shrinks back.
-- Run in the scene's environment (ptq_require), after scene_coch & the UI.

local C = petanque_config
local V = C.coch_view

ptq_view = {
    t = 0,              -- 0: inset, 1: covering the window (eased)
    expanded = false,   -- heading to 1
    hold = 0,           -- time left before shrinking back
    tx = nil, ty = nil, -- camera target (court meters), smoothed
    radius = V.radius_inset, -- ground radius in view (meters), smoothed
    dist = 0,           -- camera height above the target (meters)
    size = 0,           -- current texture size
    follow = nil,       -- ball followed while expanded
    watch = nil,        -- thrown ball rolling: closes up if it stops near
    predict_t = 0,      -- time before the next prediction
    coch_last = nil,    -- cochonnet's last position at rest {x, y}
    frozen = nil,       -- knocked: the camera stays on this spot until settled
    active = false,     -- spawned the first time a boule comes within V.spawn_dist of the cochonnet
    manual = false,     -- opened by the player (ptq_view_toggle): stays until closed
}

coch_view = SubScene.new(V.texture_size, V.texture_size)
coch_view:addRenderer(scene_coch)
coch_view:setMask(petanque_tex.disc(256, 0xffffff, 0.015))
ptq_view.size = V.texture_size

ptq_inset = GL.Plane.new(coch_view.texture)
ptq_inset_frame = GL.Plane.new(petanque_tex.ring(256, 0xf4efe6, 0.03))
-- Drawn first: transparent UI planes write depth, the inset must be under
-- them already (they're drawn over it)
ui_renderer.planes = { ptq_inset, ptq_inset_frame, ptq_side.plane, ptq_side.label, hint }
for _, plane in ipairs(ptq_loft_icons.planes) do ui_renderer:addPlane(plane) end

-- The view grows on ball (the measure, or a thrown ball ending near)
function ptq_view_follow (ball)
    ptq_view.follow = ball
    ptq_view.watch = nil
    ptq_view.expanded = true
    ptq_view.hold = V.hold
    ptq_view.fit = nil
    ptq_view.active = true
end

-- The score resolution: the close-up stays on the cochonnet (call every frame
-- while it lasts), at least radius meters around it
function ptq_view_hold (radius)
    local v = ptq_view
    v.watch = nil
    v.expanded = true
    v.hold = 1
    v.fit = radius
    v.active = true
end

-- The player opens / closes the close-up on the cochonnet (V / button)
function ptq_view_toggle ()
    local v = ptq_view
    if (v.manual)
    then
        ptq_view_close_manual()
    elseif (cochonnet ~= nil and sim:getBall(cochonnet.id) ~= nil)
    then
        v.manual = true
        v.watch = nil
        v.follow = nil
        v.expanded = true
        v.fit = V.manual_radius
        v.active = true
    end
end

-- Closes the player's close-up (no-op if not open). Something else using
-- the view meanwhile (a measure following a ball) keeps it open.
function ptq_view_close_manual ()
    local v = ptq_view
    if (not v.manual) then return end
    v.manual = false
    if (v.follow == nil)
    then
        v.fit = nil
        v.expanded = false
    end
end

-- Lets the close-up shrink back
function ptq_view_release ()
    ptq_view.fit = nil
    ptq_view.hold = math.min(ptq_view.hold, 0.2)
end

-- The close-up covers the window (clicks on boules go through its camera)
function ptq_view_open ()
    return ptq_view.expanded and ptq_view.t >= 0.99
end

-- Close-up showing (or growing / shrinking back): the AI waits for it
function ptq_view_busy ()
    return ptq_view.expanded or ptq_view.t > 0
end

-- The thrown boule landed: watched, the view only grows if it's going to
-- stop near the cochonnet
function ptq_view_event (e)
    local f = ptq_throw.flying
    if (e.type == "land" and f ~= nil and e.id == f.id and not ptq_view.expanded
        and f.kind ~= "cochonnet")
    then
        ptq_view.watch = f
        ptq_view.predict_t = 0
    end
    -- A boule knocks the cochonnet: the camera stays where the cochonnet was
    -- and unzooms, so its new spot stays in sight
    if (e.type == "hit" and cochonnet ~= nil and (e.id == cochonnet.id or e.other == cochonnet.id))
    then
        if (ptq_view.frozen == nil) then ptq_view.frozen = ptq_view.coch_last end
        ptq_view.expanded = false
        ptq_view.watch = nil
        ptq_view.follow = nil
    end
end

local function cochonnet_pos ()
    if (cochonnet == nil) then return nil end
    local x, y, z, _, _, _, phase = sim:getBall(cochonnet.id)
    if (x == nil or phase == "hand" or phase == "dead") then return nil end
    return x, y
end

-- Watched ball: close up when it passes near the cochonnet or its predicted
-- stop (alone on the court, from its current state, so steering & bounces
-- are caught up) is near it. Dropped once it stopped elsewhere or went out.
local function watch_update (dt)
    local v = ptq_view
    local f = v.watch
    if (f == nil or v.frozen ~= nil) then return end
    if (v.expanded) then v.watch = nil return end
    local x, y, z, vx, vy, vz, phase = sim:getBall(f.id)
    if (x == nil or phase == "hand" or phase == "dead")
    then
        v.watch = nil
        return
    end
    local cx, cy = cochonnet_pos()
    if (cx == nil) then return end
    local near = V.close_trigger
    -- Checked before "rest": a boule that stops dead on the cochonnet counts
    if ((x - cx) ^ 2 + (y - cy) ^ 2 <= near * near) then ptq_view_follow(f) return end
    if (phase == "rest") then
        v.watch = nil
        return
    end
    v.predict_t = v.predict_t - dt
    if (v.predict_t > 0) then return end
    v.predict_t = V.predict_interval
    local speed = math.sqrt(vx * vx + vy * vy + vz * vz)
    if (speed < 1e-3) then return end
    local angle = math.deg(math.atan(vy, vx))
    local loft = math.deg(math.asin(ptq_clamp(vz / speed, -1, 1)))
    local _, _, _, sx, sy, out = sim:predict(x, y, z, angle, speed, loft, 0, nil, "full")
    if (not out and (sx - cx) ^ 2 + (sy - cy) ^ 2 <= near * near) then ptq_view_follow(f) end
end

-- Camera target: the cochonnet, moved so the view (half extents hx, hy in
-- meters, along the court's x & y) stays on the court (plus a margin
-- showing the planks); centered on an axis the view covers whole
local function clamp_target (cx, cy, hx, hy)
    local m = V.border_margin
    local function axis (c, h, lo, hi)
        lo, hi = lo - m, hi + m
        if (hi - lo <= 2 * h) then return (lo + hi) / 2 end
        return ptq_clamp(c, lo + h, hi - h)
    end
    return axis(cx, hx, 0, C.court_x), axis(cy, hy, -C.court_y / 2, C.court_y / 2)
end

-- The inset doesn't exist until needed: a boule (not the cochonnet) reaches
-- V.spawn_dist from the cochonnet. Gone again when the cochonnet is off the
-- court (new end).
local function spawn_update ()
    local v = ptq_view
    local cx, cy = cochonnet_pos()
    if (cx == nil)
    then
        v.active = false
        return
    end
    if (v.active) then return end
    local d2 = V.spawn_dist * V.spawn_dist
    for id, b in pairs(balls) do
        if (b.kind ~= "cochonnet" and not b.dead) then
            local x, y, _, _, _, _, phase = sim:getBall(id)
            if (x ~= nil and phase ~= "hand" and phase ~= "dead"
                and (x - cx) ^ 2 + (y - cy) ^ 2 <= d2)
            then
                v.active = true
                return
            end
        end
    end
end

function ptq_view_update (dt, ww, wh)
    local v = ptq_view
    if (v.manual)
    then
        -- Kept open (not shrinking after the hold) until closed; gone with the cochonnet
        if (cochonnet_pos() == nil) then ptq_view_close_manual()
        else v.active, v.expanded, v.hold = true, true, V.hold end
    end
    spawn_update()
    if (not v.active) then
        -- Not spawned yet: nothing shown, nothing rendered. (The watched
        -- ball stays watched: it lands far, then rolls in & spawns the view.)
        v.expanded, v.follow, v.frozen, v.fit, v.t = false, nil, nil, nil, 0
        ptq_inset.alpha, ptq_inset_frame.alpha = 0, 0
        ptq_inset.scaling = vec3.new(0, 0, 1)
        ptq_inset_frame.scaling = vec3.new(0, 0, 1)
        return
    end
    ptq_inset.alpha = 1
    -- Shrinks back once everything stopped, after the hold
    if (v.expanded and sim:isSettled())
    then
        v.hold = v.hold - dt
        if (v.hold <= 0)
        then
            v.expanded = false
            v.follow = nil
        end
    end
    local goal = v.expanded and 1 or 0
    local step = dt / V.expand_time
    if (v.t < goal) then v.t = math.min(goal, v.t + step) else v.t = math.max(goal, v.t - step) end
    local e = ptq_smoothstep(0, 1, v.t)

    -- Inset: a circle at the top right growing to cover the window (its
    -- diameter: the window's diagonal). Square texture, square plane: never
    -- stretched.
    local small = math.min(V.inset_size, math.min(ww, wh) * 0.4)
    local big = math.sqrt(ww * ww + wh * wh)
    local size = ptq_lerp(small, big, e)
    local x0 = ww / 2 - V.inset_margin - small / 2
    local y0 = wh / 2 - V.inset_margin - small / 2 - 40
    ptq_inset.scaling = vec3.new(size, size, 1)
    ptq_inset.translation = vec3.new(ptq_lerp(x0, 0, e), ptq_lerp(y0, 0, e), 0.2)
    ptq_inset_frame.scaling = vec3.new(size * 1.02, size * 1.02, 1)
    ptq_inset_frame.translation = vec3.new(ptq_lerp(x0, 0, e), ptq_lerp(y0, 0, e), 0.25)
    ptq_inset_frame.alpha = 1 - e
    -- Camera: top down over the cochonnet. The circle (size pixels) shows
    -- the window's part of it: radius (meters) is what's seen across the
    -- shorter of the two, the texture's half extent grows to match.
    watch_update(dt)
    if (v.frozen ~= nil and sim:isSettled()) then v.frozen = nil end
    local k = 1 - math.exp(-V.damping * dt)
    local cx, cy = cochonnet_pos()
    local goal_r = v.expanded and math.max(V.radius_close, v.fit or 0) or V.radius_inset
    local tx, ty = cx, cy
    if (v.frozen ~= nil) then
        -- Knocked: stays on the cochonnet's previous spot, unzoomed until its new spot is in view
        tx, ty = v.frozen.x, v.frozen.y
        if (cx ~= nil) then
            goal_r = math.max(V.radius_inset, math.sqrt((cx - tx) ^ 2 + (cy - ty) ^ 2) + V.radius_inset)
        end
    elseif (cx ~= nil) then
        v.coch_last = { x = cx, y = cy }
    end
    v.radius = v.radius + (goal_r - v.radius) * k
    local shown_x, shown_y = math.min(size, ww), math.min(size, wh)
    local half = v.radius * size / math.min(shown_x, shown_y)
    v.dist = half / math.tan(math.rad(V.fov / 2))
    if (tx == nil) then tx, ty = v.tx or C.court_x / 2, v.ty or 0 end
    local gx, gy = clamp_target(tx, ty, half * shown_x / size, half * shown_y / size)
    if (v.tx == nil) then v.tx, v.ty = gx, gy end
    v.tx = v.tx + (gx - v.tx) * k
    v.ty = v.ty + (gy - v.ty) * k
    -- Tilted from the near side, the same placement as the main camera
    -- (cam_main): V.pitch's angle below the horizon, here 10° from vertical
    set_camera_rotation(cam_coch, V.pitch, 0)
    local target = ptq_world(v.tx, v.ty, 0)
    local t = math.rad(-V.pitch)
    local o = ptq_shake_vec or vec3.new(0, 0, 0)
    local k = C.fx.shake.coch_scale
    o = vec3.new(o.x * k, o.y * k, 0)
    cam_coch.position = vec3.new(target.x + o.x,
        target.y + v.dist * S * math.sin(t) + o.y,
        target.z + v.dist * S * math.cos(t))

    -- Texture resolution: the inset's, then the window's (capped)
    local want = math.floor(math.min(e > 0.5 and math.min(big, V.max_texture) or V.texture_size, V.max_texture))
    if (want ~= v.size)
    then
        v.size = want
        coch_view:resize(want, want)
    end
    -- Balls are planes facing the main camera: turned up for this one
    local face_up = vec3.new(V.pitch, 0, 0)
    for _, b in pairs(balls) do b.plane.rotation = face_up end
    for _, p in ipairs(ptq_fx_planes or {}) do p.rotation = face_up end
    if (ptq_particles_layout ~= nil) then ptq_particles_layout("coch") end
    coch_view:render()
    if (ptq_particles_layout ~= nil) then ptq_particles_layout("main") end
    local face_main = vec3.new(C.camera.pitch, 0, 0)
    for _, b in pairs(balls) do b.plane.rotation = face_main end
    for _, p in ipairs(ptq_fx_planes or {}) do p.rotation = face_main end
end
