-- Pétanque minigame (3v3 against the AI team, 2 boules each).
-- Physics & terrain in C++ (PetanqueSim, TerrainMap, see inc/Petanque/), the
-- game in Lua: this scene & lua/petanque/*.lua (config, rules, AI...).
--
-- Court in meters (x along, y across, z up), shown in a 3/4 view by a
-- perspective SceneRenderer: world = ((x - L/2) * S, z * S, -y * S).
-- Balls are flat planes facing the camera, drawn as spheres rolling by the
-- shader (SceneRenderer:setSphere / setRoll).
--
-- Controls: drag from anywhere on the court and release (slingshot).
-- R: new boule (debug). G: grooves test (9 boules, see petanque/grooves_test.lua).

if (is_loading)
then
    print(filename, "init start")
    if (PetanqueSim == nil)
    then
        error("PetanqueSim is missing: rebuild Summergasm (src/Petanque/)")
    end
    -- Modules of lua/petanque/, run in this scene's environment
    function ptq_require (name)
        local chunk, err = loadfile(script_path("petanque/" .. name), "t", _ENV)
        if (chunk == nil) then error(err) end
        return chunk()
    end
    ptq_require("config")
    local C = petanque_config
    S = C.world_scale
    L, W = C.court_x, C.court_y

    -- Court meters to world, & back (on the ground)
    function ptq_world (x, y, z)
        return vec3.new((x - L / 2) * S, (z or 0) * S, -y * S)
    end
    function ptq_court (wx, wz)
        return wx / S + L / 2, -wz / S
    end
    function ptq_clamp (v, a, b) return math.max(a, math.min(b, v)) end
    function ptq_lerp (a, b, t) return a + (b - a) * t end
    function ptq_smoothstep (a, b, x)
        local t = ptq_clamp((x - a) / (b - a), 0, 1)
        return t * t * (3 - 2 * t)
    end
    -- Relief queries (TerrainMap:gradient & :elevation), missing from an
    -- older executable: flat. (Asked once the terrain exists.)
    local relief_api = nil
    local function has_relief ()
        if (relief_api == nil and terrain ~= nil)
        then
            local ok, f = pcall(function () return terrain.gradient end)
            relief_api = ok and f ~= nil
        end
        return relief_api == true
    end
    -- Height to put a flat disc of radius r at (x, y) on the ground: over
    -- the ground's highest point under it (the court's slopes, & the dents:
    -- a boule sitting in its own crater has the ground higher all around it)
    local disc_samples = {}
    for k = 0, 7 do
        local a = k * math.pi / 4
        disc_samples[#disc_samples + 1] = { math.cos(a), math.sin(a), 1 }
        disc_samples[#disc_samples + 1] = { math.cos(a + math.pi / 8), math.sin(a + math.pi / 8), 0.55 }
    end
    function ptq_ground_z (x, y, r)
        local h = terrain:height(x, y)
        if (r == nil or r <= 0) then return h end
        local top = h
        for _, s in ipairs(disc_samples) do
            top = math.max(top, terrain:height(x + s[1] * s[3] * r, y + s[2] * s[3] * r))
        end
        if (has_relief())
        then
            -- (between the samples: the slope at the center)
            local gx, gy = terrain:gradient(x, y)
            top = math.max(top, h + math.sqrt(gx * gx + gy * gy) * r)
        end
        return top
    end
    -- Ground level at the throwing circle (the relief, not the marks): the
    -- throws' release heights are over it
    function ptq_circle_ground ()
        if (not has_relief()) then return 0 end
        return terrain:elevation(C.circle_x, C.circle_y)
    end
    function ptq_color_texture (rgb, alpha)
        local tex = GL.Texture.new()
        tex:setColor(RGBA.new((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff, alpha or 255))
        return tex
    end

    -- Terrain & physics
    terrain = TerrainMap.new(C.cells_x, C.cells_y, L, W, C.display_scale)
    for id, fields in pairs(C.materials) do terrain:setMaterial(id, fields) end
    ptq_require("terrain")
    ptq_apply_preset(C.default_preset, 1)
    terrain:update()
    sim = PetanqueSim.new(terrain)
    sim:setParams(C.sim)

    -- 3/4 view
    cam_main = GL.Camera.new()
    cam_main.proj_type = GL.Projection.Perspective
    cam_main.fov = C.camera.fov
    cam_main.z_near = 10
    cam_main.z_far = 20000
    set_camera_rotation(cam_main, C.camera.pitch, 0)

    scene_main = SceneRenderer.new(cam_main)
    scene_main.depth_sort = true
    scene_main.shadows = false
    scene_main.depth_of_field = false
    scene_main.ambient = vec3.new(1, 1, 1)
    -- How much a ball's texture wraps around it (see config.sphere_curve).
    -- Skipped by an executable older than SceneRenderer:setSphereCurve
    local ok, set_curve = pcall(function () return scene_main.setSphereCurve end)
    if (not ok or set_curve == nil)
    then
        set_curve = nil
        print(filename, "setSphereCurve missing (rebuild Summergasm): the balls keep the default curve")
    end
    function ptq_set_sphere_curve (plane, curve)
        if (set_curve ~= nil) then set_curve(scene_main, plane, curve) end
    end

    -- Cochonnet view: the same planes seen by a second camera (drawn into
    -- a texture, see lua/petanque/views.lua)
    cam_coch = GL.Camera.new()
    cam_coch.proj_type = GL.Projection.Perspective
    cam_coch.fov = C.coch_view.fov
    cam_coch.z_near = 5
    cam_coch.z_far = 20000
    scene_coch = SceneRenderer.new(cam_coch)
    scene_coch.depth_sort = true
    scene_coch.shadows = false
    scene_coch.depth_of_field = false
    scene_coch.ambient = vec3.new(1, 1, 1)

    -- Plane of the 3D scene (both views), unshadowed
    function ptq_add (plane)
        for _, scene in ipairs({ scene_main, scene_coch }) do
            scene:addPlane(plane)
            scene:setCastShadow(plane, false)
        end
        return plane
    end
    function ptq_remove (plane)
        scene_main:removePlane(plane)
        scene_coch:removePlane(plane)
    end

    -- Background (beyond the court) & ground
    backdrop = ptq_add(GL.Plane.new(petanque_tex.gradient(4, 64, 0x9cc3a0, 0x5d7f4c)))
    backdrop.rotation = vec3.new(-90, 0, 0)
    backdrop.scaling = vec3.new(L * S * 4, L * S * 4, 1)
    -- Under the court & its planks (no gap shows along the edges)
    under = ptq_add(GL.Plane.new(ptq_color_texture(0x4a3523)))
    under.rotation = vec3.new(-90, 0, 0)
    -- (to the planks' outer faces: not sticking out under them)
    under.scaling = vec3.new((L + 0.12) * S, (W + 0.12) * S, 1)
    -- (their heights: ptq_fit_court_bottom, below the court's lowest point)
    -- Ground: a mesh on the relief (TerrainSurface, both views), with its
    -- relief view (see config.relief_view & ptq_relief_update). An older
    -- executable: a flat plane.
    if (TerrainSurface ~= nil)
    then
        surface = TerrainSurface.new(terrain)
        surface.world_scale = S
        surface.relief_origin = vec2.new(C.circle_x, C.circle_y)
        surface:setRelief(C.relief_view or {})
        surface:attach(scene_main)
        surface:attach(scene_coch)
    else
        print(filename, "TerrainSurface missing (rebuild Summergasm): flat ground")
        ground = ptq_add(GL.Plane.new(terrain.texture))
        ground.rotation = vec3.new(-90, 0, 0)
        ground.translation = vec3.new(0, 0, 0)
        -- The texture's ratio stretches x: scaled by the court's width
        ground.scaling = vec3.new(W * S, W * S, 1)
    end

    -- Grass blades on the grass patches (both views), laid down by the balls
    -- rolling over them (see config.grass). Skipped by an older executable.
    if (C.grass ~= nil and C.grass.enabled and GrassField ~= nil)
    then
        grass = GrassField.new(terrain)
        grass:setParams(C.grass)
        grass.world_scale = S
        grass:attach(scene_main)
        grass:attach(scene_coch)
    elseif (GrassField == nil)
    then
        print(filename, "GrassField missing (rebuild Summergasm): no grass blades")
    end

    -- Borders: wooden planks around the court (a ball touching one is out),
    -- their faces down to the court's bottom (see ptq_fit_court_bottom)
    local plank_h, plank_t = 0.12, 0.06
    local wood = ptq_color_texture(C.colors.border)
    local wood_top = ptq_color_texture(C.colors.border_top)
    borders = {}
    local plank_faces = {}
    local function plank (x, y, len, along_x)
        -- Front face (vertical, facing +z or turned for the ends) & top
        local face = ptq_add(GL.Plane.new(wood))
        local top = ptq_add(GL.Plane.new(wood_top))
        table.insert(plank_faces, { plane = face, x = x, y = y, len = len })
        if (along_x)
        then
            top.rotation = vec3.new(-90, 0, 0)
            top.translation = ptq_world(x, y, plank_h)
            top.scaling = vec3.new(len * S, plank_t * S, 1)
        else
            face.rotation = vec3.new(0, 90, 0)
            top.rotation = vec3.new(-90, 0, 0)
            top.translation = ptq_world(x, y, plank_h)
            top.scaling = vec3.new(plank_t * S, len * S, 1)
        end
        table.insert(borders, face)
        table.insert(borders, top)
    end
    local o = plank_t / 2
    plank(L / 2, -W / 2 - o, L + 2 * plank_t, true)    -- near
    plank(L / 2, W / 2 + o, L + 2 * plank_t, true)     -- far
    plank(-o, 0, W, false)                             -- throwing end
    plank(L + o, 0, W, false)                          -- far end

    -- The court's bottom: under its lowest point (the relief's hollows & a
    -- margin for the craters), the planks' faces reaching down to it, the
    -- backdrop below. Each frame (the preset can change), moved only when
    -- the relief does.
    local fitted_bottom = nil
    function ptq_fit_court_bottom ()
        local lo = has_relief() and terrain:elevationRange() or 0
        local bottom = math.min(lo, 0) - 0.03
        if (fitted_bottom ~= nil and math.abs(bottom - fitted_bottom) < 1e-4) then return end
        fitted_bottom = bottom
        under.translation = ptq_world(L / 2, 0, bottom)
        backdrop.translation = vec3.new(0, (bottom - 0.015) * S, 0)
        for _, f in ipairs(plank_faces) do
            f.plane.translation = ptq_world(f.x, f.y, (plank_h + bottom) / 2)
            f.plane.scaling = vec3.new(f.len * S, (plank_h - bottom) * S, 1)
        end
    end
    ptq_fit_court_bottom()

    -- Throwing circle (a ring on the ground)
    circle = ptq_add(GL.Plane.new(petanque_tex.ring(128, 0xf4efe6, 0.08)))
    circle.rotation = vec3.new(-90, 0, 0)
    circle.scaling = vec3.new(0.5 * S, 0.5 * S, 1)

    -- Balls: sim id & planes (sphere, shadow)
    shadow_texture = petanque_tex.shadow(64)
    -- Textures from config.textures (repeating, for setSphere / setRoll).
    -- Boules, per player (ball_textures[team][player]): the material (tinted
    -- by the team's color) + the player's grooves, composed once their
    -- images are loaded (ptq_compose_boules, each frame until done)
    local T = C.textures or {}
    local images = {}
    local function image (path)
        if (path == nil) then return nil end
        images[path] = images[path] or GL.Texture.new(path)
        return images[path]
    end
    local material = image(T.boule_material)
    ball_textures = {}
    local boules_pending = {}
    -- Grooves found in the assets (see config.textures)
    local found = {}
    if (T.grooves_folder ~= nil and T.grooves_pattern ~= nil)
    then
        for _, name in ipairs(list_assets(T.grooves_folder)) do
            if (name:match(T.grooves_pattern) and not name:lower():find("blank", 1, true))
            then
                table.insert(found, T.grooves_folder .. "/" .. name)
            end
        end
    end
    local dealt = 0
    local function auto_grooves (team)
        if (#found == 0) then return T.boule_grooves end
        if (#found == 2) then return found[team] end
        dealt = dealt + 1
        return found[(dealt - 1) % #found + 1]
    end
    for team = 1, 2 do
        ball_textures[team] = {}
        local players = (C.teams[team] or {}).players or {}
        for player = 1, math.max(#players, 1) do
            local grooves = (players[player] or {}).grooves or auto_grooves(team)
            local p = { out = GL.Texture.new(), material = material, grooves = image(grooves),
                tint = C.colors.team[team], seed = 1 + 2 * team }
            ball_textures[team][player] = p.out
            table.insert(boules_pending, p)
        end
    end
    function ptq_compose_boules ()
        for i = #boules_pending, 1, -1 do
            local p = boules_pending[i]
            if (petanque_tex.compose_boule(p.out, p.material, p.grooves, p.tint, p.seed))
            then
                table.remove(boules_pending, i)
            end
        end
    end
    ptq_compose_boules()
    if (T.cochonnet ~= nil)
    then
        ball_textures.cochonnet = GL.Texture.new(T.cochonnet)
        texture_set_repeat(ball_textures.cochonnet, true)
    else
        ball_textures.cochonnet = petanque_tex.ball(64, C.colors.cochonnet, C.colors.cochonnet_line, "cochonnet", 7)
    end
    balls = {}
    -- Texture of a ball: the cochonnet's, or its owner's boules'
    function ptq_ball_texture (b)
        if (b.kind == "cochonnet") then return ball_textures.cochonnet end
        local set = ball_textures[b.team or 1]
        return set[b.owner or 1] or set[1]
    end
    -- A boule changing hands (thrower picked): its grooves follow
    function ptq_set_ball_owner (b, owner)
        b.owner = owner
        b.plane.texture = ptq_ball_texture(b)
    end
    -- New ball in the hand: kind "boule" | "cochonnet", team 1 | 2, owner
    function ptq_new_ball (kind, team, owner)
        local b = { kind = kind, team = team, owner = owner, alive = true, fade = 1 }
        b.id = sim:addBall(kind, team or -1, owner or -1)
        b.r = sim:radius(b.id)
        b.shadow = ptq_add(GL.Plane.new(shadow_texture))
        b.shadow.rotation = vec3.new(-90, 0, 0)
        b.shadow.alpha = 0
        b.plane = ptq_add(GL.Plane.new(ptq_ball_texture(b)))
        scene_main:setSphere(b.plane, true)
        local curve = C.sphere_curve or {}
        ptq_set_sphere_curve(b.plane, (kind == "cochonnet" and curve.cochonnet or curve.boule) or 1)
        -- Lines start at a random angle on each ball
        b.tilt = math.random() * 2 * math.pi
        scene_main:setRollTilt(b.plane, b.tilt)
        b.plane.alpha = 0
        balls[b.id] = b
        return b
    end
    function ptq_remove_ball (b)
        if (grass ~= nil) then grass:forgetBall(b.id) end
        ptq_remove(b.plane)
        ptq_remove(b.shadow)
        sim:removeBall(b.id)
        balls[b.id] = nil
    end

    -- Each frame: planes follow the sim, rolling textures follow the speed
    function ptq_sync_balls (dt)
        local ww, wh = window:getDimensions()
        local pitch = C.camera.pitch
        for _, b in pairs(balls) do
            local x, y, z, vx, vy, vz, phase = sim:getBall(b.id)
            -- Grass under the balls on the ground lies down
            if (grass ~= nil)
            then
                local grounded = x ~= nil and (phase == "rolling" or phase == "rest")
                    and z - b.r - terrain:height(x, y) < 0.01
                grass:stampBall(b.id, x or 0, y or 0, b.r, grounded)
            end
            if (x == nil or phase == "hand")
            then
                b.plane.alpha = 0
                b.shadow.alpha = 0
                scene_main:setRoll(b.plane, vec2.new(0, 0), 0)
                b.air_spin = 0
            else
                if (phase == "dead")
                then
                    b.fade = math.max(0, b.fade - dt * 2)
                end
                local d = 2 * b.r
                b.plane.translation = ptq_world(x, y, z)
                b.plane.rotation = vec3.new(pitch, 0, 0)
                b.plane.scaling = vec3.new(d * S, d * S, 1)
                b.plane.alpha = b.fade
                -- Shadow on the ground, larger & lighter as the ball rises
                local gz = terrain:height(x, y)
                local above = math.max(0, z - b.r - gz)
                local spread = 1 + above * 0.9
                b.shadow.translation = ptq_world(x, y, ptq_ground_z(x, y, d * 0.65 * spread) + 0.003)
                b.shadow.scaling = vec3.new(d * S * 1.25 * spread, d * S * 1.25 * spread, 1)
                b.shadow.alpha = b.fade / (spread * spread)
                -- Rolling: the texture slides along the ball's motion on screen
                local speed = math.sqrt(vx * vx + vy * vy)
                if (speed > 1e-3 and phase ~= "rest")
                then
                    local sx0, sy0 = world_to_screen(cam_main, ptq_world(x, y, z), ww, wh)
                    local k = 0.05 / speed
                    local sx1, sy1 = world_to_screen(cam_main, ptq_world(x + vx * k, y + vy * k, z), ww, wh)
                    if (sx0 ~= nil and sx1 ~= nil)
                    then
                        -- Screen y down, texture v up; features move with the
                        -- motion: the offset moves against it
                        local dx, dy = sx1 - sx0, -(sy1 - sy0)
                        -- Into the texture's tilted axes
                        local ct, st = math.cos(b.tilt), math.sin(b.tilt)
                        dx, dy = ct * dx - st * dy, st * dx + ct * dy
                        local spin = phase == "flight" and (b.air_spin or 0) or speed / (math.pi * b.r)
                        if (phase ~= "flight") then b.air_spin = spin end
                        scene_main:setRoll(b.plane, vec2.new(-dx, -dy), spin)
                    end
                elseif (phase ~= "flight")
                then
                    -- Stopped (rest, or too slow to have a direction): the
                    -- texture must stop too, not keep the last motion
                    b.air_spin = 0
                    scene_main:setRoll(b.plane, vec2.new(0, 0), 0)
                end
            end
        end
    end

    -- Screen shake (GL's ShakeGenerator): an offset (ptq_shake_vec) added to
    -- both cameras, computed once per frame
    ptq_shaker = GL.Shake.new(C.fx.shake.frequency, C.fx.shake.amplitude, C.fx.shake.decay)
    ptq_shake_vec = vec3.new(0, 0, 0)
    -- strength 0-1
    function ptq_shake (strength)
        local K = C.fx.shake
        ptq_shaker.amplitude = K.amplitude * strength
        ptq_shaker.duration = K.duration
        ptq_shaker.seed = math.random(1, 10000)
        ptq_shaker:restart()
    end
    function ptq_shake_update ()
        if (not ptq_shaker.playing) then ptq_shake_vec = vec3.new(0, 0, 0) return end
        local o = ptq_shaker:shake2D()
        ptq_shake_vec = vec3.new(o.x * S, o.y * S, 0)
    end

    -- Camera framing the court (the near edge, wider, fits the window)
    function ptq_frame_camera ()
        local ww, wh = window:getDimensions()
        if (ww <= 0 or wh <= 0) then return end
        local aspect = ww / wh
        local pitch = math.rad(-C.camera.pitch)
        local half_v = math.rad(C.camera.fov / 2)
        local half_h = math.atan(math.tan(half_v) * aspect)
        local half_len = (L / 2 + L * C.camera.margin) * S
        -- Distance from the court's center along the view axis for the
        -- near edge's width to fit
        local near_depth = (W / 2) * S * math.cos(pitch)
        local dist = half_len / math.tan(half_h) + near_depth
        local o = ptq_shake_vec
        cam_main.position = vec3.new(o.x, dist * math.sin(pitch) + o.y, dist * math.cos(pitch))
    end
    ptq_frame_camera()

    -- UI: own pixel camera (origin at the window's center, y up)
    ui_cam = GL.Camera.new()
    ui_cam.position = vec3.new(0, 0, 3)
    ui_cam.proj_type = GL.Projection.OrthoFixed
    hint_area = TR.Area.new(1400, 36)
    do
        local fmt = TR.Fmt.new()
        fmt.charsize = 20
        fmt.alignment = TR.Alignment.Center
        fmt.has_outline = true
        hint_area:setFmt(fmt)
    end
    hint_area.string = "Glisser puis relâcher : lancer  -  clic maintenu en vol : effet  -  R : nouvelle boule  -  E : lire le terrain"
    hint = GL.Plane.new(hint_area)
    hint_h = 36
    hint.scaling = vec3.new(hint_h, hint_h, 1)
    ui_renderer = GL.PlaneRenderer.new(ui_cam, true)
    ui_renderer.planes = { hint }

    window:addRenderer(scene_main)
    window:addRenderer(ui_renderer)

    -- State
    ptq = {
        current = nil,      -- ball being thrown / in play
        events = {},        -- log of the sim's events (debug, autotest)
    }
    ptq_require("throw")
    ptq_require("views")
    ptq_require("relief")
    ptq_require("rake")
    ptq_require("circle")
    ptq_require("rules")
    ptq_require("ai")
    ptq_require("icons")
    ptq_require("hud")
    ptq_require("particles")
    ptq_require("intro")
    ptq_require("powerups")
    ptq_require("game")
    ptq_require("grooves_test")

    cochonnet = ptq_new_ball("cochonnet")
    -- Free play (autotests of the physics & views): the cochonnet on the
    -- court, a boule in the hand, R for another. Else a match.
    function ptq_next_boule ()
        ptq.current = ptq_new_ball("boule", 1, 1)
        return ptq.current
    end
    local free = { m1 = true, m2 = true, m3 = true, m4 = true, solver = true, spread = true, fx = true, grass = true, relief = true, impacts = true, roll_materials = true, ghost = true, crater_timing = true, circle = true }
    ptq.free = petanque_autotest ~= nil and free[petanque_autotest] == true
    if (ptq.free)
    then
        ptq_circle_home()
        sim:place(cochonnet.id, 7, 0.15)
        ptq_next_boule()
    else
        hint.alpha = 0
        ptq_game_new()
    end

    if (petanque_autotest ~= nil) then ptq_require("autotest") end
    print(filename, "init end")

elseif (is_unloading)
then
    if (ptq_intro_stop ~= nil) then ptq_intro_stop() end
    if (ptq_roster_free ~= nil) then ptq_roster_free() end
    if (scene_main ~= nil) then window:removeRenderer(scene_main) end
    if (ui_renderer ~= nil) then window:removeRenderer(ui_renderer) end

elseif (is_running and ptq ~= nil)
then
    local C = petanque_config
    local ww, wh = window:getDimensions()

    ptq_shake_update()
    ptq_frame_camera()

    -- Time scale (autotests of whole matches)
    local sdt = dt * (ptq_time_scale or 1)

    -- Aiming, throw, steering, side view (lua/petanque/throw.lua). Free
    -- play: the player throws the boule in the hand.
    local b = ptq.current
    if (ptq.free and b ~= nil and sim:phase(b.id) == "hand" and not ptq.autopilot and ptq_throw.ready ~= b)
    then
        ptq_throw_ready(b)
    end
    -- Grooves test (G): over everything, blocks the game's input while open
    local testing = ptq_grooves_test_update ~= nil and ptq_grooves_test_update(ww, wh)
    if (G ~= nil and not testing)
    then
        ptq_game_input(ww, wh)
        ptq_powerup_input(G)
    end
    local thrown = ptq_throw_update(sdt)
    ptq_side_layout(ww, wh)
    if (G ~= nil) then ptq_game_update(sdt, thrown, ww, wh) end

    -- Physics & its events
    sim:step(sdt)
    for _, e in ipairs(sim:pollEvents()) do
        table.insert(ptq.events, e)
        ptq_view_event(e)
        ptq_particles_event(e)
        if (e.type == "out")
        then
            if (balls[e.id] ~= nil) then balls[e.id].dead = true end
            ptq_out_mark(e.x, e.y, balls[e.id] ~= nil and balls[e.id].team or nil)
            local K = C.fx.shake
            ptq_shake(ptq_clamp(math.abs(e.speed or 0) / K.ref_speed, K.min_strength, 1))
            print(string.format("petanque: ball %d out at (%.2f, %.2f)", e.id, e.x, e.y))
        end
    end

    ptq_particles_update(sdt)

    -- Dead boules fade out, then leave (the match's rules skip them). Free
    -- play: a dead cochonnet comes back (a match picks it up next mène).
    for _, ball in pairs(balls) do
        if (ball.fade <= 0 and ball ~= ptq.current)
        then
            if (ball ~= cochonnet)
            then
                ptq_remove_ball(ball)
            elseif (ptq.free)
            then
                ball.fade = 1
                sim:place(ball.id, 7, 0.15)
            end
        end
    end

    -- Debug (free play): R gives a new boule
    if (ptq.free and window:keyIsPressed(GL.KEY_R) and (b == nil or sim:phase(b.id) ~= "hand"))
    then
        ptq_next_boule()
    end

    -- Ground healing (optional): applied once a second, it recomposes the
    -- whole texture
    if ((C.terrain_relax or 0) > 0)
    then
        ptq.relax_t = (ptq.relax_t or 0) + sdt
        if (ptq.relax_t >= 1) then terrain:relax(C.terrain_relax, ptq.relax_t) ptq.relax_t = 0 end
    end
    ptq_terrain_pending()
    ptq_relief_update(dt)
    ptq_fit_court_bottom()
    ptq_compose_boules()
    ptq_sync_balls(sdt)
    terrain:update()
    if (grass ~= nil) then grass:update(sdt) end
    ptq_view_update(sdt, ww, wh)
    ptq_hud_update(G, dt, ww, wh)

    hint.translation = vec3.new(0, -wh / 2 + hint_h / 2 + 24, 0)

    if (petanque_autotest_step ~= nil) then petanque_autotest_step(dt) end
end
