-- Dishes: the characters (actors) & their views. Character 1 is the player,
-- the others AI helpers (see ai.lua). The game mode (config.modes) gives how
-- many there are & the stations each one owns (its roles).
-- Each character has a camera & a SceneRenderer over the same world (every
-- plane goes into all of them: dsh_add), and a view sliding between its
-- stations. 1 character: drawn to the window. 2 or 3: split screen, one
-- panel each side by side (a SubScene per character, shown on a UI plane).
-- Run in the scene's environment (dsh_require), before anything adds planes.
-- dsh_actors_attach() once the UI renderer exists, dsh_actors_assign() once
-- the stations exist.

local C = dishes_config
local mode = C.modes[dsh_mode]

dsh_actors = {}
dsh_owner = {}          -- station -> its actor
dsh_split = #mode.roles > 1

local function new_camera ()
    local cam = GL.Camera.new()
    cam.proj_type = GL.Projection.Perspective
    cam.fov = C.camera.fov
    cam.z_near = 10
    cam.z_far = 20000
    return cam
end

for i, roles in ipairs(mode.roles) do
    local ch = C.characters[i] or {}
    local a = {
        index = i,
        name = ch.name or ("Perso " .. i),
        hand = ch.hand or "right",
        shirt = ch.shirt,
        idle = 0,           -- seconds with nothing to do (asleep after a while)
        ai = i > 1,
        skill = ch.ai,
        roles = {},
        cam = new_camera(),
        -- Panel in the window (pixels): x0, w, h; aspect w / h
        panel = { x0 = 0, w = 1, h = 1 },
    }
    for k, r in ipairs(roles) do a.roles[k] = r end
    local x = C.stations[a.roles[1]].x
    a.view = { x = x, y = 0, from_x = x, from_y = 0, to_x = x, to_y = 0, t = 1, station = a.roles[1] }
    a.scene = SceneRenderer.new(a.cam)
    a.scene.depth_sort = true
    a.scene.shadows = false
    a.scene.depth_of_field = false
    -- (lit, under a white ambient & no light: looks unlit. Only lit
    -- renderers are drawn with their SubScene's ratio, see SubScene.hpp)
    a.scene.lighting = true
    a.scene.ambient = vec3.new(1, 1, 1)
    dsh_actors[i] = a
end
dsh_player = dsh_actors[1]
-- (the player's, for the single view)
dsh_cam = dsh_player.cam
dsh_scene = dsh_player.scene
if (dishes_player_hand == "left" or dishes_player_hand == "right") then dsh_player.hand = dishes_player_hand end

-- A plane of the world, in every character's view
function dsh_add (plane)
    for _, a in ipairs(dsh_actors) do
        a.scene:addPlane(plane)
        a.scene:setCastShadow(plane, false)
        -- (unlit: the renderers are lit only for their SubScene's ratio;
        -- lit, see-through planes would come out darker)
        a.scene:setLightingFactor(plane, 0)
    end
    return plane
end
function dsh_remove (plane)
    for _, a in ipairs(dsh_actors) do a.scene:removePlane(plane) end
end

-- Views ---------------------------------------------------------------------

function dsh_actor_go (a, station, x, y)
    local V = a.view
    V.from_x, V.from_y = V.x, V.y
    V.to_x, V.to_y = x or C.stations[station].x, y or 0
    V.t, V.station = 0, station
end
function dsh_actor_settled (a)
    return a.view.t >= 1
end
function dsh_actor_owns (a, station)
    return dsh_owner[station] == a
end

-- The camera's height for its panel: view_height seen across it, and at
-- least view_width across (narrow panels: farther)
local function cam_dist (a)
    local aspect = a.panel.w / math.max(a.panel.h, 1)
    local half = math.max(C.camera.view_height / 2, C.camera.view_width / 2 / math.max(aspect, 0.1))
    return half / math.tan(math.rad(C.camera.fov / 2))
end

local function view_update (a, dt)
    local V = a.view
    local dist = math.sqrt((V.to_x - V.from_x) ^ 2 + (V.to_y - V.from_y) ^ 2)
    local time = C.view.slide_time * math.max(1, math.sqrt(dist / 1600))
    V.t = math.min(V.t + dt / time, 1)
    local k = V.t * V.t * (3 - 2 * V.t)
    V.x = V.from_x + (V.to_x - V.from_x) * k
    V.y = V.from_y + (V.to_y - V.from_y) * k
    a.cam.position = vec3.new(V.x, V.y, cam_dist(a))
end

-- The player's view (the single view's API)
dsh_view = dsh_player.view
function dsh_view_go (station, x, y) dsh_actor_go(dsh_player, station, x, y) end
function dsh_view_settled () return dsh_actor_settled(dsh_player) end

-- Where a character works: stays while its station has a dish; else the
-- first of its stations with a dish or a queue, the last step first (dishes
-- get finished before new ones start); else its first station (home)
local stations = function () return { wash = dsh_wash, rinse = dsh_rinse, dry = dsh_dry } end
function dsh_station_has_work (station)
    local S = stations()[station]
    local q = dsh_round ~= nil and dsh_round.queues[station] or nil
    return S.dish ~= nil or (q ~= nil and #q > 0)
end
-- Another station than this one of the actor has work
function dsh_actor_busy_elsewhere (a, station)
    for _, r in ipairs(a.roles) do
        if (r ~= station and dsh_station_has_work(r)) then return true end
    end
    return false
end
local function think (a)
    if (not dsh_actor_settled(a)) then return end
    local cur = a.view.station
    if (dsh_actor_owns(a, cur) and stations()[cur].dish ~= nil) then return end
    for _, st in ipairs({ "dry", "rinse", "wash" }) do
        if (dsh_actor_owns(a, st) and dsh_station_has_work(st))
        then
            if (st ~= cur) then dsh_actor_go(a, st) end
            return
        end
    end
    local home = a.roles[1]
    if (cur ~= home) then dsh_actor_go(a, home) end
end

-- Roles: which actor owns each station; the stations' hands follow
function dsh_actors_assign ()
    dsh_owner = {}
    for _, a in ipairs(dsh_actors) do
        for _, r in ipairs(a.roles) do dsh_owner[r] = a end
    end
    local set = { wash = dsh_wash_set_hand, rinse = dsh_rinse_set_hand, dry = dsh_dry_set_hand }
    for st, a in pairs(dsh_owner) do set[st](a.hand, a.index) end
end

-- Two characters swap places (the role bar): each one takes the other's
-- stations, view & panel as they are (nothing moves, the round goes on);
-- only who's there changes: the chibis, the hands & arms, the player's
-- control
function dsh_actors_swap (a, b)
    if (a == b) then return end
    a.roles, b.roles = b.roles, a.roles
    a.view, b.view = b.view, a.view
    a.slot_pos, b.slot_pos = b.slot_pos, a.slot_pos
    a.idle, b.idle = b.idle, a.idle
    a.brain, b.brain = nil, nil
    -- (the player's view, for the single view's API)
    dsh_view = dsh_player.view
    dsh_actors_assign()
end

-- Nothing to do: none of its stations has a dish or a queue
function dsh_actor_idle (a)
    for _, r in ipairs(a.roles) do
        if (dsh_station_has_work(r)) then return false end
    end
    return true
end
function dsh_set_player_hand (hand)
    dsh_player.hand = hand
    dsh_actors_assign()
end

-- Panels ---------------------------------------------------------------------

-- UI: the panels' planes (under everything else of dsh_ui), separators &
-- the characters' labels. Returns the planes to put first in dsh_ui.
function dsh_actors_attach ()
    local planes = {}
    if (not dsh_split) then window:addRenderer(dsh_player.scene) end
    for _, a in ipairs(dsh_split and dsh_actors or {}) do
        a.sub = SubScene.new(64, 64)
        a.sub:addRenderer(a.scene)
        -- (the counter & the wall cover it all: see-through planes mustn't
        -- darken it; an older executable: skipped)
        pcall(function () a.sub.opaque = true end)
        a.screen = GL.Plane.new(a.sub.texture)
        table.insert(planes, a.screen)
    end
    dsh_separators = {}
    for i = 2, (dsh_split and #dsh_actors or 1) do
        local sep = GL.Plane.new(dsh_color_texture(0x2b2b33))
        table.insert(dsh_separators, sep)
        table.insert(planes, sep)
    end
    for _, a in ipairs(dsh_actors) do
        local area = TR.Area.new(700, 40)
        local fmt = TR.Fmt.new()
        fmt.charsize = 22
        fmt.alignment = TR.Alignment.Center
        fmt.has_outline = true
        area:setFmt(fmt)
        a.label = { area = area, plane = GL.Plane.new(area), value = nil }
        a.label.plane.scaling = vec3.new(40, 40, 1)
        table.insert(planes, a.label.plane)
    end
    return planes
end

function dsh_actors_detach ()
    if (not dsh_split)
    then
        window:removeRenderer(dsh_player.scene)
        return
    end
    for _, a in ipairs(dsh_actors) do
        if (a.sub ~= nil) then a.sub:clearRenderers() end
    end
end

-- Lays the panels out: side by side in their stations' order (wash,
-- rinse, dry), sliding to their new place after a swap
local step_of = { wash = 1, rinse = 2, dry = 3 }
local function layout (ww, wh, dt)
    local n = #dsh_actors
    local order = {}
    for _, a in ipairs(dsh_actors) do table.insert(order, a) end
    table.sort(order, function (p, q) return step_of[p.roles[1]] < step_of[q.roles[1]] end)
    for slot, a in ipairs(order) do
        a.slot = slot
        a.slot_pos = a.slot_pos or slot
        local k = 1 - math.exp(-dt * 5 / C.chibi.swap_time)
        a.slot_pos = a.slot_pos + (slot - a.slot_pos) * k
        if (math.abs(a.slot_pos - slot) < 0.002) then a.slot_pos = slot end
    end
    for _, a in ipairs(dsh_actors) do
        local x0 = math.floor((a.slot_pos - 1) * ww / n)
        local x1 = math.floor(x0 + ww / n)
        a.panel.x0, a.panel.w, a.panel.h = x0, x1 - x0, wh
        if (a.sub ~= nil and (a.sub.width ~= a.panel.w or a.sub.height ~= wh))
        then
            a.sub:resize(a.panel.w, wh)
        end
        if (a.screen ~= nil)
        then
            -- (a plane keeps its texture's ratio: the smaller side)
            local side = math.min(a.panel.w, wh)
            a.screen.scaling = vec3.new(side, side, 1)
            a.screen.translation = vec3.new(-ww / 2 + x0 + a.panel.w / 2, 0, 0)
        end
        if (a.label ~= nil)
        then
            a.label.plane.translation = vec3.new(-ww / 2 + x0 + a.panel.w / 2, wh / 2 - 92, 0.6)
        end
    end
    for i, sep in ipairs(dsh_separators or {}) do
        -- (from under the time, centered at the top)
        local top = 64
        sep.scaling = vec3.new(6, wh - top, 1)
        sep.translation = vec3.new(-ww / 2 + math.floor(i * ww / n), -top / 2, 0.05)
    end
end

function dsh_actors_label (a, text)
    if (a.label ~= nil and a.label.value ~= text)
    then
        a.label.value = text
        a.label.area.string = text
    end
end

-- Every frame, before the stations: views, where each one goes
function dsh_actors_update (dt, ww, wh)
    layout(ww, wh, dt)
    for _, a in ipairs(dsh_actors) do
        think(a)
        view_update(a, dt)
        a.idle = dsh_actor_idle(a) and a.idle + dt or 0
    end
end
-- Every frame, after the stations: draws the panels
function dsh_actors_render ()
    for _, a in ipairs(dsh_actors) do
        if (a.sub ~= nil) then a.sub:render() end
    end
end

-- Cursors --------------------------------------------------------------------

-- A cursor: a point of a panel (pixels, y down) seen by its camera, each
-- station projecting it on its own planes. { cx, cy, held, cam, w, h }
function dsh_cursor_world (c, z)
    return cursor_on_plane(c.cam, c.cx, c.cy, c.w, c.h, vec3.new(0, 0, z), vec3.new(0, 0, 1))
end

-- The player's: the mouse (window pixels, into the player's panel), or
-- dsh_input_override = { cx, cy, held } (window pixels: the autotest)
function dsh_player_cursor ()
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
    local P = dsh_player.panel
    return { cx = cx - P.x0, cy = cy, held = held, cam = dsh_player.cam, w = P.w, h = P.h }
end

-- Window pixels of a world point, in the player's panel (the autotest)
function dsh_world_to_window (x, y, z)
    local P = dsh_player.panel
    local cx, cy = world_to_screen(dsh_player.cam, vec3.new(x, y, z or 0), P.w, P.h)
    if (cx == nil) then return nil end
    return cx + P.x0, cy
end
