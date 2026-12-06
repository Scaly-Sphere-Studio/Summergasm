-- Pétanque icons: role icons (drawn in code with SDF shapes), chevrons and the
-- head portraits used by the intro (round) and the HUD roster (square).
-- Run in the scene's environment (ptq_require), before the HUD & the intro.

local C = petanque_config

-- Head of a character: the portrait drawn by a small SubScene framed on its
-- head (SceneRenderer: right aspect). round: cut round by a mask.
-- Free it with view:clearRenderers().
function ptq_make_head (portrait_id, round)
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
    if (round ~= false) then h.view:setMask(petanque_tex.disc(128, 0xffffff, 0.04)) end
    return h
end

-- Role icons (64 px, shapes in -1..1): pointeur = a target, tireur = a
-- crosshair, milieu = a balance
local role_textures = {}
function ptq_role_icon (role)
    if (role_textures[role] ~= nil) then return role_textures[role] end
    local tex
    if (role == "pointeur")
    then
        tex = petanque_tex.sdf(64, {
            { shape = "circle", r = 1, color = 0x101418, alpha = 0.9 },
            { shape = "circle", r = 0.86, color = 0xf2c14e },
            { shape = "circle", r = 0.6, color = 0x2b2622 },
            { shape = "circle", r = 0.36, color = 0xf2c14e },
            { shape = "circle", r = 0.14, color = 0x2b2622 },
        })
    elseif (role == "tireur")
    then
        tex = petanque_tex.sdf(64, {
            { shape = "circle", r = 1, color = 0x101418, alpha = 0.9 },
            { shape = "circle", r = 0.86, color = 0xe5483c },
            { shape = "circle", r = 0.62, color = 0x2b2622 },
            { shape = "segment", x1 = -0.8, y1 = 0, x2 = 0.8, y2 = 0, r = 0.09, color = 0xe5483c },
            { shape = "segment", x1 = 0, y1 = -0.8, x2 = 0, y2 = 0.8, r = 0.09, color = 0xe5483c },
            { shape = "circle", r = 0.16, color = 0xffffff },
        })
    else
        tex = petanque_tex.sdf(64, {
            { shape = "circle", r = 1, color = 0x101418, alpha = 0.9 },
            { shape = "circle", r = 0.86, color = 0x4ea3f2 },
            { shape = "segment", x1 = -0.55, y1 = 0, x2 = 0.55, y2 = 0, r = 0.1, color = 0xffffff },
            { shape = "circle", x = -0.55, r = 0.22, color = 0xffffff },
            { shape = "circle", x = 0.55, r = 0.22, color = 0xffffff },
            { shape = "circle", y = 0.0, r = 0.12, color = 0x1d5fa8 },
        })
    end
    role_textures[role] = tex
    return tex
end

-- Chevron ">" (dir = 1) or "<" (dir = -1)
local chevron_textures = {}
function ptq_chevron_icon (dir)
    if (chevron_textures[dir] ~= nil) then return chevron_textures[dir] end
    local x0, x1 = -0.35 * dir, 0.4 * dir
    local tex = petanque_tex.sdf(64, {
        { shape = "segment", x1 = x0, y1 = 0.65, x2 = x1, y2 = 0, r = 0.2, color = 0x000000, alpha = 0.6 },
        { shape = "segment", x1 = x1, y1 = 0, x2 = x0, y2 = -0.65, r = 0.2, color = 0x000000, alpha = 0.6 },
        { shape = "segment", x1 = x0, y1 = 0.65, x2 = x1, y2 = 0, r = 0.13, color = 0xffffff },
        { shape = "segment", x1 = x1, y1 = 0, x2 = x0, y2 = -0.65, r = 0.13, color = 0xffffff },
    })
    chevron_textures[dir] = tex
    return tex
end
