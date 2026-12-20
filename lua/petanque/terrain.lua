-- Pétanque: terrain presets (petanque_config.terrain_presets) applied to the
-- scene's TerrainMap. Run in the scene's environment (ptq_require).

-- Preset by name (or index), nil if none
function ptq_find_preset (name)
    local presets = petanque_config.terrain_presets
    if (type(name) == "number") then return presets[name], name end
    for i, p in ipairs(presets) do
        if (p.name == name) then return p, i end
    end
    return nil
end

-- Images of the "image" op, by path (loaded once)
local images = {}
-- A preset waiting for an image to load: its ops left (see ptq_terrain_pending)
local pending = nil

-- Relief (elevation ops), skipped by an executable older than TerrainMap:addElevationNoise
local has_relief = (function ()
    local ok, f = pcall(function () return terrain.addElevationNoise end)
    return ok and f ~= nil
end)()
if (not has_relief) then print("petanque: TerrainMap:addElevationNoise missing (rebuild Summergasm): flat terrain") end
local relief_ops = { elevation = true, tilt = true, flatten = true, elevation_image = true }

-- Runs ops from index first; stops (returns false) at an image still loading
local function run_ops (ops, first, seed)
    local Lx, Wy = terrain.size_x, terrain.size_y
    for i = first, #ops do
        local op = ops[i]
        local kind, mat = op[1], TerrainMap[op[2]]
        if (relief_ops[kind] and not has_relief) then
            -- (flat)
        elseif (kind == "elevation") then
            -- Own seed per op (the preset's seed + its index)
            terrain:addElevationNoise(op[2], op[3], (op[6] or seed) * 7919 + i, op[4] or 4, op[5] or 0.45)
        elseif (kind == "tilt") then
            terrain:addElevationTilt(op[2] or 0, op[3] or 0)
        elseif (kind == "flatten") then
            terrain:flattenElevation(op[2] * Lx, op[3] * Wy, op[4] or 0.5, op[5] or 0.5)
        elseif (kind == "elevation_image") then
            local path = op[2]
            images[path] = images[path] or GL.Texture.new(path)
            if (not terrain:addElevationImage(images[path], op[3] or 0.03)) then
                pending = { ops = ops, index = i, seed = seed }
                return false
            end
        elseif (kind == "image") then
            local path = op[2]
            images[path] = images[path] or GL.Texture.new(path)
            local colors = {}
            for name, rgb in pairs(petanque_config.terrain_image_colors or {}) do
                if (TerrainMap[name] ~= nil) then colors[TerrainMap[name]] = rgb end
            end
            if (not terrain:paintImage(images[path], colors, op[3] or 1)) then
                pending = { ops = ops, index = i, seed = seed }
                return false
            end
        elseif (mat == nil) then
            print("petanque: unknown material " .. tostring(op[2]))
        elseif (kind == "fill") then
            terrain:fill(mat)
        elseif (kind == "rect") then
            terrain:paintRect(mat, op[3] * Lx, op[4] * Wy, op[5] * Lx, op[6] * Wy, op[7] or 1, op[8] or 0.2)
        elseif (kind == "circle") then
            terrain:paintCircle(mat, op[3] * Lx, op[4] * Wy, op[5], op[6] or 1, op[7] or 0.3)
        elseif (kind == "noise") then
            terrain:paintNoise(mat, op[3], op[4], seed)
        end
    end
    pending = nil
    terrain:resetHeight()
    return true
end

-- Applies a preset to the terrain: heights flattened, seed: its noise
-- patches. An image op still loading: the rest is applied once it's loaded
-- (ptq_terrain_pending, each frame)
function ptq_apply_preset (name, seed)
    local preset, index = ptq_find_preset(name)
    if (preset == nil) then
        print("petanque: unknown terrain preset " .. tostring(name))
        return nil
    end
    pending = nil
    -- (an "image" op doesn't fill: the last preset's relief would stay)
    if (has_relief) then terrain:clearElevation() end
    run_ops(preset.ops, 1, seed or 1)
    return preset, index
end

-- Each frame: finishes a preset waiting for its image. true while waiting.
function ptq_terrain_pending ()
    if (pending == nil) then return false end
    local p = pending
    return not run_ops(p.ops, p.index, p.seed)
end
