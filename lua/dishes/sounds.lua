-- Dishes: sound effects. Files of resources/assets/dishes/sounds/ (listed in
-- config.sounds; placeholders made by utils/dishes_sounds.py). A sound with
-- several files plays one at random. Continuous actions (scrubbing,
-- spraying, wiping) play short grains one after the other while they last
-- (dsh_sfx_stream). The AI helpers' stations are quieter
-- (config.sounds.helper_volume).
-- Run in the scene's environment (dsh_require), after actors.lua.

local C = dishes_config
local K = C.sounds

dsh_sfx_log = {}        -- times each sound played (the autotest)
local last = {}         -- name -> time it last played
local streams = {}      -- key -> time until its next grain

-- Volume factor of a station's sounds: its owner's (a helper: quieter)
function dsh_sfx_volume (station)
    local a = dsh_owner[station]
    return (a ~= nil and a.ai) and K.helper_volume or 1
end

-- Plays a sound (volume: a factor, gap: seconds at least since its last)
function dsh_sfx (name, volume, gap)
    local e = K.list[name]
    if (e == nil) then return end
    if (gap ~= nil and last[name] ~= nil and time - last[name] < gap) then return end
    last[name] = time
    local file = e.files[math.random(1, #e.files)]
    local v = math.floor((e.volume or 100) * (volume or 1) * (K.master or 1) + 0.5)
    if (v > 0) then play_sound(K.folder .. file, v) end
    dsh_sfx_log[name] = (dsh_sfx_log[name] or 0) + 1
end

-- A continuous sound (its grains every config's `every`) while active; key:
-- who's making it (a station)
function dsh_sfx_stream (key, name, active, volume)
    if (not active)
    then
        streams[key] = nil
        return
    end
    local t = streams[key]
    if (t == nil or time >= t)
    then
        dsh_sfx(name, volume)
        local e = K.list[name]
        -- (never sooner than its length: the grains don't pile up)
        streams[key] = time + ((e and e.every) or 0.15) * (1 + 0.15 * math.random())
    end
end
