-- Pétanque: grooves test (G). 9 boules in a 3x3 grid over the whole window,
-- drawn by the sphere shader (SceneRenderer:setSphere / setRoll) like in the
-- game, to see how the grooves images look on a ball. Rows: 3 grooves
-- images of the list (config.textures: the files of grooves_folder, then
-- boule_grooves, then none), columns: team 1's tint, team 2's, no tint.
-- Each ball rolls its own way.
-- Keys: Left / Right (or Up / Down) scroll the list by one image, PageUp /
-- PageDown the curve (how much the texture wraps around the ball, see
-- config.sphere_curve: copy the value shown there), Space pauses / resumes
-- the rolling, F5 reloads everything, G closes.
-- Hot reload (while open, twice a second): new / removed files of the folder
-- update the list, a saved image is reloaded (asset_time, see mylua.cpp).
-- Its own SceneRenderer & camera, drawn by a SubScene into a texture shown
-- on a UI plane (over everything). Run in the scene's environment
-- (ptq_require), after ui_renderer.

local C = petanque_config
local T = C.textures or {}

ptq_grooves_test = { open = false, rolling = true, first = 1, list = {},
    curve = (C.sphere_curve or {}).boule or 1 }
local GT = ptq_grooves_test

local BALL = 100        -- ball diameter (world units)
local GAP = 140         -- distance between centers
local ROLL_SPEED = 0.12 -- texture widths / s
local WATCH = 0.5       -- seconds between two checks of the files

local columns = {
    { tint = C.colors.team[1], label = "Équipe 1" },
    { tint = C.colors.team[2], label = "Équipe 2" },
    { tint = 0xffffff, label = "Sans teinte" },
}

-- The grooves images: the folder's (blank skipped), the fallback, then none
-- ({ path = nil }). Entries: { path, label }
local function scan ()
    local list = {}
    local seen = {}
    local function add (path, label)
        if (path ~= nil and seen[path]) then return end
        if (path ~= nil) then seen[path] = true end
        table.insert(list, { path = path, label = label })
    end
    if (T.grooves_folder ~= nil and T.grooves_pattern ~= nil)
    then
        for _, name in ipairs(list_assets(T.grooves_folder)) do
            if (name:match(T.grooves_pattern) and not name:lower():find("blank", 1, true))
            then
                add(T.grooves_folder .. "/" .. name, name)
            end
        end
    end
    if (T.boule_grooves ~= nil) then add(T.boule_grooves, T.boule_grooves:match("[^/]+$")) end
    add(nil, "sans rainures")
    return list
end

-- Last write of an asset (nil: unknown, or asset_time missing: rebuild)
local function file_time (path)
    if (path == nil or asset_time == nil) then return nil end
    return asset_time(path)
end

-- Images, by path: { tex, time }. Reloaded: a new texture (seen as loading
-- by compose_boule until the file is read)
local images = {}
local function image (path, reload)
    if (path == nil) then return nil end
    local im = images[path]
    if (im == nil or reload)
    then
        im = { tex = GL.Texture.new(path), time = file_time(path) }
        images[path] = im
    end
    return im.tex
end

-- Scene: a camera looking down -z at the grid (planes facing it)
local cam = GL.Camera.new()
cam.proj_type = GL.Projection.Perspective
cam.fov = 30
cam.z_near = 10
cam.z_far = 5000
set_camera_rotation(cam, 0, 0)
cam.position = vec3.new(0, 0, (1.5 * GAP + BALL) / math.tan(math.rad(15)))
local scene = SceneRenderer.new(cam)
scene.depth_sort = true
scene.shadows = false
scene.depth_of_field = false
scene.ambient = vec3.new(1, 1, 1)

local material = T.boule_material ~= nil and GL.Texture.new(T.boule_material) or nil

-- Balls: balls[row][col] = { plane, out (composed texture), dir }
GT.balls = {}
for r = 1, 3 do
    GT.balls[r] = {}
    for c = 1, 3 do
        local i = (r - 1) * 3 + c
        local out = GL.Texture.new()
        local plane = GL.Plane.new(out)
        scene:addPlane(plane)
        scene:setCastShadow(plane, false)
        plane.translation = vec3.new((c - 2) * GAP, (2 - r) * GAP, 0)
        plane.scaling = vec3.new(BALL, BALL, 1)
        scene:setSphere(plane, true)
        ptq_set_sphere_curve(plane, GT.curve)
        scene:setRollTilt(plane, (i - 1) * math.pi / 9)
        local a = (i - 1) * 2 * math.pi / 9
        GT.balls[r][c] = { plane = plane, out = out, dir = vec2.new(math.cos(a), math.sin(a)) }
    end
end

-- Compositions left to do (their images loading): { out, grooves, tint, seed }
local pending = {}
local function compose ()
    for i = #pending, 1, -1 do
        local p = pending[i]
        if (petanque_tex.compose_boule(p.out, material, p.grooves, p.tint, p.seed)) then table.remove(pending, i) end
    end
end

local function set_rolling (on)
    GT.rolling = on
    for r = 1, 3 do
        for c = 1, 3 do
            local b = GT.balls[r][c]
            scene:setRoll(b.plane, b.dir, on and ROLL_SPEED or 0)
        end
    end
end

-- Drawn into a texture the size of the window, shown over the UI
local ww0, wh0 = window:getDimensions()
local sub = SubScene.new(math.max(ww0, 1), math.max(wh0, 1))
sub:addRenderer(scene)
sub:setClearColor(0.12, 0.13, 0.15, 0.96)
local screen = GL.Plane.new(sub.texture)
screen.alpha = 0
ui_renderer:addPlane(screen)

-- Labels: rows (left of the grid), columns (above), title & keys (top)
local function label (w, size, align)
    local area = TR.Area.new(w, size + 10)
    local fmt = TR.Fmt.new()
    fmt.charsize = size
    fmt.alignment = align or TR.Alignment.Center
    fmt.has_outline = true
    area:setFmt(fmt)
    local plane = GL.Plane.new(area)
    plane.scaling = vec3.new(size + 10, size + 10, 1)
    plane.alpha = 0
    ui_renderer:addPlane(plane)
    return { area = area, plane = plane, w = w }
end
local title = label(1400, 24)
local keys = label(1400, 18)
keys.area.string = "Gauche / Droite : défiler  -  Page préc. / suiv. : courbure  -  Espace : pause / rouler  -  F5 : recharger  -  G : fermer"
local row_labels, col_labels = {}, {}
for r = 1, 3 do row_labels[r] = label(360, 18, TR.Alignment.Right) end
for c, col in ipairs(columns) do
    col_labels[c] = label(240, 18)
    col_labels[c].area.string = col.label
end

-- Rows shown: the list from GT.first (wrapping), fewer if the list is short
local function shown_rows ()
    return math.min(3, #GT.list)
end
local function entry (r)
    return GT.list[(GT.first + r - 2) % #GT.list + 1]
end

-- Composes the rows from the list (images reloaded if reload)
local function refresh (reload)
    pending = {}
    local n = shown_rows()
    for r = 1, 3 do
        local e = r <= n and entry(r) or nil
        row_labels[r].area.string = e and string.format("%d/%d  %s", (GT.first + r - 2) % #GT.list + 1, #GT.list, e.label) or ""
        for c, col in ipairs(columns) do
            local b = GT.balls[r][c]
            b.plane.alpha = e and 1 or 0
            if (e ~= nil)
            then
                table.insert(pending, { out = b.out, grooves = image(e.path, reload), tint = col.tint, seed = 1 + 2 * c })
            end
        end
    end
    title.area.string = string.format("Test des rainures  (%d image%s)  -  courbure %.1f",
        #GT.list - 1, #GT.list > 2 and "s" or "", GT.curve)
    compose()
end

-- Rescans the folder & the shown files' times: true if anything changed
local function changed ()
    local list = scan()
    local differs = #list ~= #GT.list
    for i = 1, #list do
        if (differs or list[i].path ~= GT.list[i].path) then differs = true break end
    end
    if (differs)
    then
        -- Keeps the first row on the same image if it's still there
        local keep = GT.list[GT.first] and GT.list[GT.first].path
        GT.list = list
        GT.first = 1
        for i, e in ipairs(list) do if (e.path == keep) then GT.first = i break end end
    end
    for r = 1, shown_rows() do
        local path = entry(r).path
        local im = path and images[path]
        if (im ~= nil)
        then
            local t = file_time(path)
            if (t ~= nil and t ~= im.time)
            then
                print("petanque: grooves test, reloading " .. path)
                image(path, true)
                differs = true
            end
        end
    end
    return differs
end

GT.list = scan()
refresh(false)
set_rolling(true)

local function show (on)
    local a = on and 1 or 0
    screen.alpha = a
    title.plane.alpha = a
    keys.plane.alpha = a
    for _, l in ipairs(row_labels) do l.plane.alpha = a end
    for _, l in ipairs(col_labels) do l.plane.alpha = a end
end

function ptq_grooves_test_toggle ()
    GT.open = not GT.open
    show(GT.open)
    -- Up to date when opened
    if (GT.open) then
        GT.watch_t = 0
        if (changed()) then refresh(false) end
    end
end

-- World point of the grid to UI pixels (origin at the center, y up)
local function to_ui (x, y, ww, wh)
    local sx, sy = world_to_screen(cam, vec3.new(x, y, 0), ww, wh)
    if (sx == nil) then return 0, 0 end
    return sx - ww / 2, wh / 2 - sy
end

-- Each frame. Returns true while open (the game's input is blocked).
function ptq_grooves_test_update (ww, wh)
    if (window:keyIsPressed(GL.KEY_G)) then ptq_grooves_test_toggle() end
    if (not GT.open) then return false end
    -- No aiming from a click on the test
    ptq_throw.click_armed = false
    if (window:keyIsPressed(GL.KEY_SPACE)) then set_rolling(not GT.rolling) end
    local step = 0
    if (window:keyIsPressed(GL.KEY_RIGHT) or window:keyIsPressed(GL.KEY_DOWN)) then step = 1 end
    if (window:keyIsPressed(GL.KEY_LEFT) or window:keyIsPressed(GL.KEY_UP)) then step = -1 end
    if (step ~= 0 and #GT.list > 0)
    then
        GT.first = (GT.first - 1 + step) % #GT.list + 1
        refresh(false)
    end
    -- Curve, by 0.1
    local dc = 0
    if (window:keyIsPressed(GL.KEY_PAGE_UP)) then dc = 0.1 end
    if (window:keyIsPressed(GL.KEY_PAGE_DOWN)) then dc = -0.1 end
    if (dc ~= 0)
    then
        GT.curve = ptq_clamp(math.floor((GT.curve + dc) * 10 + 0.5) / 10, 0, 1)
        for r = 1, 3 do
            for c = 1, 3 do ptq_set_sphere_curve(GT.balls[r][c].plane, GT.curve) end
        end
        print(string.format("petanque: grooves test, sphere curve %.1f", GT.curve))
        refresh(false)
    end
    if (window:keyIsPressed(GL.KEY_F5))
    then
        GT.list = scan()
        GT.first = math.min(GT.first, #GT.list)
        refresh(true)
    end
    -- Hot reload
    GT.watch_t = (GT.watch_t or 0) + dt
    if (GT.watch_t >= WATCH)
    then
        GT.watch_t = 0
        if (changed()) then refresh(false) end
    end
    compose()

    if (ww <= 0 or wh <= 0) then return true end
    if (sub.width ~= ww or sub.height ~= wh) then sub:resize(ww, wh) end
    sub:render()
    screen.scaling = vec3.new(wh, wh, 1)
    screen.translation = vec3.new(0, 0, 1)
    -- Labels
    local r_px = to_ui(BALL / 2, 0, ww, wh)
    for r, l in ipairs(row_labels) do
        local x, y = to_ui(-GAP, (2 - r) * GAP, ww, wh)
        l.plane.translation = vec3.new(x - r_px - 24 - l.w / 2, y, 1.5)
    end
    for c, l in ipairs(col_labels) do
        local x, y = to_ui((c - 2) * GAP, GAP, ww, wh)
        l.plane.translation = vec3.new(x, y + r_px + 28, 1.5)
    end
    title.plane.translation = vec3.new(0, wh / 2 - 40, 1.5)
    keys.plane.translation = vec3.new(0, wh / 2 - 72, 1.5)
    return true
end
