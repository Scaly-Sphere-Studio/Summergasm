-- Dishes minigame: dirty dishes (config.dish_count) go through 3 stations, side by side in the
-- same world: wash (hand & sponge: scrubs the dirt off, leaves foam), rinse
-- (spray gun: washes the foam off, wets the dish), dry (towel: wipes it dry,
-- then it's put away). Game modes (dishes_mode, set before loading
-- the scene): 1 player alone, the camera sliding between the stations; 2 or
-- 3 characters in split screen, the others AI helpers (M5).
-- Modules: lua/dishes/*.lua, run in this scene's environment (dsh_require).
-- Tuning: lua/dishes/config.lua. Art: resources/assets/dishes/ (placeholders
-- drawn in Lua until it exists, see lua/dishes/textures.lua).
--
-- World: planes facing the camera (looking down -z), the dishes on z = 0,
-- x right, y up.
--
-- Autotest: SUMMERGASM_LUA="dishes_autotest='m1'" SUMMERGASM_SCENE=dishes (m1, m2)

if (is_loading)
then
    print(filename, "init start")
    if (Painter == nil or petanque_tex == nil)
    then
        error("Painter or petanque_tex is missing: rebuild Summergasm")
    end
    function dsh_require (name)
        local chunk, err = loadfile(script_path("dishes/" .. name), "t", _ENV)
        if (chunk == nil) then error(err) end
        return chunk()
    end
    dsh_require("config")
    local C = dishes_config
    dsh_mode = C.modes[dishes_mode or 1] and (dishes_mode or 1) or 1

    dsh_require("textures")

    -- Camera: perspective, looking down -z at the stations
    dsh_cam = GL.Camera.new()
    dsh_cam.proj_type = GL.Projection.Perspective
    dsh_cam.fov = C.camera.fov
    dsh_cam.z_near = 10
    dsh_cam.z_far = 20000
    dsh_cam_dist = (C.camera.view_height / 2) / math.tan(math.rad(C.camera.fov / 2))
    function dsh_look_at (x, y)
        dsh_cam.position = vec3.new(x, y or 0, dsh_cam_dist)
    end
    dsh_look_at(C.stations.wash.x, 0)

    dsh_scene = SceneRenderer.new(dsh_cam)
    dsh_scene.depth_sort = true
    dsh_scene.shadows = false
    dsh_scene.depth_of_field = false
    dsh_scene.lighting = false
    dsh_scene.ambient = vec3.new(1, 1, 1)

    function dsh_add (plane)
        dsh_scene:addPlane(plane)
        dsh_scene:setCastShadow(plane, false)
        return plane
    end
    function dsh_remove (plane)
        dsh_scene:removePlane(plane)
    end

    -- Limbs: arms, sleeves, hoses, the water's stream... long strips of
    -- color from a point (a hand's sprite can't hold them whole, they'd end
    -- at its edge). width & length in world units.
    function dsh_limb_new (rgb, width, length, alpha)
        local plane = dsh_add(GL.Plane.new(dsh_color_texture(rgb, math.floor((alpha or 1) * 255 + 0.5))))
        return { plane = plane, width = width, length = length or 2400 }
    end
    -- From (x, y) at height z, toward angle (degrees, 0: right, y up),
    -- starting from along it
    function dsh_limb_place (l, x, y, z, angle, from)
        local a = math.rad(angle)
        local mid = (from or 0) + l.length / 2
        l.plane.translation = vec3.new(x + math.cos(a) * mid, y + math.sin(a) * mid, z)
        l.plane.rotation = vec3.new(0, 0, angle - 90)
        l.plane.scaling = vec3.new(l.width, l.length, 1)
    end
    -- World point of a sprite's texture point (tx, ty: -1..1, y down), the
    -- sprite at (x, y), size units, turned by angle (degrees)
    function dsh_sprite_point (x, y, size, angle, tx, ty)
        local a = math.rad(angle)
        local lx, ly = tx * size / 2, -ty * size / 2
        return x + lx * math.cos(a) - ly * math.sin(a), y + lx * math.sin(a) + ly * math.cos(a)
    end

    -- Background along the stations: a tiled wall & the counter's edge
    do
        local x0, x1 = C.stations.wash.x - 1600, C.stations.dry.x + 1600
        local wall = dsh_add(GL.Plane.new(dsh_tex.wall()))
        wall.translation = vec3.new((x0 + x1) / 2, 0, -200)
        -- (a texture's height / width stretches the plane's height: 4 x 128)
        wall.scaling = vec3.new(x1 - x0, 2000 / 32, 1)
        local counter = dsh_add(GL.Plane.new(dsh_color_texture(C.colors.counter)))
        counter.translation = vec3.new((x0 + x1) / 2, -40, -100)
        counter.scaling = vec3.new(x1 - x0, 820, 1)
    end

    dsh_require("foam")
    dsh_require("dish")
    dsh_require("splash")
    dsh_require("wash")
    dsh_require("rinse")
    dsh_require("dry")

    -- Camera between the stations (1 player): slides to a station (its
    -- place, or (x, y)), eased. The player works at dsh_view.station once
    -- it got there.
    local x0 = C.stations.wash.x
    dsh_view = { x = x0, y = 0, from_x = x0, from_y = 0, to_x = x0, to_y = 0, t = 1, station = "wash" }
    function dsh_view_go (station, x, y)
        local V = dsh_view
        V.from_x, V.from_y = V.x, V.y
        V.to_x, V.to_y = x or C.stations[station].x, y or 0
        V.t, V.station = 0, station
    end
    function dsh_view_settled ()
        return dsh_view.t >= 1
    end
    function dsh_view_update (dt)
        local V = dsh_view
        -- (longer trips take a little longer)
        local dist = math.sqrt((V.to_x - V.from_x) ^ 2 + (V.to_y - V.from_y) ^ 2)
        local time = C.view.slide_time * math.max(1, math.sqrt(dist / 1600))
        V.t = math.min(V.t + dt / time, 1)
        local k = V.t * V.t * (3 - 2 * V.t)
        V.x = V.from_x + (V.to_x - V.from_x) * k
        V.y = V.from_y + (V.to_y - V.from_y) * k
        dsh_look_at(V.x, V.y)
    end

    -- UI: own pixel camera (origin at the window's center, y up)
    dsh_ui_cam = GL.Camera.new()
    dsh_ui_cam.position = vec3.new(0, 0, 3)
    dsh_ui_cam.proj_type = GL.Projection.OrthoFixed
    local function text (w, h, size)
        local area = TR.Area.new(w, h)
        local fmt = TR.Fmt.new()
        fmt.charsize = size
        fmt.alignment = TR.Alignment.Center
        fmt.has_outline = true
        area:setFmt(fmt)
        local plane = GL.Plane.new(area)
        plane.scaling = vec3.new(h, h, 1)
        return { area = area, plane = plane, h = h, value = nil }
    end
    dsh_status = text(1500, 44, 26)
    dsh_hint = text(1400, 36, 20)
    dsh_hints = {
        wash = "Maintenir le clic et frotter : enlever la saleté    -    L : gaucher / droitier",
        rinse = "Maintenir le clic : rincer la mousse au jet d'eau    -    L : gaucher / droitier",
        dry = "Maintenir le clic et frotter : essuyer    -    L : gaucher / droitier",
    }
    dsh_ui = GL.PlaneRenderer.new(dsh_ui_cam, true)
    dsh_ui.planes = { dsh_status.plane, dsh_hint.plane }

    window:addRenderer(dsh_scene)
    window:addRenderer(dsh_ui)

    -- Round, 1 player (M4 brings the queues): a dirty dish into the sink,
    -- scrubbed, slides to the rinse with the camera, rinsed, then to the
    -- towel, dried & put away, then the camera slides back to the sink for
    -- the next one
    dsh_round = { dealt = 0, washed = 0, rinsed = 0, dried = 0 }
    function dsh_round_over ()
        return dsh_round.dried >= C.dish_count
    end
    dsh_wash.take = function ()
        if (dsh_round.dealt >= C.dish_count) then return nil end
        if (dsh_rinse_busy() or dsh_dry_busy() or dsh_view.station ~= "wash") then return nil end
        dsh_round.dealt = dsh_round.dealt + 1
        local kind = C.dish_cycle[(dsh_round.dealt - 1) % #C.dish_cycle + 1]
        return dsh_dish_new(kind)
    end
    dsh_wash.on_done = function (d)
        dsh_round.washed = dsh_round.washed + 1
        dsh_rinse_receive(d)
        dsh_view_go("rinse")
    end
    dsh_rinse.on_done = function (d)
        dsh_round.rinsed = dsh_round.rinsed + 1
        dsh_dry_receive(d)
        dsh_view_go("dry")
    end
    dsh_dry.on_done = function (d)
        dsh_round.dried = dsh_round.dried + 1
        dsh_view_go("wash")
    end

    -- Characters' hands (1: the player). 1 player: the player's hand at
    -- every station. L switches it.
    dsh_hands = {}
    for i, ch in ipairs(C.characters) do dsh_hands[i] = ch.hand or "right" end
    if (dishes_player_hand == "left" or dishes_player_hand == "right") then dsh_hands[1] = dishes_player_hand end
    function dsh_apply_hands ()
        dsh_wash_set_hand(dsh_hands[1])
        dsh_rinse_set_hand(dsh_hands[1])
        dsh_dry_set_hand(dsh_hands[1])
    end
    function dsh_set_player_hand (hand)
        dsh_hands[1] = hand
        dsh_apply_hands()
    end
    dsh_apply_hands()

    -- Cursors: a point of a view (pixels, y down) seen by a camera, each
    -- station projecting it on its own planes (dsh_cursor_world).
    -- { cx, cy, held, cam, w, h }
    function dsh_cursor_world (c, z)
        return cursor_on_plane(c.cam, c.cx, c.cy, c.w, c.h, vec3.new(0, 0, z), vec3.new(0, 0, 1))
    end
    -- The player's: the mouse, or dsh_input_override = { cx, cy, held }
    -- (window pixels: the autotest)
    function dsh_player_cursor (ww, wh)
        local o = dsh_input_override
        local cx, cy, held
        if (o ~= nil)
        then
            cx, cy, held = o.cx, o.cy, o.held
        else
            cx, cy = window:getCursorPos()
            held = window:clickIsHeld(GL.LEFT_CLICK)
        end
        if (cx == nil) then return nil end
        return { cx = cx, cy = cy, held = held, cam = dsh_cam, w = ww, h = wh }
    end

    if (dishes_autotest ~= nil) then dsh_require("autotest") end
    print(filename, "init end")

elseif (is_unloading)
then
    if (dsh_scene ~= nil) then window:removeRenderer(dsh_scene) end
    if (dsh_ui ~= nil) then window:removeRenderer(dsh_ui) end

elseif (is_running and dsh_wash ~= nil)
then
    local C = dishes_config
    local ww, wh = window:getDimensions()

    if (window:keyIsPressed(GL.KEY_L))
    then
        dsh_set_player_hand(dsh_hands[1] == "left" and "right" or "left")
    end
    dsh_view_update(dt)
    -- The player works where the camera is, once there
    local cursor = dsh_view_settled() and dsh_player_cursor(ww, wh) or nil
    local at = dsh_view.station
    dsh_wash_update(dt, at == "wash" and cursor or nil)
    dsh_rinse_update(dt, at == "rinse" and cursor or nil)
    dsh_dry_update(dt, at == "dry" and cursor or nil)
    dsh_splash_update(dt)

    -- Status of the station in view, dishes done (dried & put away)
    local done = dsh_round.dried
    local status
    if (dsh_round_over())
    then
        status = string.format("Terminé ! %d / %d", done, C.dish_count)
    elseif (at == "dry" and dsh_dry.dish ~= nil)
    then
        status = string.format("Sec : %d %%    -    Vaisselle : %d / %d",
            math.floor(dsh_dry_coverage() * 100 + 0.5), done, C.dish_count)
    elseif (at == "rinse" and dsh_rinse.dish ~= nil)
    then
        status = string.format("Mousse : %d    -    Rincé : %d %%    -    Vaisselle : %d / %d",
            dsh_foam_count(dsh_rinse.dish), math.floor(dsh_rinse_coverage() * 100 + 0.5),
            done, C.dish_count)
    else
        status = string.format("Propre : %d %%    -    Vaisselle : %d / %d",
            math.floor(dsh_wash_coverage() * 100 + 0.5), done, C.dish_count)
    end
    if (status ~= dsh_status.value)
    then
        dsh_status.value = status
        dsh_status.area.string = status
    end
    local hint = dsh_hints[at] or ""
    if (dsh_round_over()) then hint = "Échap : menu" end
    if (hint ~= dsh_hint.value)
    then
        dsh_hint.value = hint
        dsh_hint.area.string = hint
    end
    dsh_status.plane.translation = vec3.new(0, wh / 2 - dsh_status.h / 2 - 16, 0)
    dsh_hint.plane.translation = vec3.new(0, -wh / 2 + dsh_hint.h / 2 + 24, 0)

    if (dishes_autotest_step ~= nil) then dishes_autotest_step(dt) end
end
