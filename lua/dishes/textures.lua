-- Dishes: textures. The art of resources/assets/ when config.assets names a
-- file, else placeholders drawn here with petanque_tex (SDF shapes, bound in
-- C++, see src/Petanque/PetanqueLua.cpp) until the art exists.
-- Run in the scene's environment (dsh_require).

local C = dishes_config

dsh_tex = {}
local cache = {}

-- Small deterministic random (placeholders look the same every run)
local function rng (seed)
    local s = (seed * 1103515245 + 12345) % 2147483648
    return function (a, b)
        s = (s * 1103515245 + 12345) % 2147483648
        local t = s / 2147483648
        return a + (b - a) * t
    end
end

-- File of resources/assets/, if it exists (folder/name)
local function asset (path)
    if (path == nil) then return nil end
    local folder, name = path:match("^(.*)/([^/]+)$")
    if (folder == nil) then return nil end
    for _, f in ipairs(list_assets(folder)) do
        if (f == name) then return GL.Texture.new(path) end
    end
    print("dishes: " .. path .. " not found, placeholder drawn")
    return nil
end

-- Shapes mirrored left to right (petanque_tex.sdf's lists): a left hand
local function mirror (shapes)
    local out = {}
    for _, s in ipairs(shapes) do
        local m = {}
        for k, v in pairs(s) do m[k] = v end
        for _, k in ipairs({ "x", "x1", "x2", "x3" }) do
            if (m[k] ~= nil) then m[k] = -m[k] end
        end
        table.insert(out, m)
    end
    return out
end

-- Sign of x for a hand: 1 right, -1 left
function dsh_hand_sign (hand)
    return hand == "left" and -1 or 1
end
-- A sprite's point (x right, y down) for this hand
function dsh_tex.point (p, hand)
    return p[1] * dsh_hand_sign(hand), p[2]
end
-- An angle (degrees, 0: right, y up) for this hand
function dsh_hand_angle (angle, hand)
    return hand == "left" and 180 - angle or angle
end

-- Art of a hand: assets[name] (right) or assets[name .. "_left"]
local function hand_asset (name, hand)
    if (hand == "left")
    then
        local tex = asset(C.assets[name .. "_left"])
        if (tex == nil and C.assets[name] ~= nil)
        then
            print("dishes: " .. name .. "_left missing in config.assets, placeholder drawn")
        end
        return tex
    end
    return asset(C.assets[name])
end

local function cached (key, make)
    if (cache[key] == nil) then cache[key] = make() end
    return cache[key]
end

function dsh_color_texture (rgb, alpha)
    local tex = GL.Texture.new()
    tex:setColor(RGBA.new((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff, alpha or 255))
    return tex
end

-- Looks of each dish kind: { rim, well, decor } colors
local looks = {
    plate = { rim = 0xf6f2ea, edge = 0xd8d1c3, well = 0xefe9de, decor = 0x5f86c4 },
    bowl  = { rim = 0xc9714a, edge = 0xa8583a, well = 0xf1e4cf, decor = 0xf1e4cf },
    glass = { rim = 0xdff1f8, edge = 0xa9d0e0, well = 0xcfe8f2, decor = 0xffffff },
}

-- Shapes of a clean dish (petanque_tex.sdf: -1..1, y down)
local function dish_shapes (kind)
    local r = C.dish_types[kind].radius
    local k = looks[kind]
    local s = {}
    if (kind == "glass")
    then
        -- Seen from above: a rim ring, the bottom inside, a glint
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r, color = k.well, alpha = 0.85 })
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r - 0.03, inner = 0.03, color = k.edge })
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r * 0.62, inner = 0.015, color = k.edge, alpha = 0.7 })
        table.insert(s, { shape = "segment", x1 = -r * 0.45, y1 = -r * 0.5, x2 = -r * 0.15, y2 = -r * 0.72,
            r = 0.035, color = k.decor, alpha = 0.9 })
    else
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r, color = k.rim })
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r - 0.025, inner = 0.012, color = k.edge })
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r * 0.66, color = k.edge })
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r * 0.64, color = k.well })
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r * 0.82, inner = 0.018, color = k.decor })
        if (kind == "bowl")
        then
            -- Deeper: darker toward the bottom
            table.insert(s, { shape = "circle", x = 0, y = 0, r = r * 0.42, color = 0xe2d2b8 })
        end
    end
    return s
end

-- Dish texture: clean, or dirty (stains & crumbs over it, seed: their layout)
function dsh_tex.dish (kind, dirty, seed)
    local key = string.format("dish:%s:%s:%d", kind, tostring(dirty), dirty and seed or 0)
    return cached(key, function ()
        local art = (C.assets.dish[kind] or {})[dirty and "dirty" or "clean"]
        local tex = asset(art)
        if (tex ~= nil) then return tex end
        local s = dish_shapes(kind)
        if (dirty)
        then
            local T = C.dish_types[kind]
            local rand = rng(seed)
            local stains = { 0x8a5a2b, 0xb5651d, 0x6b4a2f, 0xc98b3a, 0x7a3b22 }
            for i = 1, T.stains do
                local a = rand(0, 2 * math.pi)
                local d = rand(0, T.radius * 0.7)
                local x, y = math.cos(a) * d, math.sin(a) * d
                local color = stains[math.floor(rand(1, #stains + 0.999))]
                if (rand(0, 1) < 0.35)
                then
                    -- Smear
                    local b = rand(0, 2 * math.pi)
                    local l = rand(0.1, 0.25)
                    table.insert(s, { shape = "segment", x1 = x, y1 = y, x2 = x + math.cos(b) * l,
                        y2 = y + math.sin(b) * l, r = rand(0.03, 0.07), color = color, alpha = rand(0.5, 0.8) })
                else
                    table.insert(s, { shape = "circle", x = x, y = y, r = rand(0.04, 0.14) * T.radius,
                        color = color, alpha = rand(0.55, 0.85) })
                end
            end
            -- Crumbs
            for i = 1, T.stains * 2 do
                local a = rand(0, 2 * math.pi)
                local d = rand(0, T.radius * 0.8)
                table.insert(s, { shape = "circle", x = math.cos(a) * d, y = math.sin(a) * d,
                    r = rand(0.012, 0.025), color = 0x5a3a1e, alpha = 0.9 })
            end
        end
        return petanque_tex.sdf(C.texture_size, s)
    end)
end

-- Blob of foam (a particle, see foam.lua): a cluster of bubbles, white
-- with blue-grey outlines & glints. Variants 1..config.foam.variants.
function dsh_tex.foam_blob (variant)
    return cached("foam_blob:" .. variant, function ()
        local tex = asset((C.assets.foam_blobs or {})[variant])
        if (tex ~= nil) then return tex end
        local rand = rng(100 + variant * 17)
        local bubbles = {}
        -- A big one in the middle, smaller ones around it
        table.insert(bubbles, { x = 0, y = 0, r = rand(0.38, 0.46) })
        for i = 1, 9 do
            local a = rand(0, 2 * math.pi)
            local d = rand(0.3, 0.6)
            table.insert(bubbles, { x = math.cos(a) * d, y = math.sin(a) * d, r = rand(0.14, 0.3) })
        end
        local s = {}
        -- Outlines first (a bit larger), then the fills, then the glints:
        -- the cluster reads as one blob with bubbles' edges inside
        for _, b in ipairs(bubbles) do
            table.insert(s, { shape = "circle", x = b.x, y = b.y, r = b.r + 0.035, color = 0xb7c9dc })
        end
        for _, b in ipairs(bubbles) do
            table.insert(s, { shape = "circle", x = b.x, y = b.y, r = b.r, color = 0xf7fafd })
        end
        for _, b in ipairs(bubbles) do
            table.insert(s, { shape = "circle", x = b.x, y = b.y, r = b.r * 0.86, inner = 0.012,
                color = 0xd5e1ee, alpha = 0.8 })
            table.insert(s, { shape = "circle", x = b.x - b.r * 0.35, y = b.y - b.r * 0.38,
                r = b.r * 0.2, color = 0xffffff })
        end
        return petanque_tex.sdf(128, s)
    end)
end

-- Hand holding a sponge, seen from above, the sponge at the center (the
-- cursor). The arm is a limb (see dsh_limb_new) from SPONGE_WRIST (texture's
-- -1..1, y down), toward the bottom right; mirrored for a left hand.
dsh_tex.SPONGE_WRIST = { 0.38, 0.42 }
function dsh_tex.hand_sponge (hand)
    hand = hand or "right"
    return cached("hand_sponge:" .. hand, function ()
        local tex = hand_asset("hand_sponge", hand)
        if (tex ~= nil) then return tex end
        local skin, skin_dark = 0xf1c3a0, 0xd9a27f
        local wx, wy = dsh_tex.SPONGE_WRIST[1], dsh_tex.SPONGE_WRIST[2]
        local s = {
            -- Sponge: green scrubbing side under, yellow on top
            { shape = "box", x = 0.0, y = 0.04, hw = 0.5, hh = 0.3, radius = 0.08, color = 0x3f9a4a },
            { shape = "box", x = 0.0, y = -0.02, hw = 0.47, hh = 0.27, radius = 0.1, color = 0xf2c94c },
            { shape = "circle", x = -0.25, y = -0.1, r = 0.04, color = 0xd9ad35 },
            { shape = "circle", x = 0.18, y = 0.08, r = 0.05, color = 0xd9ad35 },
            { shape = "circle", x = -0.05, y = 0.12, r = 0.03, color = 0xd9ad35 },
            -- Hand gripping it: wrist, palm, fingers over the sponge, thumb
            { shape = "segment", x1 = 0.18, y1 = 0.12, x2 = wx, y2 = wy, r = 0.2, color = skin },
            { shape = "circle", x = 0.18, y = 0.12, r = 0.24, color = skin },
            { shape = "segment", x1 = 0.05, y1 = 0.02, x2 = -0.32, y2 = -0.2, r = 0.075, color = skin },
            { shape = "segment", x1 = 0.12, y1 = -0.04, x2 = -0.2, y2 = -0.34, r = 0.075, color = skin },
            { shape = "segment", x1 = 0.2, y1 = -0.06, x2 = -0.02, y2 = -0.4, r = 0.07, color = skin },
            { shape = "segment", x1 = 0.28, y1 = -0.04, x2 = 0.16, y2 = -0.34, r = 0.06, color = skin },
            { shape = "segment", x1 = 0.36, y1 = 0.12, x2 = 0.5, y2 = -0.12, r = 0.07, color = skin_dark },
            { shape = "segment", x1 = 0.36, y1 = 0.12, x2 = 0.48, y2 = -0.1, r = 0.06, color = skin },
        }
        return petanque_tex.sdf(256, hand == "left" and mirror(s) or s)
    end)
end

-- Background pieces
function dsh_tex.wall ()
    return cached("wall", function ()
        return petanque_tex.gradient(4, 128, C.colors.wall_top, C.colors.wall_bottom)
    end)
end
function dsh_tex.sink ()
    return cached("sink", function ()
        local art = asset((C.assets.misc or {}).sink)
        if (art ~= nil) then return art end
        return petanque_tex.sdf(256, {
            { shape = "box", x = 0, y = 0, hw = 0.98, hh = 0.98, radius = 0.18, color = C.colors.sink },
            { shape = "box", x = 0, y = 0.02, hw = 0.86, hh = 0.84, radius = 0.14, color = C.colors.sink_inner },
            { shape = "box", x = 0, y = 0.06, hw = 0.84, hh = 0.78, radius = 0.12, color = C.colors.water, alpha = 0.55 },
            { shape = "circle", x = 0.62, y = 0.62, r = 0.07, color = 0x5d6b73 },
        })
    end)
end

-- Rinse station's tub: a drying rack's grid over the water
function dsh_tex.rinse_tub ()
    return cached("rinse_tub", function ()
        local art = asset((C.assets.misc or {}).rinse_tub)
        if (art ~= nil) then return art end
        local s = {
            { shape = "box", x = 0, y = 0, hw = 0.98, hh = 0.98, radius = 0.18, color = C.colors.sink },
            { shape = "box", x = 0, y = 0.02, hw = 0.86, hh = 0.84, radius = 0.14, color = C.colors.sink_inner },
            { shape = "box", x = 0, y = 0.06, hw = 0.84, hh = 0.78, radius = 0.12, color = C.colors.water, alpha = 0.35 },
        }
        for i = -3, 3 do
            table.insert(s, { shape = "segment", x1 = i * 0.22, y1 = -0.7, x2 = i * 0.22, y2 = 0.78,
                r = 0.018, color = 0xc4ccd1 })
        end
        return petanque_tex.sdf(256, s)
    end)
end

-- Wet dish (revealed where the water hits, see dish.lua's wet layer): the
-- clean dish, a cool water film, beads of water & glints
function dsh_tex.wet (kind)
    return cached("wet:" .. kind, function ()
        local tex = asset((C.assets.dish[kind] or {}).wet)
        if (tex ~= nil) then return tex end
        local r = C.dish_types[kind].radius
        local s = dish_shapes(kind)
        table.insert(s, { shape = "circle", x = 0, y = 0, r = r, color = 0x9fd3ea, alpha = 0.22 })
        local rand = rng(300 + #kind)
        for i = 1, 26 do
            local a = rand(0, 2 * math.pi)
            local d = math.sqrt(rand(0, 1)) * (r - 0.06)
            local br = rand(0.012, 0.03)
            local x, y = math.cos(a) * d, math.sin(a) * d
            table.insert(s, { shape = "circle", x = x, y = y, r = br, color = 0x7fb8d4, alpha = 0.6 })
            table.insert(s, { shape = "circle", x = x - br * 0.3, y = y - br * 0.3, r = br * 0.4, color = 0xffffff })
        end
        -- Glints along the rim
        table.insert(s, { shape = "segment", x1 = -r * 0.62, y1 = -r * 0.55, x2 = -r * 0.25, y2 = -r * 0.8,
            r = 0.025, color = 0xffffff, alpha = 0.85 })
        table.insert(s, { shape = "segment", x1 = r * 0.5, y1 = r * 0.6, x2 = r * 0.7, y2 = r * 0.35,
            r = 0.018, color = 0xffffff, alpha = 0.7 })
        return petanque_tex.sdf(C.texture_size, s)
    end)
end

-- Hand holding a spray gun, seen from above. Texture's -1..1, y down: the
-- nozzle's tip at HOSE_TIP (the stream starts there), the arm a limb from
-- HOSE_WRIST, the hose one from HOSE_GRIP (see dsh_limb_new), both toward
-- the bottom right; mirrored for a left hand.
dsh_tex.HOSE_TIP = { -0.86, -0.08 }
dsh_tex.HOSE_WRIST = { 0.42, 0.12 }
dsh_tex.HOSE_GRIP = { 0.3, 0.62 }
function dsh_tex.hose (hand)
    hand = hand or "right"
    return cached("hose:" .. hand, function ()
        local tex = hand_asset("hose", hand)
        if (tex ~= nil) then return tex end
        local skin = 0xf1c3a0
        local tx, ty = dsh_tex.HOSE_TIP[1], dsh_tex.HOSE_TIP[2]
        local gx, gy = dsh_tex.HOSE_GRIP[1], dsh_tex.HOSE_GRIP[2]
        local wx, wy = dsh_tex.HOSE_WRIST[1], dsh_tex.HOSE_WRIST[2]
        local s = {
            -- Hose's end on the grip
            { shape = "segment", x1 = 0.22, y1 = 0.44, x2 = gx, y2 = gy, r = 0.065, color = 0x3c9a4e },
            -- Gun: barrel to the nozzle & its head, grip
            { shape = "segment", x1 = tx + 0.12, y1 = ty + 0.01, x2 = 0.12, y2 = 0.04, r = 0.07, color = 0x8a9399 },
            { shape = "segment", x1 = tx + 0.03, y1 = ty, x2 = tx + 0.16, y2 = ty + 0.01, r = 0.1, color = 0xd4a24c },
            { shape = "circle", x = tx, y = ty, r = 0.05, color = 0x6e5524 },
            { shape = "segment", x1 = 0.12, y1 = 0.04, x2 = 0.22, y2 = 0.44, r = 0.095, color = 0x2f6b3a },
            -- Hand around it, the wrist
            { shape = "segment", x1 = 0.2, y1 = 0.12, x2 = wx, y2 = wy, r = 0.15, color = skin },
            { shape = "circle", x = 0.2, y = 0.14, r = 0.17, color = skin },
            { shape = "segment", x1 = 0.08, y1 = 0.2, x2 = -0.02, y2 = 0.34, r = 0.055, color = skin },
            { shape = "segment", x1 = 0.16, y1 = 0.26, x2 = 0.08, y2 = 0.42, r = 0.055, color = skin },
            { shape = "segment", x1 = 0.24, y1 = 0.28, x2 = 0.2, y2 = 0.44, r = 0.05, color = skin },
        }
        return petanque_tex.sdf(256, hand == "left" and mirror(s) or s)
    end)
end

-- Glint of a wet dish (the piles between the split screen panels): a soft
-- white streak
function dsh_tex.glint ()
    return cached("glint", function ()
        local art = asset((C.assets.misc or {}).glint)
        if (art ~= nil) then return art end
        return petanque_tex.sdf(64, {
            { shape = "segment", x1 = -0.7, y1 = 0.25, x2 = 0.7, y2 = -0.25, r = 0.16, color = 0xffffff, alpha = 0.35 },
            { shape = "segment", x1 = -0.6, y1 = 0.2, x2 = 0.6, y2 = -0.2, r = 0.07, color = 0xffffff, alpha = 0.9 },
        })
    end)
end

-- Water: a droplet, a splash ring
function dsh_tex.drop ()
    return cached("drop", function ()
        local art = asset((C.assets.misc or {}).drop)
        if (art ~= nil) then return art end
        return petanque_tex.sdf(32, {
            { shape = "circle", x = 0, y = 0, r = 0.9, color = 0x7cc3e3, alpha = 0.85 },
            { shape = "circle", x = -0.3, y = -0.3, r = 0.3, color = 0xffffff },
        })
    end)
end
function dsh_tex.splash_ring ()
    return cached("splash_ring", function ()
        local art = asset((C.assets.misc or {}).splash_ring)
        if (art ~= nil) then return art end
        return petanque_tex.sdf(128, {
            { shape = "circle", x = 0, y = 0, r = 0.92, inner = 0.06, color = 0xd6f1fb, alpha = 0.9 },
        })
    end)
end

-- Hand holding a towel, seen from above, the towel's middle at the center
-- (the cursor). The arm is a limb from TOWEL_WRIST, mirrored for a left hand.
dsh_tex.TOWEL_WRIST = { 0.4, 0.46 }
function dsh_tex.hand_towel (hand)
    hand = hand or "right"
    return cached("hand_towel:" .. hand, function ()
        local tex = hand_asset("hand_towel", hand)
        if (tex ~= nil) then return tex end
        local skin = C.colors.skin
        local wx, wy = dsh_tex.TOWEL_WRIST[1], dsh_tex.TOWEL_WRIST[2]
        local s = {
            -- Towel: crumpled under the hand, stripes, a corner hanging
            { shape = "box", x = 0.0, y = 0.0, hw = 0.55, hh = 0.42, radius = 0.18, color = 0xe9eef2 },
            { shape = "triangle", x1 = -0.5, y1 = 0.2, x2 = -0.2, y2 = 0.38, x3 = -0.62, y3 = 0.62,
                radius = 0.04, color = 0xdfe6ec },
            { shape = "segment", x1 = -0.45, y1 = -0.22, x2 = 0.45, y2 = -0.3, r = 0.035, color = 0xd0574b },
            { shape = "segment", x1 = -0.48, y1 = -0.08, x2 = 0.48, y2 = -0.16, r = 0.02, color = 0xd0574b },
            { shape = "segment", x1 = -0.3, y1 = 0.1, x2 = 0.05, y2 = 0.22, r = 0.015, color = 0xc4ced6 },
            -- Hand on it: wrist, palm, fingers flat
            { shape = "segment", x1 = 0.16, y1 = 0.12, x2 = wx, y2 = wy, r = 0.19, color = skin },
            { shape = "circle", x = 0.14, y = 0.1, r = 0.22, color = skin },
            { shape = "segment", x1 = 0.02, y1 = 0.0, x2 = -0.26, y2 = -0.24, r = 0.07, color = skin },
            { shape = "segment", x1 = 0.1, y1 = -0.04, x2 = -0.12, y2 = -0.36, r = 0.07, color = skin },
            { shape = "segment", x1 = 0.18, y1 = -0.06, x2 = 0.04, y2 = -0.38, r = 0.065, color = skin },
            { shape = "segment", x1 = 0.26, y1 = -0.04, x2 = 0.2, y2 = -0.3, r = 0.055, color = skin },
            { shape = "segment", x1 = 0.32, y1 = 0.12, x2 = 0.46, y2 = -0.08, r = 0.06, color = skin },
        }
        return petanque_tex.sdf(256, hand == "left" and mirror(s) or s)
    end)
end

-- Dish cloth spread on the counter (the dry station's wiping spot): white,
-- red checks
function dsh_tex.cloth ()
    return cached("cloth", function ()
        local art = asset((C.assets.misc or {}).cloth)
        if (art ~= nil) then return art end
        local s = { { shape = "box", x = 0, y = 0, hw = 0.98, hh = 0.98, radius = 0.04, color = 0xf7f3ee } }
        for i = -4, 4 do
            table.insert(s, { shape = "box", x = i * 0.22, y = 0, hw = 0.05, hh = 0.98, color = 0xd96a5f, alpha = 0.35 })
            table.insert(s, { shape = "box", x = 0, y = i * 0.22, hw = 0.98, hh = 0.05, color = 0xd96a5f, alpha = 0.35 })
        end
        return petanque_tex.sdf(256, s)
    end)
end

-- Brush stamps of the painters: their dark part (on white) paints. A file
-- (config.assets.brushes[name]), else drawn here:
--   scrub: a round cluster (the sponge's edge, a little uneven)
--   spray: a round splash with scattered drops around it
--   towel: bristles along the stroke (a dry brush: streaks, ragged ends)
function dsh_tex.brush (name)
    return cached("brush:" .. name, function ()
        local tex = asset((C.assets.brushes or {})[name])
        if (tex ~= nil) then return tex end
        local s = { { shape = "box", x = 0, y = 0, hw = 1, hh = 1, color = 0xffffff } }
        if (name == "towel")
        then
            -- (the stamp's height lies along the stroke: the bristles are
            -- vertical, each its own length, a few gaps)
            local rand = rng(31)
            for i = 0, 15 do
                local x = -0.9 + i * 0.12 + rand(-0.03, 0.03)
                if (rand(0, 1) > 0.12)
                then
                    local half = rand(0.5, 0.9)
                    local y0 = rand(-0.1, 0.1)
                    table.insert(s, { shape = "segment", x1 = x, y1 = y0 - half, x2 = x + rand(-0.05, 0.05),
                        y2 = y0 + half, r = rand(0.035, 0.065), color = 0x000000 })
                end
            end
            -- (a stroke reveals each pixel at its strongest stamp: opaque
            -- bristles, else a spot could never get fully dry)
            return petanque_tex.sdf(128, s)
        end
        if (name == "spray")
        then
            local rand = rng(23)
            table.insert(s, { shape = "circle", x = 0, y = 0, r = 0.55, color = 0x000000 })
            for i = 1, 22 do
                local a = rand(0, 2 * math.pi)
                local d = rand(0.5, 0.9)
                table.insert(s, { shape = "circle", x = math.cos(a) * d, y = math.sin(a) * d,
                    r = rand(0.04, 0.12), color = 0x000000 })
            end
            return petanque_tex.sdf(128, s)
        end
        local rand = rng(11)
        table.insert(s, { shape = "circle", x = 0, y = 0, r = 0.62, color = 0x000000 })
        for i = 1, 14 do
            local a = i / 14 * 2 * math.pi + rand(-0.2, 0.2)
            local d = rand(0.55, 0.72)
            table.insert(s, { shape = "circle", x = math.cos(a) * d, y = math.sin(a) * d,
                r = rand(0.12, 0.26), color = 0x000000 })
        end
        return petanque_tex.sdf(128, s)
    end)
end

-- Writes every placeholder as a PNG into resources/assets/dishes/ (the
-- names config.assets & the README expect): examples of the art asked, at
-- its size. flip: upside down (if they come out so). Returns how many.
-- (console: console_set_env("dishes") then dsh_export_assets())
function dsh_export_assets (flip)
    local root = script_path("dishes/config"):gsub("[/\\]lua[/\\]dishes[/\\]config%.lua$", "")
    local dir = root .. "/resources/assets/dishes/"
    local list = {}
    local function add (name, tex) table.insert(list, { name = name, tex = tex }) end
    for _, hand in ipairs({ "right", "left" }) do
        local sfx = hand == "left" and "_left" or ""
        add("hand_sponge" .. sfx, dsh_tex.hand_sponge(hand))
        add("hose" .. sfx, dsh_tex.hose(hand))
        add("hand_towel" .. sfx, dsh_tex.hand_towel(hand))
    end
    for _, kind in ipairs({ "plate", "bowl", "glass" }) do
        add(kind .. "_dirty", dsh_tex.dish(kind, true, 10))
        add(kind .. "_clean", dsh_tex.dish(kind, false))
        add(kind .. "_wet", dsh_tex.wet(kind))
    end
    for i = 1, C.foam.variants do add("foam_" .. i, dsh_tex.foam_blob(i)) end
    for _, b in ipairs({ "scrub", "spray", "towel" }) do add("brush_" .. b, dsh_tex.brush(b)) end
    add("sink", dsh_tex.sink())
    add("rinse_tub", dsh_tex.rinse_tub())
    add("cloth", dsh_tex.cloth())
    add("drop", dsh_tex.drop())
    add("splash_ring", dsh_tex.splash_ring())
    add("glint", dsh_tex.glint())
    local n = 0
    for _, e in ipairs(list) do
        local path = dir .. e.name .. ".png"
        if (texture_save_png(e.tex, path, flip))
        then
            n = n + 1
            print("dishes: exported " .. path)
        else
            print("dishes: could not export " .. path)
        end
    end
    return n
end
