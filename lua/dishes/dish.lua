-- Dishes: a dish. Its planes are stacked toward the camera: the dirty dish,
-- then one painted layer per step (each a Painter, transparent where not
-- painted yet: Painter.hidden_alpha = 0, showing its own texture where
-- painted: ink_opacity = 0):
--   clean (wash):  the clean dish where the sponge scrubbed, the dirt gone
--   wet   (rinse): the clean dish, wet, where the water hit
--   dry   (dry):   the clean dish, dry, where the towel wiped
-- then the foam particles the sponge left on it (see foam.lua; the hose
-- washes them away).
-- Each layer also has a coverage grid: cells inside the dish's silhouette,
-- marked by the same strokes as its painter (no reading back from the GPU).
-- Strokes are given in the dish's uv (0-1, v = 0 at the top, as Painter).
-- Run in the scene's environment (dsh_require).

local C = dishes_config

-- Layer settings: the painter's target texture & strokes
local layer_defs = {
    clean = function (d)
        local W = C.wash
        return { target = dsh_tex.dish(d.kind, false), brush = dsh_tex.brush("scrub"), color = W.color,
            ink = W.ink, radius = W.brush_radius, spacing = W.brush_spacing, reach = W.reach }
    end,
    wet = function (d)
        local R = C.rinse
        return { target = dsh_tex.wet(d.kind), brush = dsh_tex.brush("spray"), color = { 1, 1, 1 },
            ink = 0, radius = R.brush_radius, spacing = R.brush_spacing, reach = R.reach }
    end,
    dry = function (d)
        local D = C.dry
        return { target = dsh_tex.dish(d.kind, false), brush = dsh_tex.brush("towel"), color = { 1, 1, 1 },
            ink = 0, radius = D.brush_radius, spacing = D.brush_spacing, reach = D.reach }
    end,
}
-- Order toward the camera (z offset of each layer above the dish)
local layer_order = { "clean", "wet", "dry" }

local next_id = 0

-- Is the cell's center inside the silhouette (uv radius r around the center)
local function grid_new (r)
    local n = C.coverage.cells
    local g = { n = n, cells = {}, valid = 0, covered = 0 }
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local u, v = (i + 0.5) / n - 0.5, (j + 0.5) / n - 0.5
            local inside = u * u + v * v <= r * r
            g.cells[j * n + i] = inside and 0 or false
            if (inside) then g.valid = g.valid + 1 end
        end
    end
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
        radius_uv = T.radius / 2,   -- silhouette's radius in uv
    }
    d.base = dsh_add(GL.Plane.new(dsh_tex.dish(kind, true, next_id * 7 + 3)))
    for _, name in ipairs(layer_order) do
        local def = layer_defs[name](d)
        local p = Painter.new(def.target, def.brush, C.texture_size,
            vec3.new(def.color[1], def.color[2], def.color[3]), 1, 1)
        -- Transparent where not painted, the layer's own texture where
        -- painted (an older executable: night tinted, inked)
        local ok = pcall(function ()
            p.hidden_alpha = 0
            p.ink_opacity = def.ink or 1
        end)
        if (not ok and not dsh_warned_painter)
        then
            dsh_warned_painter = true
            print("dishes: Painter.hidden_alpha / ink_opacity missing, rebuild Summergasm")
        end
        p.radius = def.radius
        p:setSpacing(def.radius * def.spacing)
        local plane = dsh_add(GL.Plane.new(p.texture))
        d.layers[name] = { painter = p, plane = plane, def = def,
            -- (a margin inside the rim: the brush's edge is soft)
            grid = grid_new(d.radius_uv - 0.5 / C.coverage.cells) }
    end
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
    local size = C.dish_size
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
            l.plane.alpha = alpha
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
    local size = C.dish_size
    return (wx - d.x) / size + 0.5, 0.5 - (wy - d.y) / size
end
function dsh_dish_world (d, u, v)
    local size = C.dish_size
    return d.x + (u - 0.5) * size, d.y + (0.5 - v) * size, d.z
end

-- Inside the dish's silhouette
function dsh_dish_inside (d, u, v)
    local du, dv = u - 0.5, v - 0.5
    return du * du + dv * dv <= d.radius_uv * d.radius_uv
end

-- Paints a layer from uv a to b (a nil: a single stamp at b). Returns how
-- many of its cells this newly covered.
function dsh_dish_paint (d, name, au, av, bu, bv)
    local l = d.layers[name]
    if (l == nil) then return 0 end
    local reach = l.def.reach
    if (au == nil)
    then
        l.painter:pushPoint(vec2.new(bu, bv), vec2.new(1, 0))
        return grid_mark(l.grid, bu, bv, reach)
    end
    l.painter:pushSegment(vec2.new(au, av), vec2.new(bu, bv))
    -- The grid: marked every half cell along the segment
    local du, dv = bu - au, bv - av
    local len = math.sqrt(du * du + dv * dv)
    local steps = math.max(1, math.ceil(len * l.grid.n * 2))
    local new = 0
    for s = 1, steps do
        local t = s / steps
        new = new + grid_mark(l.grid, au + du * t, av + dv * t, reach)
    end
    return new
end

-- Share (0-1) of the layer's cells covered
function dsh_dish_coverage (d, name)
    local l = d.layers[name]
    if (l == nil or l.grid.valid == 0) then return 0 end
    return l.grid.covered / l.grid.valid
end

function dsh_dish_update (d, dt)
    for _, l in pairs(d.layers) do l.painter:update(dt) end
    dsh_foam_update(d, dt)
end
