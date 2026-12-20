-- Dishes: water particles, where the hose's water hits. Droplets burst out
-- & fade; rings spread on the surface. A pool of planes, added to the scene
-- once, hidden (alpha 0) when idle.
-- Run in the scene's environment (dsh_require).

local C = dishes_config
local K = C.splash

dsh_splash = { drops = {}, rings = {}, next_drop = 1, next_ring = 1 }

do
    for i = 1, K.pool do
        local plane = dsh_add(GL.Plane.new(dsh_tex.drop()))
        plane.alpha = 0
        dsh_splash.drops[i] = { plane = plane, life = 0, age = 1, x = 0, y = 0, z = 0, vx = 0, vy = 0, size = 1 }
    end
    for i = 1, 8 do
        local plane = dsh_add(GL.Plane.new(dsh_tex.splash_ring()))
        plane.alpha = 0
        dsh_splash.rings[i] = { plane = plane, life = 0, age = 1, x = 0, y = 0, z = 0 }
    end
end

local function rand (a, b) return a + (b - a) * math.random() end

-- One droplet from (x, y) at height z, flying off in a random direction
function dsh_splash_drop (x, y, z)
    local S = dsh_splash
    local p = S.drops[S.next_drop]
    S.next_drop = S.next_drop % #S.drops + 1
    local a = rand(0, 2 * math.pi)
    local speed = rand(K.drop_speed_min, K.drop_speed_max)
    p.x, p.y, p.z = x, y, z
    p.vx, p.vy = math.cos(a) * speed, math.sin(a) * speed
    p.life = rand(K.drop_life_min, K.drop_life_max)
    p.age = 0
    p.size = rand(K.drop_size_min, K.drop_size_max)
end

-- A ring spreading from (x, y)
function dsh_splash_ring (x, y, z)
    local S = dsh_splash
    local r = S.rings[S.next_ring]
    S.next_ring = S.next_ring % #S.rings + 1
    r.x, r.y, r.z = x, y, z
    r.life = K.ring_life
    r.age = 0
end

function dsh_splash_update (dt)
    for _, p in ipairs(dsh_splash.drops) do
        if (p.age < p.life)
        then
            p.age = p.age + dt
            local k = math.min(p.age / p.life, 1)
            -- Slowing down (drag), shrinking & fading toward the end
            local drag = math.exp(-dt * 3)
            p.vx, p.vy = p.vx * drag, p.vy * drag
            p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
            local s = p.size * (1 - 0.5 * k)
            p.plane.translation = vec3.new(p.x, p.y, p.z)
            p.plane.scaling = vec3.new(s, s, 1)
            p.plane.alpha = 1 - k * k
        else
            p.plane.alpha = 0
        end
    end
    for _, r in ipairs(dsh_splash.rings) do
        if (r.age < r.life)
        then
            r.age = r.age + dt
            local k = math.min(r.age / r.life, 1)
            local s = K.ring_size * (0.25 + 0.75 * (1 - (1 - k) * (1 - k)))
            r.plane.translation = vec3.new(r.x, r.y, r.z)
            r.plane.scaling = vec3.new(s, s, 1)
            r.plane.alpha = 0.8 * (1 - k)
        else
            r.plane.alpha = 0
        end
    end
end

-- Droplets alive (debug, autotest)
function dsh_splash_count ()
    local n = 0
    for _, p in ipairs(dsh_splash.drops) do if (p.age < p.life) then n = n + 1 end end
    return n
end
