-- Pétanque: the cochonnet view. A second SceneRenderer (scene_coch, same
-- planes as the main view, see ptq_add) on its own camera, drawn by a
-- SubScene into a texture shown in a round inset at the top right. When the
-- thrown ball lands & rolls, the inset grows to cover the window and the
-- camera closes in as the ball gets near the cochonnet; once everything
-- stopped (plus a moment), it shrinks back.
-- Run in the scene's environment (ptq_require), after scene_coch & the UI.

local C = petanque_config
local V = C.coch_view

ptq_view = {
    t = 0,              -- 0: inset, 1: covering the window (eased)
    expanded = false,   -- heading to 1
    hold = 0,           -- time left before shrinking back
    tx = nil, ty = nil, -- camera target (court meters), smoothed
    dist = V.dist_far,  -- camera distance (meters), smoothed
    size = 0,           -- current texture size
    follow = nil,       -- ball followed while expanded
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

-- The thrown ball landed: the view grows, following it
function ptq_view_follow (ball)
    ptq_view.follow = ball
    ptq_view.expanded = true
    ptq_view.hold = V.hold
end

function ptq_view_event (e)
    local f = ptq_throw.flying
    if (e.type == "land" and f ~= nil and e.id == f.id and not ptq_view.expanded)
    then
        ptq_view_follow(f)
    end
end

-- Where the camera looks & how close: around the cochonnet, pulled toward
-- the followed ball, closer as it gets near
local function camera_goal ()
    local cx, cy = 0, 0
    if (cochonnet ~= nil)
    then
        local x, y, z, _, _, _, phase = sim:getBall(cochonnet.id)
        if (x ~= nil and phase ~= "hand") then cx, cy = x, y end
    end
    local gx, gy, dist = cx, cy, V.dist_still
    local f = ptq_view.follow
    if (ptq_view.expanded and f ~= nil)
    then
        local x, y, z, _, _, _, phase = sim:getBall(f.id)
        if (x ~= nil and phase ~= "hand" and phase ~= "dead")
        then
            -- Both in view: their middle, closer as they get closer
            local d = math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
            gx, gy = (x + cx) / 2, (y + cy) / 2
            dist = ptq_clamp(d * V.frame, V.dist_near, V.dist_far)
        end
    end
    return gx, gy, dist
end

function ptq_view_update (dt, ww, wh)
    local v = ptq_view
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

    -- Camera: damped toward its goal
    local gx, gy, gd = camera_goal()
    local k = 1 - math.exp(-V.damping * dt)
    if (v.tx == nil) then v.tx, v.ty, v.dist = gx, gy, gd end
    v.tx = v.tx + (gx - v.tx) * k
    v.ty = v.ty + (gy - v.ty) * k
    v.dist = v.dist + (gd - v.dist) * k
    local pitch = math.rad(C.camera.pitch)
    set_camera_rotation(cam_coch, C.camera.pitch, 0)
    local target = ptq_world(v.tx, v.ty, 0)
    -- Looking along (0, sin(pitch), -cos(pitch)): back off by dist
    cam_coch.position = vec3.new(target.x, target.y - math.sin(pitch) * v.dist * S,
        target.z + math.cos(pitch) * v.dist * S)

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
    -- Texture resolution: the inset's, then the window's (capped)
    local want = math.floor(math.min(e > 0.5 and math.min(big, V.max_texture) or V.texture_size, V.max_texture))
    if (want ~= v.size)
    then
        v.size = want
        coch_view:resize(want, want)
    end
    coch_view:render()
end
