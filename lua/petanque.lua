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
-- R: new boule (debug).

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
    function ptq_color_texture (rgb, alpha)
        local tex = GL.Texture.new()
        tex:setColor(RGBA.new((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff, alpha or 255))
        return tex
    end

    -- Terrain & physics
    terrain = TerrainMap.new(C.cells_x, C.cells_y, L, W, C.display_scale)
    for id, fields in pairs(C.materials) do terrain:setMaterial(id, fields) end
    ptq_require("terrain")
    _, ptq_preset_index = ptq_apply_preset(C.default_preset, 1)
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
    backdrop.translation = vec3.new(0, -2, 0)
    backdrop.scaling = vec3.new(L * S * 4, L * S * 4, 1)
    -- Under the court & its planks (no gap shows along the edges)
    under = ptq_add(GL.Plane.new(ptq_color_texture(0x4a3523)))
    under.rotation = vec3.new(-90, 0, 0)
    under.translation = vec3.new(0, -0.5, 0)
    under.scaling = vec3.new((L + 0.3) * S, (W + 0.3) * S, 1)
    ground = ptq_add(GL.Plane.new(terrain.texture))
    ground.rotation = vec3.new(-90, 0, 0)
    ground.translation = vec3.new(0, 0, 0)
    -- The texture's ratio stretches x: scaled by the court's width
    ground.scaling = vec3.new(W * S, W * S, 1)

    -- Borders: wooden planks around the court (a ball touching one is out)
    local plank_h, plank_t = 0.12, 0.06
    local wood = ptq_color_texture(C.colors.border)
    local wood_top = ptq_color_texture(C.colors.border_top)
    borders = {}
    local function plank (x, y, len, along_x)
        -- Front face (vertical, facing +z or turned for the ends) & top
        local face = ptq_add(GL.Plane.new(wood))
        local top = ptq_add(GL.Plane.new(wood_top))
        if (along_x)
        then
            face.translation = ptq_world(x, y, plank_h / 2)
            face.scaling = vec3.new(len * S, plank_h * S, 1)
            top.rotation = vec3.new(-90, 0, 0)
            top.translation = ptq_world(x, y, plank_h)
            top.scaling = vec3.new(len * S, plank_t * S, 1)
        else
            face.rotation = vec3.new(0, 90, 0)
            face.translation = ptq_world(x, y, plank_h / 2)
            face.scaling = vec3.new(len * S, plank_h * S, 1)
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

    -- Throwing circle (a ring on the ground)
    circle = ptq_add(GL.Plane.new(petanque_tex.ring(128, 0xf4efe6, 0.08)))
    circle.rotation = vec3.new(-90, 0, 0)
    circle.translation = ptq_world(C.circle_x, C.circle_y, 0.002)
    circle.scaling = vec3.new(0.5 * S, 0.5 * S, 1)

    -- Balls: sim id & planes (sphere, shadow)
    shadow_texture = petanque_tex.shadow(64)
    ball_textures = {
        petanque_tex.ball(128, C.colors.team[1], C.colors.team_line[1], "boule", 3),
        petanque_tex.ball(128, C.colors.team[2], C.colors.team_line[2], "boule", 5),
        cochonnet = petanque_tex.ball(64, C.colors.cochonnet, C.colors.cochonnet_line, "cochonnet", 7),
    }
    balls = {}
    -- New ball in the hand: kind "boule" | "cochonnet", team 1 | 2, owner
    function ptq_new_ball (kind, team, owner)
        local b = { kind = kind, team = team, owner = owner, alive = true, fade = 1 }
        b.id = sim:addBall(kind, team or -1, owner or -1)
        b.r = sim:radius(b.id)
        b.shadow = ptq_add(GL.Plane.new(shadow_texture))
        b.shadow.rotation = vec3.new(-90, 0, 0)
        b.shadow.alpha = 0
        local tex = kind == "cochonnet" and ball_textures.cochonnet or ball_textures[team or 1]
        b.plane = ptq_add(GL.Plane.new(tex))
        scene_main:setSphere(b.plane, true)
        -- Lines start at a random angle on each ball
        b.tilt = math.random() * 2 * math.pi
        scene_main:setRollTilt(b.plane, b.tilt)
        b.plane.alpha = 0
        balls[b.id] = b
        return b
    end
    function ptq_remove_ball (b)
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
                b.shadow.translation = ptq_world(x, y, gz + 0.003)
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
        cam_main.position = vec3.new(0, dist * math.sin(pitch), dist * math.cos(pitch))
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
    hint_area.string = "Glisser puis relâcher : lancer  -  clic maintenu en vol : effet  -  R : nouvelle boule  -  T : terrain"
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
    ptq_require("rules")
    ptq_require("ai")
    ptq_require("icons")
    ptq_require("hud")
    ptq_require("intro")
    ptq_require("powerups")
    ptq_require("game")

    cochonnet = ptq_new_ball("cochonnet")
    -- Free play (autotests of the physics & views): the cochonnet on the
    -- court, a boule in the hand, R for another. Else a match.
    function ptq_next_boule ()
        ptq.current = ptq_new_ball("boule", 1, 1)
        return ptq.current
    end
    local free = { m1 = true, m2 = true, m3 = true, m4 = true, solver = true, spread = true }
    ptq.free = petanque_autotest ~= nil and free[petanque_autotest] == true
    if (ptq.free)
    then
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
    if (G ~= nil)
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
        if (e.type == "out")
        then
            if (balls[e.id] ~= nil) then balls[e.id].dead = true end
            ptq_out_mark(e.x, e.y)
            print(string.format("petanque: ball %d out at (%.2f, %.2f)", e.id, e.x, e.y))
        end
    end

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

    -- Debug (free play): T cycles the terrain presets (in a match, T measures)
    if ((ptq.free or G == nil) and window:keyIsPressed(GL.KEY_T))
    then
        local n = #C.terrain_presets
        ptq_preset_index = (ptq_preset_index or 0) % n + 1
        ptq_apply_preset(ptq_preset_index, math.random(1, 100000))
        print("petanque: terrain " .. C.terrain_presets[ptq_preset_index].name)
    end

    -- Ground healing (optional): applied once a second, it recomposes the
    -- whole texture
    if ((C.terrain_relax or 0) > 0)
    then
        ptq.relax_t = (ptq.relax_t or 0) + sdt
        if (ptq.relax_t >= 1) then terrain:relax(C.terrain_relax, ptq.relax_t) ptq.relax_t = 0 end
    end
    ptq_sync_balls(sdt)
    terrain:update()
    ptq_view_update(sdt, ww, wh)
    ptq_hud_update(G, dt, ww, wh)

    hint.translation = vec3.new(0, -wh / 2 + hint_h / 2 + 24, 0)

    if (petanque_autotest_step ~= nil) then petanque_autotest_step(dt) end
end
