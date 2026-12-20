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

local function cached (key, make)
    if (cache[key] == nil) then cache[key] = make() end
    return cache[key]
end

function dsh_color_texture (rgb, alpha)
    return cached(string.format("color:%06x:%d", rgb, alpha or 255), function ()
        local tex = GL.Texture.new()
        tex:setColor(RGBA.new((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff, alpha or 255))
        return tex
    end)
end

-- Looks of each dish kind: { rim, well, decor } colors
local looks = {
    plate = { rim = 0xf6f2ea, edge = 0xd8d1c3, well = 0xefe9de, decor = 0x5f86c4 },
    bowl  = { rim = 0xc9714a, edge = 0xa8583a, well = 0xf1e4cf, decor = 0xf1e4cf },
    glass = { rim = 0xdff1f8, edge = 0xa9d0e0, well = 0xcfe8f2, decor = 0xffffff },
}

-- Shapes of a clean dish (petanque_tex.sdf: -1..1, y down)
local function dish_shapes (kind)
    local r = C.dish_types[kind].radius or 0.9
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

-- A dish's art: config.dish_types[kind].art, else a placeholder (kinds
-- with looks above; any other: a plain disc). Any shape, its alpha the
-- silhouette (see-through allowed: a glass).
function dsh_tex.dish_art (kind)
    return cached("art:" .. kind, function ()
        local T = C.dish_types[kind] or {}
        local tex = asset(T.art)
        if (tex ~= nil) then return tex end
        if (looks[kind] == nil)
        then
            return petanque_tex.sdf(C.texture_size, {
                { shape = "circle", x = 0, y = 0, r = T.radius or 0.9, color = 0xeeeeee } })
        end
        return petanque_tex.sdf(C.texture_size, dish_shapes(kind))
    end)
end

-- Dirt decal i (1..dsh_dirt_count()): assets.dirt[i], else a placeholder:
-- stains, smears & crumbs spread over the whole square (clipped to each
-- dish's shape where it's used)
function dsh_dirt_count ()
    local n = #(C.assets.dirt or {})
    return n > 0 and n or C.dirt_variants
end
-- The decal of the dish with this id (dishes take them in turn)
function dsh_dirt_variant (id)
    return (id - 1) % dsh_dirt_count() + 1
end
function dsh_tex.dirt (i)
    return cached("dirt:" .. i, function ()
        local tex = asset((C.assets.dirt or {})[i])
        if (tex ~= nil) then return tex end
        local rand = rng(i * 7 + 3)
        local stains = { 0x8a5a2b, 0xb5651d, 0x6b4a2f, 0xc98b3a, 0x7a3b22 }
        local s = {}
        for k = 1, 16 do
            local x, y = rand(-0.75, 0.75), rand(-0.75, 0.75)
            local color = stains[math.floor(rand(1, #stains + 0.999))]
            if (rand(0, 1) < 0.35)
            then
                -- Smear
                local b = rand(0, 2 * math.pi)
                local l = rand(0.1, 0.25)
                table.insert(s, { shape = "segment", x1 = x, y1 = y, x2 = x + math.cos(b) * l,
                    y2 = y + math.sin(b) * l, r = rand(0.03, 0.07), color = color, alpha = rand(0.5, 0.8) })
            else
                table.insert(s, { shape = "circle", x = x, y = y, r = rand(0.04, 0.13),
                    color = color, alpha = rand(0.55, 0.85) })
            end
        end
        -- Crumbs
        for k = 1, 36 do
            table.insert(s, { shape = "circle", x = rand(-0.85, 0.85), y = rand(-0.85, 0.85),
                r = rand(0.012, 0.025), color = 0x5a3a1e, alpha = 0.9 })
        end
        -- A greasy film over it all, light
        table.insert(s, 1, { shape = "box", x = 0, y = 0, hw = 1, hh = 1, color = 0xb08a50, alpha = 0.12 })
        return petanque_tex.sdf(C.texture_size, s)
    end)
end

-- Wet film: assets.wet, else a placeholder: a cool see-through film, beads
-- of water & glints over the whole square (clipped to the dish)
function dsh_tex.wet_film ()
    return cached("wet_film", function ()
        local tex = asset(C.assets.wet)
        if (tex ~= nil) then return tex end
        local s = { { shape = "box", x = 0, y = 0, hw = 1, hh = 1, color = 0x9fd3ea, alpha = 0.28 } }
        local rand = rng(300)
        for k = 1, 46 do
            local x, y = rand(-0.9, 0.9), rand(-0.9, 0.9)
            local br = rand(0.012, 0.03)
            table.insert(s, { shape = "circle", x = x, y = y, r = br, color = 0x7fb8d4, alpha = 0.7 })
            table.insert(s, { shape = "circle", x = x - br * 0.3, y = y - br * 0.3, r = br * 0.4, color = 0xffffff })
        end
        for k = 1, 8 do
            local x, y = rand(-0.7, 0.7), rand(-0.7, 0.7)
            table.insert(s, { shape = "segment", x1 = x, y1 = y, x2 = x + 0.25, y2 = y - 0.2,
                r = 0.02, color = 0xffffff, alpha = 0.75 })
        end
        return petanque_tex.sdf(C.texture_size, s)
    end)
end

-- A layer's look over a dish, clipped to its shape (the HUD's icons):
-- "dirt" (variant: its decal) or "wet". A Painter showing it all, its
-- texture updated by dsh_tex_update (the art may still be loading).
local overlays = {}
function dsh_tex.overlay (kind, layer, variant)
    return cached(string.format("overlay:%s:%s:%d", kind, layer, variant or 0), function ()
        local target = layer == "dirt" and dsh_tex.dirt(variant or 1) or dsh_tex.wet_film()
        local p = Painter.new(target, dsh_tex.brush("scrub"), C.texture_size, vec3.new(1, 1, 1), 1, 1)
        p.hidden_alpha = 0
        p.ink_opacity = 0
        p.revealed = true
        p:setMask(dsh_tex.dish_art(kind))
        table.insert(overlays, p)
        return p.texture
    end)
end
function dsh_tex_update ()
    for _, p in ipairs(overlays) do p:update(0) end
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
function dsh_tex.hand_sponge ()
    return cached("hand_sponge", function ()
        local tex = asset(C.assets.hand_sponge)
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
        return petanque_tex.sdf(256, s)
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

-- Hand holding a spray gun, seen from above. Texture's -1..1, y down: the
-- nozzle's tip at HOSE_TIP (the stream starts there), the arm a limb from
-- HOSE_WRIST, the hose one from HOSE_GRIP (see dsh_limb_new), both toward
-- the bottom right. A left hand: drawn mirrored.
dsh_tex.HOSE_TIP = { -0.86, -0.08 }
dsh_tex.HOSE_WRIST = { 0.42, 0.12 }
dsh_tex.HOSE_GRIP = { 0.3, 0.62 }
function dsh_tex.hose ()
    return cached("hose", function ()
        local tex = asset(C.assets.hose)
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
        return petanque_tex.sdf(256, s)
    end)
end

-- Chibi of a character (the role bar, see chibi.lua): big head, hair &
-- shirt in its colors (config.characters[i].hair, .shirt). state: "awake"
-- or "sleep" (eyes closed, mouth a little "o"). Art: assets.chibi[i] =
-- { awake =, sleep = }.
function dsh_tex.chibi (i, state)
    return cached("chibi:" .. i .. ":" .. state, function ()
        local tex = asset(((C.assets.chibi or {})[i] or {})[state])
        if (tex ~= nil) then return tex end
        local ch = C.characters[i] or {}
        local hair, shirt, skin = ch.hair or 0x5a3a24, ch.shirt or C.colors.sleeve, C.colors.skin
        local ink = 0x3a2a2a
        local s = {
            -- Body & arms
            { shape = "box", x = 0, y = 0.68, hw = 0.4, hh = 0.3, radius = 0.18, color = shirt },
            { shape = "circle", x = -0.4, y = 0.72, r = 0.1, color = skin },
            { shape = "circle", x = 0.4, y = 0.72, r = 0.1, color = skin },
            -- Hair behind, face, bangs
            { shape = "circle", x = 0, y = -0.2, r = 0.62, color = hair },
            { shape = "circle", x = 0, y = -0.08, r = 0.5, color = skin },
            { shape = "triangle", x1 = -0.55, y1 = -0.45, x2 = 0.1, y2 = -0.62, x3 = -0.3, y3 = -0.12, color = hair },
            { shape = "triangle", x1 = -0.1, y1 = -0.62, x2 = 0.55, y2 = -0.45, x3 = 0.25, y3 = -0.15, color = hair },
            { shape = "triangle", x1 = -0.2, y1 = -0.6, x2 = 0.25, y2 = -0.6, x3 = 0.02, y3 = -0.25, color = hair },
            -- Cheeks
            { shape = "circle", x = -0.3, y = 0.1, r = 0.08, color = 0xf08a8a, alpha = 0.55 },
            { shape = "circle", x = 0.3, y = 0.1, r = 0.08, color = 0xf08a8a, alpha = 0.55 },
        }
        if (state == "sleep")
        then
            -- Closed eyes, a little round mouth
            table.insert(s, { shape = "segment", x1 = -0.3, y1 = 0.0, x2 = -0.1, y2 = 0.02, r = 0.025, color = ink })
            table.insert(s, { shape = "segment", x1 = 0.1, y1 = 0.02, x2 = 0.3, y2 = 0.0, r = 0.025, color = ink })
            table.insert(s, { shape = "circle", x = 0, y = 0.22, r = 0.045, color = ink })
        else
            -- Big eyes with a glint, a smile
            for _, x in ipairs({ -0.2, 0.2 }) do
                table.insert(s, { shape = "circle", x = x, y = 0.0, r = 0.09, color = ink })
                table.insert(s, { shape = "circle", x = x - 0.03, y = -0.03, r = 0.03, color = 0xffffff })
            end
            table.insert(s, { shape = "segment", x1 = -0.07, y1 = 0.2, x2 = 0, y2 = 0.24, r = 0.022, color = ink })
            table.insert(s, { shape = "segment", x1 = 0, y1 = 0.24, x2 = 0.07, y2 = 0.2, r = 0.022, color = ink })
        end
        return petanque_tex.sdf(256, s)
    end)
end

-- Arm of character i (its sleeve's color: its shirt): a long strip, the
-- wrist at the top middle, the forearm, then the sleeve down to the bottom.
-- Drawn from the hand's wrist off the screen, stretched to the station's
-- width (config: the sleeve's width) & config.arm_length. Art:
-- assets.arms[i] (any size, e.g. 128 x 2048: stretched to fit).
function dsh_tex.arm (i)
    return cached("arm:" .. i, function ()
        local tex = asset((C.assets.arms or {})[i])
        if (tex ~= nil) then return tex end
        local ch = C.characters[i] or {}
        local shirt = ch.shirt or C.colors.sleeve
        local skin = C.colors.skin
        -- (square, stretched along the arm: the forearm's share of the
        -- length is C.arm_skin)
        local k = C.arm_skin * 2 - 1
        return petanque_tex.sdf(256, {
            { shape = "box", x = 0, y = (k - 1) / 2, hw = 0.72, hh = (k + 1) / 2 + 0.02, radius = 0.02, color = skin },
            { shape = "box", x = 0, y = (k + 1) / 2 + 0.01, hw = 1, hh = (1 - k) / 2, color = shirt },
            { shape = "box", x = 0, y = k + 0.015, hw = 1, hh = 0.012, color = 0x000000, alpha = 0.18 },
        })
    end)
end

-- The player's marker over its chibi: a triangle pointing down
function dsh_tex.marker ()
    return cached("marker", function ()
        local art = asset((C.assets.misc or {}).marker)
        if (art ~= nil) then return art end
        return petanque_tex.sdf(64, {
            { shape = "triangle", x1 = -0.8, y1 = -0.6, x2 = 0.8, y2 = -0.6, x3 = 0, y3 = 0.7,
                radius = 0.08, color = 0x2b2b33 },
            { shape = "triangle", x1 = -0.6, y1 = -0.48, x2 = 0.6, y2 = -0.48, x3 = 0, y3 = 0.5,
                radius = 0.05, color = 0xf2c94c },
        })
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
-- (the cursor). The arm is a limb from TOWEL_WRIST. A left hand: mirrored.
dsh_tex.TOWEL_WRIST = { 0.4, 0.46 }
function dsh_tex.hand_towel ()
    return cached("hand_towel", function ()
        local tex = asset(C.assets.hand_towel)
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
        return petanque_tex.sdf(256, s)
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
    add("hand_sponge", dsh_tex.hand_sponge())
    add("hose", dsh_tex.hose())
    add("hand_towel", dsh_tex.hand_towel())
    for kind in pairs(C.dish_types) do add(kind, dsh_tex.dish_art(kind)) end
    for i = 1, dsh_dirt_count() do add("dirt_" .. i, dsh_tex.dirt(i)) end
    add("wet", dsh_tex.wet_film())
    for i = 1, C.foam.variants do add("foam_" .. i, dsh_tex.foam_blob(i)) end
    for _, b in ipairs({ "scrub", "spray", "towel" }) do add("brush_" .. b, dsh_tex.brush(b)) end
    add("sink", dsh_tex.sink())
    add("rinse_tub", dsh_tex.rinse_tub())
    add("cloth", dsh_tex.cloth())
    add("drop", dsh_tex.drop())
    add("splash_ring", dsh_tex.splash_ring())
    add("glint", dsh_tex.glint())
    add("marker", dsh_tex.marker())
    for i = 1, #C.characters do add("arm_" .. i, dsh_tex.arm(i)) end
    for i = 1, #C.characters do
        add("chibi_" .. i, dsh_tex.chibi(i, "awake"))
        add("chibi_" .. i .. "_sleep", dsh_tex.chibi(i, "sleep"))
    end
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
