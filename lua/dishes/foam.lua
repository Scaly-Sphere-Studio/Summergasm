-- Dishes: foam particles. The sponge leaves blobs of foam on the dish as it
-- scrubs (one every config.foam.cells_per_blob cells cleaned). They pop in,
-- then sit on the dish, breathing a little, following it when it slides.
-- They stay until washed away by the hose (dsh_foam_wash): pushed off by
-- the water, shrinking & fading.
-- Each particle: its place on the dish (uv), size (world units), planes.
-- Run in the scene's environment (dsh_require).

local C = dishes_config
local F = C.foam

local function ease_back (t)
    -- Overshoots then settles (a pop)
    local s = 2.2
    t = t - 1
    return 1 + (s + 1) * t * t * t + s * t * t
end

-- Places a particle over its dish
local function place (d, p, k)
    local x, y = dsh_dish_world(d, p.u, p.v)
    local breathe = 1 + math.sin(p.phase) * F.breathe
    local s = p.size * k * breathe
    p.plane.translation = vec3.new(x, y, dsh_dish_top(d) + p.order * 0.01)
    p.plane.scaling = vec3.new(s, s, 1)
    p.plane.rotation = vec3.new(0, 0, p.angle)
    p.plane.alpha = d.hidden and 0 or p.alpha
end

-- New particle at uv (u, v) of the dish, if it has room for one
function dsh_foam_spawn (d, u, v)
    if (#d.foam >= F.max) then return nil end
    -- Scattered around the sponge, kept inside the dish
    -- (a few tries inside its shape, else right where the sponge is)
    local pu, pv = u, v
    for k = 1, 4 do
        local a = math.random() * 2 * math.pi
        local r = math.random() * F.scatter
        local tu, tv = u + math.cos(a) * r, v + math.sin(a) * r
        if (dsh_dish_inside(d, tu, tv)) then pu, pv = tu, tv break end
    end
    local variant = math.random(1, F.variants)
    local p = {
        u = pu, v = pv,
        size = F.size_min + (F.size_max - F.size_min) * math.random(),
        angle = math.random() * 360,
        phase = math.random() * 2 * math.pi,
        speed = F.breathe_speed * (0.7 + 0.6 * math.random()),
        age = 0,
        alpha = 1,
        order = #d.foam + 1,
        plane = dsh_add(GL.Plane.new(dsh_tex.foam_blob(variant))),
    }
    table.insert(d.foam, p)
    place(d, p, 0)
    return p
end

function dsh_foam_update (d, dt)
    for i = #d.foam, 1, -1 do
        local p = d.foam[i]
        p.age = p.age + dt
        p.phase = p.phase + dt * p.speed
        if (p.washed ~= nil)
        then
            -- Washed away: shrinks & fades, then leaves
            p.washed = p.washed + dt
            local k = math.min(p.washed / F.wash_time, 1)
            -- Pushed away from where the water hit, slowing down
            local push = F.wash_push * (1 - k)
            p.u = p.u + p.push_u * push * dt
            p.v = p.v + p.push_v * push * dt
            p.alpha = 1 - k
            place(d, p, 1 - 0.5 * k)
            if (k >= 1)
            then
                dsh_remove(p.plane)
                table.remove(d.foam, i)
            end
        else
            place(d, p, ease_back(math.min(p.age / F.pop_time, 1)))
        end
    end
end

-- The dish moved: its particles follow
function dsh_foam_place (d)
    for _, p in ipairs(d.foam or {}) do
        place(d, p, p.washed ~= nil and 1 or ease_back(math.min(p.age / F.pop_time, 1)))
    end
end

-- Washes away the particles within radius (uv) of (u, v); returns how many
function dsh_foam_wash (d, u, v, radius)
    local n = 0
    for _, p in ipairs(d.foam) do
        if (p.washed == nil)
        then
            local du, dv = p.u - u, p.v - v
            local dist2 = du * du + dv * dv
            if (dist2 <= radius * radius)
            then
                p.washed = 0
                local dist = math.sqrt(dist2)
                if (dist < 1e-4)
                then
                    local a = math.random() * 2 * math.pi
                    p.push_u, p.push_v = math.cos(a), math.sin(a)
                else
                    p.push_u, p.push_v = du / dist, dv / dist
                end
                n = n + 1
            end
        end
    end
    return n
end

-- Particles not washed away yet
function dsh_foam_count (d)
    local n = 0
    for _, p in ipairs(d.foam) do if (p.washed == nil) then n = n + 1 end end
    return n
end

function dsh_foam_clear (d)
    for _, p in ipairs(d.foam or {}) do dsh_remove(p.plane) end
    d.foam = {}
end
