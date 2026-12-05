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

-- Applies a preset to the terrain: heights flattened, seed: its noise patches
function ptq_apply_preset (name, seed)
    local preset, index = ptq_find_preset(name)
    if (preset == nil) then
        print("petanque: unknown terrain preset " .. tostring(name))
        return nil
    end
    seed = seed or 1
    local Lx, Wy = terrain.size_x, terrain.size_y
    for _, op in ipairs(preset.ops) do
        local kind, mat = op[1], TerrainMap[op[2]]
        if (mat == nil) then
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
    terrain:resetHeight()
    return preset, index
end
