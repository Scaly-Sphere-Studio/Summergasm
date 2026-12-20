-- Dishes: the round's flow. Each dish travels: the dirty pile -> wash ->
-- rinse -> dry -> put away. A station takes its next dish when it's free:
-- the wash from the dirty pile, the rinse & the dry from their queue (dishes
-- the station before finished, waiting beside them).
-- 1 player: one dish out at a time (config.modes[1].in_flight), the player
-- following it from station to station. 2 & 3: every station works at once,
-- dishes waiting in the queues. Who works where: actors.lua.
-- The round is timed; the best time is kept (game.vars) per mode & count.
-- Run in the scene's environment (dsh_require), after the stations.

local C = dishes_config

local order = { "wash", "rinse", "dry" }
local next_of = { wash = "rinse", rinse = "dry" }

dsh_round = {
    dealt = 0, washed = 0, rinsed = 0, dried = 0,
    kinds = {},         -- kinds of the round's dishes, in order
    queues = { rinse = {}, dry = {} },
    time = 0,           -- seconds since the start, frozen at the end
    finished = false,
    best = nil,         -- best time before this round (seconds), nil: none
    record = false,     -- this round beat it (or was the first one)
    on_put_away = nil,  -- function (dish, n): the n-th dish put away (the HUD)
    -- function (n): the n-th dish leaves the dirty pile: 1 player, once
    -- put away (its last step); split screen, once scrubbed (handed over)
    on_left_pile = nil,
}
for i = 1, C.dish_count do
    dsh_round.kinds[i] = C.dish_cycle[(i - 1) % #C.dish_cycle + 1]
end

local mode = C.modes[dsh_mode]
local best_key = string.format("dishes_best_%dp_%d", dsh_mode, C.dish_count)
do
    local v = game.vars[best_key]
    if (type(v) == "number") then dsh_round.best = v / 10 end
end

function dsh_round_over ()
    return dsh_round.dried >= C.dish_count
end

-- Dishes out of the dirty pile & not put away yet
function dsh_round_in_flight ()
    return dsh_round.dealt - dsh_round.dried
end

-- Shown completion: 0 -> 100 % as coverage goes 0 -> done_at (100 % only
-- once done)
function dsh_percent (coverage, done_at)
    return math.min(100, math.floor(coverage / done_at * 100))
end

-- A station with a dish of its own (one in the queue waits)
function dsh_station_busy (station)
    return ({ wash = dsh_wash, rinse = dsh_rinse, dry = dsh_dry })[station].dish ~= nil
end

-- Where a dish waits in a station's queue (beside it, the i-th)
local function park (station, d, i)
    local x = C.stations[station].x - C.dish_size * 1.25 - (i - 1) * 40
    dsh_dish_place(d, x, -C.dish_size * 0.25 + (i - 1) * 22, -40 + i)
end
local function repark (station)
    for i, d in ipairs(dsh_round.queues[station]) do
        if (not d.hidden) then park(station, d, i) end
    end
end

-- The round over: the best time kept, the result for the finish popup &
-- the story (see finish.lua)
local function finish ()
    local R = dsh_round
    R.finished = true
    if (R.best == nil or R.time < R.best)
    then
        R.record = true
        game.vars[best_key] = math.floor(R.time * 10 + 0.5)
    end
    game.vars.dishes_last_time = math.floor(R.time * 10 + 0.5)
    dsh_sfx("finish")
    R.result = { time = R.time, record = R.record, best = R.best, mode = dsh_mode, count = C.dish_count }
end

-- Stations' hooks
dsh_wash.take = function ()
    local R = dsh_round
    if (R.dealt >= C.dish_count) then return nil end
    if (dsh_round_in_flight() >= (mode.in_flight or math.huge)) then return nil end
    -- Its owner at the sink, nothing to do at its other stations
    local o = dsh_owner.wash
    if (o == nil or o.view.station ~= "wash" or dsh_actor_busy_elsewhere(o, "wash")) then return nil end
    R.dealt = R.dealt + 1
    return dsh_dish_new(R.kinds[R.dealt])
end
-- Split screen: a dish handed over to another character waits hidden, in
-- the pile between their panels (see hud.lua); taken, it comes into the
-- next station from its panel's left
function dsh_round_handover (station)
    local nxt = next_of[station]
    return dsh_split and nxt ~= nil and dsh_owner[station] ~= dsh_owner[nxt]
end
local prev_of = { rinse = "wash", dry = "rinse" }

local function taker (station)
    return function ()
        local q = dsh_round.queues[station]
        local d = table.remove(q, 1)
        if (d == nil) then return nil end
        if (d.hidden)
        then
            dsh_dish_set_hidden(d, false)
            dsh_dish_place(d, C.stations[station].x - C.dish_size * 1.6, 0, 0)
        end
        repark(station)
        return d
    end
end
dsh_rinse.take = taker("rinse")
dsh_dry.take = taker("dry")

local function passer (station, count)
    return function (d)
        local R = dsh_round
        R[count] = R[count] + 1
        -- (scrubbed: the dirt the sponge missed is cleared here, the dish
        -- out of view: slid out, or waiting hidden between the panels)
        if (station == "wash")
        then
            dsh_dish_clear(d, "dirt")
            if (dsh_split and R.on_left_pile ~= nil) then R.on_left_pile(R.washed) end
        end
        local nxt = next_of[station]
        local q = R.queues[nxt]
        table.insert(q, d)
        if (dsh_round_handover(station))
        then
            dsh_dish_set_hidden(d, true)
        elseif (#q > 1 or dsh_station_busy(nxt))
        then
            -- (waits beside the next station unless taken at once)
            park(nxt, d, #q)
        end
    end
end
dsh_wash.on_done = passer("wash", "washed")
dsh_rinse.on_done = passer("rinse", "rinsed")
dsh_dry.on_done = function (d)
    local R = dsh_round
    R.dried = R.dried + 1
    dsh_sfx("clink", dsh_sfx_volume("dry"))
    if (not dsh_split and R.on_left_pile ~= nil) then R.on_left_pile(R.dried) end
    if (R.on_put_away ~= nil) then R.on_put_away(d, R.dried) end
    if (dsh_round_over()) then finish() end
end

function dsh_round_update (dt)
    local R = dsh_round
    if (not R.finished) then R.time = R.time + dt end
end

-- "1:23.4"
function dsh_format_time (t)
    return string.format("%d:%04.1f", math.floor(t / 60), t % 60)
end
