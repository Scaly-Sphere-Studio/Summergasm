-- Collision particles: a star or two on a contact (shades of one color),
-- a burst of golden / light blue / pink stars on a carreau. Camera-facing planes in
-- both views, anchored on the impact, sized & flying in screen pixels (as
-- readable from the court view as in the close-up). Pooled.
-- Textures: SDF shapes baked per color (plain, a small glint).
local C = petanque_config
local F = C.fx

-- Shapes, in the SDF's -1..1 square (y down): plain fill, a small white glint.
local function star_points (n, r_out, r_in)
    local tips, inner = {}, {}
    for k = 0, n - 1 do
        local a = math.rad(-90 + k * 360 / n)
        local b = a + math.pi / n
        tips[k + 1] = { r_out * math.cos(a), r_out * math.sin(a) }
        inner[k + 1] = { r_in * math.cos(b), r_in * math.sin(b) }
    end
    return tips, inner
end

-- Triangles (corner radius rad) of an n-point star: each arm & a core slice
local function star_shapes (list, n, r_out, r_in, rad, color, alpha)
    local tips, inner = star_points(n, r_out, r_in)
    for k = 1, n do
        local l, r, t = inner[(k - 2) % n + 1], inner[k], tips[k]
        table.insert(list, { shape = "triangle", x1 = t[1], y1 = t[2], x2 = l[1], y2 = l[2], x3 = r[1], y3 = r[2],
            radius = rad, color = color, alpha = alpha })
        table.insert(list, { shape = "triangle", x1 = 0, y1 = 0, x2 = l[1], y2 = l[2], x3 = r[1], y3 = r[2],
            radius = rad, color = color, alpha = alpha })
    end
end

local builders = {
    star5 = function (rgb)
        local l = {}
        star_shapes(l, 5, 0.8, 0.38, 0.03, rgb, 1)
        table.insert(l, { shape = "circle", x = -0.14, y = -0.2, r = 0.1, color = 0xffffff, alpha = 0.7 })
        return l
    end,
    star4 = function (rgb)
        local l = {}
        star_shapes(l, 4, 0.82, 0.28, 0.03, rgb, 1)
        table.insert(l, { shape = "circle", x = -0.1, y = -0.12, r = 0.08, color = 0xffffff, alpha = 0.7 })
        return l
    end,
    dot = function (rgb)
        return {
            { shape = "circle", r = 0.55, color = rgb },
            { shape = "circle", x = -0.16, y = -0.16, r = 0.14, color = 0xffffff, alpha = 0.7 },
        }
    end,
    -- Twinkle: a thin 4-point sparkle, no outline
    sparkle = function (rgb)
        local l = {}
        star_shapes(l, 4, 0.95, 0.12, 0.02, rgb, 1)
        return l
    end,
}

-- Texture of a shape in a color, baked once
local cache = {}
local function texture (shape, rgb)
    local key = shape .. ":" .. rgb
    if (cache[key] == nil) then cache[key] = petanque_tex.sdf(96, builders[shape](rgb)) end
    return cache[key]
end
-- Contacts: shades of one color, brightness & warmth jittered
local function shades (rgb, jitter, n)
    local r, g, b = (rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff
    local list = {}
    for i = 1, n do
        local t = n > 1 and ((i - 1) / (n - 1) * 2 - 1) or 0
        local light = 1 + t * jitter
        local warm = (i % 2 == 0 and 1 or -1) * jitter * 0.5
        local function ch (v, w) return math.floor(ptq_clamp(v * light * (1 + w), 0, 255) + 0.5) end
        list[i] = (ch(r, warm) << 16) | (ch(g, 0) << 8) | ch(b, -warm)
    end
    return list
end
local palettes = {
    contact = shades(F.contact_color, F.contact_jitter or 0.1, F.contact_shades or 4),
    carreau = F.carreau_colors,
}
-- Baked up front (no hitch on the first hit)
for _, list in pairs(palettes) do
    for _, rgb in ipairs(list) do
        for _, shape in ipairs({ "star5", "star4", "dot" }) do texture(shape, rgb) end
    end
end
texture("sparkle", 0xffffff)

-- Pool: planes of the 3D scene (both views), anchored on the impact. Their
-- offset from it & size are in screen pixels, laid out per view (see
-- ptq_particles_layout): as big on screen in the court view & the close-up.
local pool, active = {}, {}
for i = 1, F.pool_size do
    local p = ptq_add(GL.Plane.new(texture("dot", palettes.contact[1])))
    p.alpha = 0
    p.scaling = vec3.new(0, 0, 1)
    pool[i] = { plane = p, busy = false }
end

local function pick (list) return list[math.random(1, #list)] end

-- o: shape, rgb, angle, speed, up, size, spin, life, [twinkle]
local function spawn (x, y, z, o)
    for _, s in ipairs(pool) do
        if (not s.busy)
        then
            s.busy = true
            s.plane.texture = texture(o.shape, o.rgb)
            local v = o.speed * (0.75 + 0.5 * math.random())
            s.x, s.y, s.z = x, y, z
            s.ox, s.oy = 0, 0
            s.vx, s.vy = v * math.cos(o.angle), v * math.sin(o.angle) + o.up
            s.size = o.size * (0.8 + 0.4 * math.random())
            s.spin = (math.random() * 2 - 1) * o.spin
            s.rot = math.random() * 360
            s.t, s.life = 0, o.life * (0.8 + 0.4 * math.random())
            s.twinkle = o.twinkle
            s.sz, s.alpha = 0, 0
            table.insert(active, s)
            return s
        end
    end
end

-- Burst at (x, y, z) court meters. kind: "tap" | "hit" | "carreau"
-- (C.fx.kinds), strength 0-1. Sizes & speeds in pixels for a 1080 px high
-- view, scaled with it.
function ptq_burst (x, y, z, kind, strength)
    local K = F.kinds[kind]
    local k = ptq_clamp(strength or 1, 0, 1)
    local n = math.floor(ptq_lerp(K.count[1], K.count[2], k) + 0.5)
    local colors = palettes[K.palette]
    -- A ring: evenly spread angles, jittered
    local a0 = math.random() * 2 * math.pi
    for i = 1, n do
        local a = a0 + (i - 1) * 2 * math.pi / n + (math.random() - 0.5) * 0.6
        spawn(x, y, z, { shape = pick(K.shapes), rgb = pick(colors), angle = a,
            speed = K.speed * (0.6 + 0.4 * k), up = K.up, size = K.size,
            spin = K.spin, life = K.life })
    end
    for _ = 1, (K.twinkles or 0) do
        spawn(x, y, z, { shape = "sparkle", rgb = 0xffffff, angle = math.random() * 2 * math.pi,
            speed = K.speed * 0.6, up = K.up, size = K.size * 0.6,
            spin = 0, life = K.life, twinkle = true })
    end
end

-- Places the particles for a view: "main" (the court view) or "coch" (the
-- close-up, rendered into its inset). Each faces the camera, its pixel
-- offset & size turned into world units at its anchor's depth.
function ptq_particles_layout (view)
    if (#active == 0) then return end
    local _, wh = window:getDimensions()
    -- shown: pixels on screen across the view's height
    local cam, pitch, fov, shown
    if (view == "coch")
    then
        cam, pitch, fov, shown = cam_coch, C.coch_view.pitch, C.coch_view.fov, ptq_inset.scaling.x
    else
        cam, pitch, fov, shown = cam_main, C.camera.pitch, C.camera.fov, wh
    end
    if (shown <= 0 or wh <= 0) then return end
    -- Camera axes (yaw 0): forward & up, x stays right
    local p = math.rad(pitch)
    local fy, fz = math.sin(p), -math.cos(p)
    local uy, uz = math.cos(p), math.sin(p)
    local c = cam.position
    local per_px = 2 * math.tan(math.rad(fov / 2)) / shown
    -- A bit toward the camera: over the ball's plane
    local lift = 0.06 * S
    local px_ref = wh / 1080
    for _, s in ipairs(active) do
        local a = ptq_world(s.x, s.y, s.z)
        local depth = (a.y - c.y) * fy + (a.z - c.z) * fz - lift
        local k = math.max(depth, 1) * per_px * px_ref
        local ox, oy = s.ox * k, s.oy * k
        s.plane.translation = vec3.new(a.x + ox, a.y + oy * uy - lift * fy, a.z + oy * uz - lift * fz)
        s.plane.rotation = vec3.new(pitch, 0, s.rot)
        s.plane.scaling = vec3.new(s.sz * k, s.sz * k, 1)
    end
end

-- Every frame (dt: game time)
function ptq_particles_update (dt)
    local drag = math.exp(-F.drag * dt)
    for i = #active, 1, -1 do
        local s = active[i]
        s.t = s.t + dt
        local k = s.t / s.life
        if (k >= 1)
        then
            s.plane.alpha = 0
            s.plane.scaling = vec3.new(0, 0, 1)
            s.busy = false
            table.remove(active, i)
        else
            s.vx, s.vy = s.vx * drag, s.vy * drag - F.gravity * dt
            s.ox, s.oy = s.ox + s.vx * dt, s.oy + s.vy * dt
            -- Not under the ground (the impact's height)
            if (s.oy < 0) then s.oy, s.vy = 0, 0 end
            s.rot = s.rot + s.spin * dt
            -- Pops in (overshooting a little), holds, shrinks out
            local pop = 1
            if (k < 0.12) then pop = (k / 0.12) * 1.25
            elseif (k < 0.2) then pop = ptq_lerp(1.25, 1, (k - 0.12) / 0.08) end
            s.sz = s.size * pop * (1 - ptq_smoothstep(0.65, 1, k))
            if (s.twinkle) then s.sz = s.sz * (0.6 + 0.4 * math.sin(s.t * 28)) end
            s.plane.alpha = k < 0.8 and 1 or (1 - (k - 0.8) / 0.2)
        end
    end
    ptq_particles_layout("main")
end

-- Carreau: the thrown boule hits a boule of the other team hard, then stops
-- (almost) where it hit, the other boule gone away
local pending = nil
ptq_carreau_count = 0
function ptq_carreau_reset () pending = nil end

-- Every sim event
function ptq_particles_event (e)
    if (e.type == "hit")
    then
        local speed = math.abs(e.speed or 0)
        if (speed >= F.hit_min)
        then
            ptq_burst(e.x, e.y, e.z, speed < F.hit_small and "tap" or "hit", speed / F.hit_ref)
        end
        local shooter = ptq_throw and ptq_throw.flying
        if (pending == nil and shooter ~= nil and shooter.kind == "boule" and speed >= F.carreau_min_speed)
        then
            local other = nil
            if (e.id == shooter.id) then other = e.other elseif (e.other == shooter.id) then other = e.id end
            local ob = other and balls[other]
            if (ob ~= nil and ob.kind == "boule" and ob.team ~= shooter.team)
            then
                pending = { shooter = shooter.id, target = other, x = e.x, y = e.y }
            end
        end
    elseif ((e.type == "stop" or e.type == "out") and pending ~= nil and e.id == pending.shooter)
    then
        local p = pending
        pending = nil
        if (e.type ~= "stop") then return end
        local d = math.sqrt((e.x - p.x) ^ 2 + (e.y - p.y) ^ 2)
        local tx, ty, _, _, _, _, tphase = sim:getBall(p.target)
        local gone = tx == nil or tphase == "dead"
            or math.sqrt((tx - p.x) ^ 2 + (ty - p.y) ^ 2) >= F.carreau_target_moved
        if (d <= F.carreau_radius and gone)
        then
            ptq_carreau_count = ptq_carreau_count + 1
            ptq_burst(e.x, e.y, e.z + 0.03, "carreau", 1)
            ptq_shake(C.fx.shake.carreau)
            if (ptq_banner ~= nil) then ptq_banner("Carreau !", 1.5) end
            print("petanque: carreau!")
        end
    end
end
