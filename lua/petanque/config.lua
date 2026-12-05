-- Pétanque minigame: tunables (global petanque_config, read by petanque.lua &
-- its modules). Edited while the game runs: reload the scene (F5 in the
-- console: reload_scene("petanque")) to apply.
-- Units: meters, seconds, kilograms. Court coordinates: x along the length
-- (0: the throwing circle's end), y across (centered), z up.

petanque_config = {
    -- Court (rectangle with borders: a ball touching one is out of the game)
    court_x = 10,
    court_y = 3.5,
    -- Terrain grid (cells) & texels per cell of its texture
    cells_x = 320,
    cells_y = 112,
    display_scale = 4,
    -- Throwing circle: center (court meters) & release height of the boule
    circle_x = 1.0,
    circle_y = 0.0,
    release_z = 0.7,

    -- World units per meter (the 3D scene's scale)
    world_scale = 100,

    -- Physics, see PetanqueSim:setParams (missing values: the defaults)
    sim = {
        boule_radius = 0.065,
        cochonnet_radius = 0.028,
        boule_mass = 0.7,
        cochonnet_mass = 0.015,
        substep_hz = 240,
        ball_restitution = 0.8,
        stop_speed = 0.025,
        steer_tau = 0.6,
        steer_cutoff = 0.05,
        steer_accel_air = 2.0,
        steer_accel_roll = 1.2,
    },

    -- Materials (TerrainMap ids), overriding TerrainMap's defaults (see
    -- Petanque/TerrainMap.hpp for each field)
    materials = {
        -- [TerrainMap.GRAVEL] = { roll_friction = 0.09 },
    },

    -- Throw input (slingshot drag on the court)
    throw = {
        -- Drag length (meters on the court) for full power
        max_drag = 2.2,
        -- Under this share of power, released = cancelled
        min_power = 0.05,
        -- Directions allowed around +x (degrees)
        max_angle = 75,
        -- Power curve: speed = lerp(min_speed, loft.max_speed, power ^ curve)
        curve = 1.2,
        min_speed = 0.6,
    },
    -- Lofts (wheel / 1-2-3): angle above the horizontal & speed at full power
    lofts = {
        { name = "Roulette",     angle = 8,  max_speed = 7.5 },
        { name = "Demi-portée",  angle = 35, max_speed = 8.5 },
        { name = "Plombée",      angle = 62, max_speed = 10.0 },
    },

    -- Camera of the 3/4 view: pitch (degrees, negative: looking down), fov
    -- (degrees), margin around the court (share of its length)
    camera = {
        pitch = -50,
        fov = 34,
        margin = 0.03,
    },

    -- Look
    colors = {
        team = { 0x9fb3c8, 0xc9a477 },     -- boules of team 1 & 2
        team_line = { 0x2c3440, 0x4a3018 },
        cochonnet = 0xd9822b,
        cochonnet_line = 0x8a4a16,
        border = 0x8a5a33,
        border_top = 0xa8744a,
    },
}
