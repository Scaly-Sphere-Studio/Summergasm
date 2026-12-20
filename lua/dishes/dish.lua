-- Dishes: a dish. Made of its art (one texture per kind, any shape: plate,
-- bowl, glass, fork, baguette... see config.dish_types) and generic layers
-- over it, each clipped to the art's silhouette (Painter:setMask):
--   dirt: a dirt decal (config.assets.dirt), shown from the start; the
--         sponge erases it (wash)
--   wet:  the wet film (config.assets.wet), revealed where the water hits
--         (rinse), erased by the towel (dry)
-- then the foam particles the sponge left on it (see foam.lua; the hose
-- washes them away). See-through art (a glass) works the same: the layers
-- only add over it, & drying takes the film off.
-- Steps & their coverage: "clean" (dirt erased), "wet" (film revealed),
-- "dry" (film erased). Each keeps a grid of cells inside the art's shape
-- (texture_alpha_grid), marked by the same strokes as its painter (no
-- reading back the strokes from the GPU).
-- Strokes are given in the dish's uv (0-1, v = 0 at the top, as Painter).
-- Run in the scene's environment (dsh_require).

local C = dishes_config

-- Steps: their layer, erasing or revealing, their brush's settings
local steps = {
    clean = { layer = "dirt", erase = true, cfg = function () return C.wash end },
    wet = { layer = "wet", erase = false, cfg = function () return C.rinse end },
    dry = { layer = "wet", erase = true, cfg = function () return C.dry end },
}
-- Layers toward the camera (z offset of each above the art), the step that
-- sets their painter's radius
local layer_order = { "dirt", "wet" }
local layer_base = { dirt = "clean", wet = "wet" }

local next_id = 0

-- Shape of the art as cells (nil while its texture loads), cached per kind
local shapes = {}
local function shape_of (kind)
    if (shapes[kind] ~= nil) then return shapes[kind] end
    local n = C.coverage.cells
    local cells = texture_alpha_grid(dsh_tex.dish_art(kind), n, C.coverage.alpha)
    if (cells == nil) then return nil end
    -- (a cell counts if it's well inside: its neighbors in the shape too, so
    -- the brush's soft edge can cover it)
    local inside = {}
    local count, reach = 0, 0
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local ok = cells[j * n + i + 1]
            if (ok and C.coverage.shrink)
            then
                for _, o in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                    local ii, jj = i + o[1], j + o[2]
                    if (ii < 0 or jj < 0 or ii >= n or jj >= n or not cells[jj * n + ii + 1]) then ok = false end
                end
            end
            inside[j * n + i] = ok
            if (ok)
            then
                count = count + 1
                local u, v = (i + 0.5) / n - 0.5, (j + 0.5) / n - 0.5
                reach = math.max(reach, math.sqrt(u * u + v * v) + 0.5 / n)
            end
        end
    end
    shapes[kind] = { n = n, inside = inside, count = count, reach = reach }
    return shapes[kind]
end

local function grid_new (shape)
    local g = { n = shape.n, cells = {}, valid = shape.count, covered = 0 }
    for k, ok in pairs(shape.inside) do g.cells[k] = ok and 0 or false end
    return g
end

-- Marks the cells within reach of (u, v), returns how many were new
local function grid_mark (g, u, v, reach)
    local new = 0
    local n = g.n
    local i0, i1 = math.floor((u - reach) * n), math.floor((u + reach) * n)
    local j0, j1 = math.floor((v - reach) * n), math.floor((v + reach) * n)
    for j = math.max(j0, 0), math.min(j1, n - 1) do
        for i = math.max(i0, 0), math.min(i1, n - 1) do
            local c = g.cells[j * n + i]
            if (c == 0)
            then
                local cu, cv = (i + 0.5) / n - u, (j + 0.5) / n - v
                if (cu * cu + cv * cv <= reach * reach)
                then
                    g.cells[j * n + i] = 1
                    g.covered = g.covered + 1
                    new = new + 1
                end
            end
        end
    end
    return new
end

-- Its grids, once the art's shape is known
local function ensure_grids (d)
    if (d.grids ~= nil) then return true end
    local shape = shape_of(d.kind)
    if (shape == nil) then return false end
    d.shape = shape
    d.grids = { clean = grid_new(shape), wet = grid_new(shape), dry = grid_new(shape) }
    d.radius_uv = shape.reach
    return true
end

local function new_painter (target, brush, radius, spacing, mask)
    local p = Painter.new(target, brush, C.texture_size, vec3.new(1, 1, 1), 1, 1)
    p.hidden_alpha = 0
    p.ink_opacity = 0
    p.radius = radius
    p:setSpacing(radius * spacing)
    p:setMask(mask)
    return p
end

-- New dirty dish of a kind (see config.dish_types), added to the scene
function dsh_dish_new (kind)
    next_id = next_id + 1
    local T = C.dish_types[kind]
    local d = {
        id = next_id,
        kind = kind,
        state = "dirty",    -- dirty -> scrubbed -> rinsed -> dried -> put away
        foam = {},          -- foam particles on it (see foam.lua)
        layers = {},
        x = 0, y = 0, z = 0,
        size = T.size or C.dish_size,
        dirt = dsh_dirt_variant(next_id),
        radius_uv = 0.5,    -- how far its shape reaches from the center (uv), once known
    }
    local art = dsh_tex.dish_art(kind)
    d.base = dsh_add(GL.Plane.new(art))
    -- Dirt: the decal, shown, the sponge erasing it
    local W, R = C.wash, C.rinse
    local dirt = new_painter(dsh_tex.dirt(d.dirt), dsh_tex.brush("scrub"), W.brush_radius, W.brush_spacing, art)
    dirt.revealed = true
    -- Wet film: revealed by the water, erased by the towel (its brush)
    local wet = new_painter(dsh_tex.wet_film(), dsh_tex.brush("spray"), R.brush_radius, R.brush_spacing, art)
    wet:setEraseBrush(dsh_tex.brush("towel"))
    for name, p in pairs({ dirt = dirt, wet = wet }) do
        d.layers[name] = { painter = p, plane = dsh_add(GL.Plane.new(p.texture)) }
    end
    ensure_grids(d)
    dsh_dish_place(d, 0, 0, 0)
    return d
end

function dsh_dish_free (d)
    dsh_foam_clear(d)
    dsh_remove(d.base)
    for _, l in pairs(d.layers) do dsh_remove(l.plane) end
    d.layers = {}
end

-- Center of the dish in the world (the layers above it, toward the camera)
function dsh_dish_place (d, x, y, z)
    d.x, d.y, d.z = x, y, z or 0
    local size = d.size
    local alpha = d.hidden and 0 or 1
    d.base.translation = vec3.new(x, y, d.z)
    d.base.scaling = vec3.new(size, size, 1)
    d.base.alpha = alpha
    for k, name in ipairs(layer_order) do
        local l = d.layers[name]
        if (l ~= nil)
        then
            l.plane.translation = vec3.new(x, y, d.z + k * 0.5)
            l.plane.scaling = vec3.new(size, size, 1)
            l.plane.alpha = l.cleared and 0 or alpha
        end
    end
    dsh_foam_place(d)
end

-- Hides / shows the dish (waiting in a pile between two split screen
-- panels, see flow.lua & hud.lua)
function dsh_dish_set_hidden (d, hidden)
    d.hidden = hidden
    dsh_dish_place(d, d.x, d.y, d.z)
end

-- Height of the foam particles above the dish (over its layers)
function dsh_dish_top (d)
    return d.z + (#layer_order + 1) * 0.5
end

-- World point (on the dish's plane) to the dish's uv, and back
function dsh_dish_uv (d, wx, wy)
    return (wx - d.x) / d.size + 0.5, 0.5 - (wy - d.y) / d.size
end
function dsh_dish_world (d, u, v)
    return d.x + (u - 0.5) * d.size, d.y + (0.5 - v) * d.size, d.z
end

-- Inside the dish's shape (false while its art loads)
function dsh_dish_inside (d, u, v)
    if (not ensure_grids(d)) then return false end
    local n = d.shape.n
    local i, j = math.floor(u * n), math.floor(v * n)
    if (i < 0 or j < 0 or i >= n or j >= n) then return false end
    return d.shape.inside[j * n + i] == true
end

-- Paints a step ("clean", "wet", "dry") from uv a to b (a nil: a single
-- stamp at b). Returns how many of its cells this newly covered.
function dsh_dish_paint (d, step, au, av, bu, bv)
    local st = steps[step]
    local l = d.layers[st.layer]
    if (l == nil or not ensure_grids(d)) then return 0 end
    local K = st.cfg()
    local base = steps[layer_base[st.layer]].cfg()
    local p = l.painter
    -- (the pen: erasing or not, its size from the layer's radius)
    p.stamp_erase = st.erase
    p.stamp_scale = K.brush_radius / base.brush_radius
    p:setSpacing(K.brush_radius * K.brush_spacing)
    local g = d.grids[step]
    local reach = K.reach
    if (au == nil)
    then
        p:pushPoint(vec2.new(bu, bv), vec2.new(1, 0))
        return grid_mark(g, bu, bv, reach)
    end
    p:pushSegment(vec2.new(au, av), vec2.new(bu, bv))
    -- The grid: marked every half cell along the segment
    local du, dv = bu - au, bv - av
    local len = math.sqrt(du * du + dv * dv)
    local count = math.max(1, math.ceil(len * g.n * 2))
    local new = 0
    for s = 1, count do
        local t = s / count
        new = new + grid_mark(g, au + du * t, av + dv * t, reach)
    end
    return new
end

-- A layer gone for good (what the brush missed): "dirt" once scrubbed,
-- "wet" once dried
function dsh_dish_clear (d, layer)
    local l = d.layers[layer]
    if (l == nil) then return end
    -- (nothing revealed & no start: the layer shows nothing)
    l.painter.revealed = false
    l.cleared = true
    -- (the wet film: erased as well, its revealed parts)
    if (layer == "wet") then l.plane.alpha = 0 end
end

-- Share (0-1) of a step's cells covered
function dsh_dish_coverage (d, step)
    if (d.grids == nil or d.grids[step] == nil or d.grids[step].valid == 0) then return 0 end
    local g = d.grids[step]
    return g.covered / g.valid
end

-- A step's grid (the AI looks for the cells left), nil while loading
function dsh_dish_grid (d, step)
    if (not ensure_grids(d)) then return nil end
    return d.grids[step]
end

function dsh_dish_update (d, dt)
    ensure_grids(d)
    for _, l in pairs(d.layers) do l.painter:update(dt) end
    dsh_foam_update(d, dt)
end
