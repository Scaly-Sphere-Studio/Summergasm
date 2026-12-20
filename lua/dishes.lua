-- Dishes minigame: dirty dishes (config.dish_count) go through 3 stations, side by side in the
-- same world: wash (hand & sponge: scrubs the dirt off, leaves foam), rinse
-- (spray gun: washes the foam off, wets the dish), dry (towel: wipes it dry,
-- then it's put away). Game modes (dishes_mode, set before loading
-- the scene, by the story or the menu's test buttons): 1 player alone, the
-- camera sliding between the stations; 2 or 3 characters in split screen,
-- the others AI helpers (see actors.lua & ai.lua).
--
-- Story: set before load_scene("dishes"), all optional:
--   dishes_mode = 1 | 2 | 3       characters (default 1)
--   dishes_count = n              dishes in the round (default config.dish_count)
--   dishes_player_hand = "left"   the player's hand
--   dishes_on_finished = function (result) ... end
--       called when the player closes the finish popup (every dish put
--       away), result = { time (seconds), record (beat the best), best
--       (the best before, nil: none), mode, count }: the story goes on from
--       there. Not set: back to the menu. Also game.vars.dishes_last_time
--       (tenths of seconds) & the best per mode & count:
--       game.vars.dishes_best_<mode>p_<count>.
-- Modules: lua/dishes/*.lua, run in this scene's environment (dsh_require).
-- Tuning: lua/dishes/config.lua. Art: resources/assets/dishes/ (placeholders
-- drawn in Lua until it exists, see lua/dishes/textures.lua).
--
-- World: planes facing the camera (looking down -z), the dishes on z = 0,
-- x right, y up.
--
-- Autotest: SUMMERGASM_LUA="dishes_autotest='m1'" SUMMERGASM_SCENE=dishes
-- (m1 .. m5, hands; m5: SUMMERGASM_LUA="dishes_autotest='m5' dishes_mode=3")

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
    -- (the story may set the round's size: dishes_count)
    if (type(dishes_count) == "number" and dishes_count >= 1) then C.dish_count = math.floor(dishes_count) end
    dsh_mode = C.modes[dishes_mode or 1] and (dishes_mode or 1) or 1

    dsh_require("textures")

    -- Characters, their cameras & views (2 or 3: split screen); every
    -- plane of the world goes into all their views (dsh_add)
    dsh_require("actors")
    dsh_require("sounds")

    -- Limbs: arms, sleeves, hoses, the water's stream... long strips of
    -- color from a point (a hand's sprite can't hold them whole, they'd end
    -- at its edge). width & length in world units.
    function dsh_limb_new (rgb, width, length, alpha)
        local plane = dsh_add(GL.Plane.new(dsh_color_texture(rgb, math.floor((alpha or 1) * 255 + 0.5))))
        return { plane = plane, width = width, length = length or 2400 }
    end
    -- A limb drawn with a texture (an arm & its sleeve: the wrist at the
    -- texture's top), stretched to width x length
    function dsh_limb_textured (tex, width, length)
        local plane = dsh_add(GL.Plane.new(tex))
        return { plane = plane, width = width, length = length, textured = true }
    end
    -- From (x, y) at height z, toward angle (degrees, 0: right, y up),
    -- starting from along it
    function dsh_limb_place (l, x, y, z, angle, from)
        local a = math.rad(angle)
        local mid = (from or 0) + l.length / 2
        l.plane.translation = vec3.new(x + math.cos(a) * mid, y + math.sin(a) * mid, z)
        l.plane.rotation = vec3.new(0, 0, angle - 90)
        local sy = l.length
        if (l.textured)
        then
            -- (a plane's height is scaling.y x the texture's height / width)
            local w, h = texture_size(l.plane.texture)
            if (w > 0 and h > 0) then sy = l.length * w / h end
        end
        l.plane.scaling = vec3.new(l.width, sy, 1)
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
        -- (tall: narrow split screen panels see more above & below)
        counter.translation = vec3.new((x0 + x1) / 2, -40, -100)
        counter.scaling = vec3.new(x1 - x0, 2400, 1)
    end

    dsh_require("foam")
    dsh_require("dish")
    dsh_require("splash")
    dsh_require("wash")
    dsh_require("rinse")
    dsh_require("dry")

    dsh_require("ai")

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
    -- (its own depth: else the 3D scene's, drawn before, cuts the UI where
    -- its planes are near the camera, e.g. an arm over the right pile)
    if (not pcall(function () dsh_ui.clear_depth_buffer = true end))
    then
        print(filename, "PlaneRenderer.clear_depth_buffer not bound: the UI may be cut by the scene")
    end
    -- (the panels first: the UI draws its planes in order)
    local planes = dsh_actors_attach()
    table.insert(planes, dsh_status.plane)
    table.insert(planes, dsh_hint.plane)
    dsh_ui.planes = planes
    window:addRenderer(dsh_ui)

    -- The round: dishes from station to station, timer (see flow.lua), the
    -- progress piles (hud.lua)
    dsh_require("flow")
    dsh_require("hud")
    -- Role bar (split screen): chibis to swap the characters' stations
    dsh_require("chibi")
    dsh_chibi_init()
    -- The finish popup, once every dish is put away
    dsh_require("finish")

    -- Who owns which station (the mode's roles), their hands
    dsh_actors_assign()

    if (dishes_autotest ~= nil) then dsh_require("autotest") end
    print(filename, "init end")

elseif (is_unloading)
then
    if (dsh_actors ~= nil) then dsh_actors_detach() end
    if (dsh_ui ~= nil) then window:removeRenderer(dsh_ui) end

elseif (is_running and dsh_wash ~= nil)
then
    local C = dishes_config
    local ww, wh = window:getDimensions()

    if (window:keyIsPressed(GL.KEY_L))
    then
        dsh_set_player_hand(dsh_player.hand == "left" and "right" or "left")
    end

    -- Characters go where their work is; each station gets its owner's
    -- cursor once there (the player's mouse, a helper's AI)
    dsh_actors_update(dt, ww, wh)
    -- (the finish popup, then the role bar, hold the pointer: no scrubbing
    -- under them)
    local popup = dsh_finish_update(dt, ww, wh)
    local bar = popup or dsh_chibi_update(dt, ww, wh)
    local function cursor_for (station)
        local a = dsh_owner[station]
        if (a == nil or a.view.station ~= station or not dsh_actor_settled(a)) then return nil end
        if (a.ai) then return dsh_ai_cursor(a, dt) end
        if (bar) then return nil end
        return dsh_player_cursor()
    end
    dsh_wash_update(dt, cursor_for("wash"))
    dsh_rinse_update(dt, cursor_for("rinse"))
    dsh_dry_update(dt, cursor_for("dry"))
    dsh_splash_update(dt)
    dsh_tex_update()
    dsh_round_update(dt)
    dsh_hud_update(dt, ww, wh)

    -- Status: the step at a station (0 -> 100 %: see dsh_percent); the
    -- player's at the top (1 player), each character's over its panel
    -- (split screen) with the time at the top; the results at the end
    local function step (station)
        if (station == "dry" and dsh_dry.dish ~= nil)
        then
            return string.format("Sec : %d %%", dsh_percent(dsh_dry_coverage(), C.dry.done_at))
        elseif (station == "rinse" and dsh_rinse.dish ~= nil)
        then
            return string.format("Rincé : %d %%", dsh_percent(dsh_rinse_progress(), 1))
        elseif (station == "wash" and dsh_wash.dish ~= nil)
        then
            return string.format("Propre : %d %%", dsh_percent(dsh_wash_coverage(), C.wash.done_at))
        end
        return "En attente..."
    end
    local at = dsh_view.station
    local R = dsh_round
    local status
    -- The score: the time until every dish is put away, centered (the
    -- results: the finish popup)
    status = dsh_format_time(R.time)
    -- Each panel's step (who's who: the chibis & the player's marker)
    for _, a in ipairs(dsh_actors) do
        dsh_actors_label(a, dsh_round_over() and "" or step(a.view.station))
    end
    if (status ~= dsh_status.value)
    then
        dsh_status.value = status
        dsh_status.area.string = status
    end
    local hint = dsh_hints[at] or ""
    if (dsh_split) then hint = hint .. "    -    Glisser un perso sur un autre : échanger les postes" end
    if (dsh_round_over()) then hint = "" end
    if (hint ~= dsh_hint.value)
    then
        dsh_hint.value = hint
        dsh_hint.area.string = hint
    end
    -- (over the split screen panels, drawn before them at height 0)
    dsh_status.plane.translation = vec3.new(0, wh / 2 - dsh_status.h / 2 - 16, 0.5)
    -- (split screen: at the top, the bottom is the role bar's)
    if (dsh_split)
    then
        dsh_hint.plane.translation = vec3.new(0, wh / 2 - 140, 0.5)
    else
        dsh_hint.plane.translation = vec3.new(0, -wh / 2 + dsh_hint.h / 2 + 24, 0.5)
    end

    dsh_actors_render()

    if (dishes_autotest_step ~= nil) then dishes_autotest_step(dt) end
end
