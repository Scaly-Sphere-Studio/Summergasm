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
    -- Throwing circle: center (court meters)
    circle_x = 1.0,
    circle_y = 0.0,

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

    -- Terrain presets (one picked per mène, T cycles them while testing).
    -- Operations in order, positions as shares of the court (x: 0-1 along,
    -- y: -0.5-0.5 across), material names as in TerrainMap (GRAVEL, SAND,
    -- DIRT, GRASS):
    --   { "fill", mat }
    --   { "rect", mat, x0, y0, x1, y1, strength, feather (meters) }
    --   { "circle", mat, x, y, radius (meters), strength, feather (share) }
    --   { "noise", mat, threshold (0-1, higher: fewer patches), scale (per meter) }
    terrain_presets = {
        { name = "Terre battue", ops = {
            { "fill", "DIRT" },
            { "noise", "GRASS", 0.74, 0.55 },
        } },
        { name = "Gravier", ops = {
            { "fill", "GRAVEL" },
            { "rect", "SAND", 0.42, -0.5, 0.54, 0.5, 1, 0.25 },
            { "noise", "GRASS", 0.76, 0.5 },
        } },
        { name = "Plage", ops = {
            { "fill", "SAND" },
            { "rect", "DIRT", 0.0, -0.14, 1.0, 0.14, 0.85, 0.35 },
        } },
        { name = "Mixte", ops = {
            { "fill", "DIRT" },
            { "rect", "GRAVEL", 0.3, -0.5, 0.65, 0.5, 1, 0.5 },
            { "circle", "SAND", 0.82, -0.22, 0.75, 1, 0.4 },
            { "noise", "GRASS", 0.72, 0.55 },
        } },
    },
    default_preset = "Mixte",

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
    -- Steering after release: cursor this far (meters) to the side of the
    -- ball = full steering
    steer_range = 1.0,

    -- Lofts (wheel / 1-2-3): angle above the horizontal, speed at full
    -- power, release height (meters, the ball's center)
    lofts = {
        { name = "Roulette",     angle = 6,  max_speed = 7.5,  release_z = 0.25 },
        { name = "Demi-portée",  angle = 35, max_speed = 8.5,  release_z = 0.6 },
        { name = "Plombée",      angle = 62, max_speed = 10.0, release_z = 0.8 },
    },

    -- Camera of the 3/4 view: pitch (degrees, negative: looking down), fov
    -- (degrees), margin around the court (share of its length)
    camera = {
        pitch = -50,
        fov = 34,
        margin = 0.03,
    },

    -- Cochonnet view: round inset (top right) growing over the window
    -- when the thrown ball lands, the camera closing in as it nears the
    -- cochonnet. Distances in meters, times in seconds.
    coch_view = {
        fov = 30,
        texture_size = 512,     -- inset's texture (pixels)
        max_texture = 1600,     -- when covering the window
        inset_size = 300,       -- inset's diameter (pixels)
        inset_margin = 24,
        dist_still = 1.6,       -- camera distance while nothing rolls
        dist_far = 3.0,         -- farthest while following the ball
        dist_near = 0.45,       -- closest (ball right next to the cochonnet)
        frame = 4.0,            -- distance per meter between ball & cochonnet
        damping = 4,            -- camera smoothing (per second)
        expand_time = 0.5,
        hold = 1.2,             -- after everything stopped, before shrinking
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
