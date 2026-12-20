-- Pétanque: the throwing circle's spot. Each mène it's drawn somewhere new
-- (config.circle_range around its home spot), the ground under it scuffed
-- by the players' feet (config.circle_scuff, TerrainMap:setScuff: a patch
-- with no clear outline, in the ground's texture only), the old patch gone,
-- & no grass blades in it (config.circle_grass_clear, GrassField:setBareSpot). Everything aiming
-- from the circle reads C.circle_x & C.circle_y: this moves them. Run in the
-- scene's environment (ptq_require).

local C = petanque_config

-- Home spot (config's circle_x & circle_y): free play, & the range's center
C.circle_home = C.circle_home or { x = C.circle_x, y = C.circle_y }

-- Scuff texture (config.circle_scuff.texture), loaded once
local has_scuff = (function ()
    local ok, f = pcall(function () return terrain.setScuff end)
    return ok and f ~= nil
end)()
if (not has_scuff) then print("petanque: TerrainMap:setScuff missing (rebuild Summergasm): no scuff under the circle") end
do
    local K = C.circle_scuff or {}
    if (has_scuff and K.texture ~= nil) then terrain:setScuffTexture(GL.Texture.new(K.texture), K.tile or 0) end
end

-- How far the circle's marks reach from its center (the ring, its scuff)
local function reach ()
    local K = C.circle_scuff or {}
    local r = 0.25
    if (has_scuff and K.enabled) then r = math.max(r, (K.radius or 0.42) * (1 + (K.fray or 0.35))) end
    return r
end

-- The circle at (x, y) (court meters, kept on the court), its scuff there
-- (seed: its shape, random if nil). Returns the spot.
function ptq_circle_place (x, y, seed)
    local R = C.circle_range or {}
    local m = (R.margin or 0.1) + reach()
    x = ptq_clamp(x, m, L / 2 - m)
    y = ptq_clamp(y, -W / 2 + m, W / 2 - m)
    C.circle_x, C.circle_y = x, y
    if (surface ~= nil) then surface.relief_origin = vec2.new(x, y) end
    -- No grass in the circle
    if (grass ~= nil and grass.setBareSpot ~= nil) then grass:setBareSpot(x, y, C.circle_grass_clear or 0.32) end
    local K = C.circle_scuff or {}
    if (has_scuff)
    then
        if (K.enabled)
        then
            local spread = math.rad(K.angle_spread or 25)
            terrain:setScuff({
                x = x, y = y,
                radius = K.radius, fray = K.fray, feather = K.feather, strength = K.strength,
                patchiness = K.patchiness, scratches = K.scratches, scratch_scale = K.scratch_scale,
                core_radius = K.core_radius,
                angle = (math.random() * 2 - 1) * spread,
                color_a = K.color_a, color_b = K.color_b,
                seed = seed or math.random(1, 1000000),
            })
        else
            terrain:clearScuff()
        end
    end
    return x, y
end

-- A new spot for a new mène: at random within circle_range of home
function ptq_circle_new_mene ()
    local R = C.circle_range or {}
    local h = C.circle_home
    return ptq_circle_place(h.x + (math.random() * 2 - 1) * (R.x or 0), h.y + (math.random() * 2 - 1) * (R.y or 0))
end

-- Back home (free play, a new match before its first mène)
function ptq_circle_home ()
    return ptq_circle_place(C.circle_home.x, C.circle_home.y, 1)
end
