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
        -- Player's landing spread (radius, meters): base + per meter of
        -- flight. The throw lands anywhere in it (more often near the
        -- middle); the landing marker shows it, wider & fainter.
        spread_base = 0.02,
        spread_per_m = 0.07,
        marker_min = 0.16,          -- marker's smallest radius
        marker_faint = 0.45,        -- spread where the marker is faintest
        marker_alpha = { 0.95, 0.3 },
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

    -- Aim preview: share of the whole path (flight + roll, cut at the first
    -- contact with another ball) shown per loft (index in lofts) and role,
    -- fading out towards its end. Missing: only the line to the landing point
    roll_preview = {
        [1] = { pointeur = 1.0, milieu = 0.8 },                     -- roulette
        [2] = { pointeur = 0.3, milieu = 0.6, tireur = 0.3 },       -- demi-portée
    },

    -- The cochonnet is only thrown with this loft (index in lofts)
    cochonnet_loft = 2,

    -- Lofts each role can throw (indices in lofts). A role missing here:
    -- all of them
    role_lofts = {
        tireur   = { 2, 3 },    -- demi-portée, plombée
        pointeur = { 1, 2 },    -- roulette, demi-portée
        milieu   = { 1, 2, 3 },
    },

    -- Camera of the 3/4 view: pitch (degrees, negative: looking down), fov
    -- (degrees), margin around the court (share of its length)
    camera = {
        pitch = -50,
        fov = 34,
        margin = 0.03,
    },

    -- Debug: N lays the cochonnet and 12 boules at random around it, to
    -- playtest the measures (see ptq_playground in game.lua)
    debug_playground = true,

    -- Rules (distances in meters)
    rules = {
        target_score = 13,          -- the match ends when a team reaches it
        cochonnet_min = 4.5,        -- cochonnet's distance from the circle
        cochonnet_max = 8.3,
        cochonnet_tries = 3,        -- failed throws before the other team throws it
        tie_eps = 0.001,            -- equidistant boules
        -- Nothing is measured unless asked (T). The eye can be wrong: boules
        -- whose gaps to the cochonnet differ by less than perceive_margin
        -- (share of the nearer gap, at least perceive_floor meters) get a
        -- hidden roll, right with probability perceive_p.
        perceive_margin = 0.08,
        perceive_floor = 0.05,
        perceive_p = 0.8,
        count_delay = 0.8,         -- seconds before the end-of-mène count starts
        count_step_time = 1.1,      -- seconds per counted boule (AI vs AI: no player to click)
        count_zoom_min = 0.5,       -- score resolution: close-up radius around the cochonnet (m), at least
        count_zoom_max = 1.2,       -- ... and at most (a far boule)
        pick_radius = 2.2,         -- click on a boule: within this many radii
        -- The cord measure: tightened on the suspected nearest boule, then
        -- swung around the cochonnet to the other one
        cord_tighten = 0.7,         -- seconds
        cord_speed = 60,            -- degrees per second
        cord_hold = 1.4,            -- seconds, result shown
        cord_sweep_speed = 220,     -- degrees per second: how fast the player's cord follows the cursor
        cord_retie_speed = 1.2,     -- m/s: the cord shortening onto a nearer boule
        point_fx_time = 0.9,        -- seconds: the "+1" particles, then the score goes up
        -- Contest of the count (trailing team): charisma check. Weighted roll
        -- inside the window, chance 0.5 * (1 - gap / window), times
        -- charisme_mult with Charisme (capped); outside it, the once-per-game
        -- long shot. A failed contest means a true measure.
        callout_p = 0.6,            -- calling out a mistake or a bluff (your pick is truly nearer)
        contest_window = 0.03,
        contest_window_charisme = 0.10,
        charisme_mult = 1.5,
        contest_p_cap = 0.75,
        longshot_p = 0.01,
        longshot_p_charisme = 0.02,
        longshot_per_game = 1,
    },
    -- Terrain of each mène: "random" (a preset at random) or "keep"
    terrain_per_mene = "random",
    -- Craters & trails heal at this rate (per second, 0: they stay all mène)
    terrain_relax = 0.0,

    -- Teams: 1 is the player's, 2 the AI's. Roles: pointeur (points),
    -- milieu, tireur (shoots). Every player has perks (see perks below), but
    -- only the team leader's apply, to the whole team. The intro draws the
    -- leader at random (`leader = true` here is the default when there is no intro).
    teams = {
        { name = "Soleil", players = {
            { name = "Tom",     role = "pointeur", portrait = "char1", perks = {} },
            { name = "Camille", role = "milieu",   portrait = "char5", perks = { "charisme" }, leader = true },
            { name = "Léa",     role = "tireur",   portrait = "char4", perks = { "chanceux" } },
        } },
        -- (no art yet: the intro shows team 1's portraits mirrored)
        { name = "Mistral", players = {
            { name = "Dédé", role = "pointeur", perks = { "chanceux" } },
            { name = "Mimi", role = "milieu",   perks = {} },
            { name = "Jojo", role = "tireur",   perks = { "charisme" }, leader = true },
        } },
    },
    -- Portraits (assets/char/<id>.png) & where the head is in them (pixels:
    -- center & size of the square cropped for the intro)
    portraits = {
        char1 = { file = "char/char1.png", w = 397, h = 1361, head = { 195, 190, 260 } },
        char4 = { file = "char/char4.png", w = 324, h = 388, head = { 192, 95, 160 } },
        char5 = { file = "char/char5.png", w = 288, h = 744, head = { 165, 112, 175 } },
    },

    -- Intro: staircase of heads, electric arc & plasma ball, then the coin toss
    intro = {
        enabled = true,
        head_step = 0.32,       -- seconds between heads stepping in
        arc_at = 2.3,           -- arc ignites
        vs_at = 2.8,
        end_at = 4.6,           -- the ball shrinks into the coin
        flip_time = 1.6,
        result_time = 2.0,
    },

    -- Player perks: passive, always on
    perks = {
        charisme = { label = "Charisme", desc = "Contestations plus larges (10 cm) et plus sûres" },
        chanceux = { label = "Chanceux", desc = "Gagne toujours le tirage au sort" },
        poissard = { label = "Poissard", desc = "Perd toujours le tirage au sort" },
    },
    -- Power-ups: one per player each mène, always active on both boules.
    -- mods: PetanqueSim:setMods fields for the throw (materials by name);
    -- persist: mods kept on the boule after it stopped
    powerups = {
        heavy    = { label = "Plomb", desc = "Lourde : rebondit peu, creuse, tient sa place",
                     mods = { mass = 1.8, restitution = 0.4, absorb = 1.4, crater = 2.0 }, persist = { "mass" } },
        sticky   = { label = "Collante", desc = "S'arrête net où elle tombe",
                     mods = { roll_friction = 2.2, absorb = 1.5, stick_on_land = true } },
        bouncy   = { label = "Rebond", desc = "Rebondit bien plus",
                     mods = { restitution = 2.5, absorb = 0.5 } },
        curve    = { label = "Effet", desc = "Trajectoire courbe (Q / D : côté)",
                     mods = { spin = 1.5 } },
        smooth   = { label = "Lisse", desc = "Roule comme sur de la terre, sans dévier",
                     mods = { ignore_material = true, ignore_as = 2, deflection = 0 } },
        magnet   = { label = "Aimant", desc = "En roulant, dévie vers le cochonnet",
                     mods = { magnet = 1.0, magnet_radius = 1.0 } },
        gardener = { label = "Jardinier", desc = "Fait pousser de l'herbe où elle tombe",
                     mods = { paint_material = "GRASS", paint_radius = 0.6 } },
    },
    -- false: nobody gets a power-up (to rework): plain boules for everyone
    powerups_enabled = false,
    powerup_pool = { "heavy", "sticky", "bouncy", "curve", "smooth", "magnet", "gardener" },

    -- AI
    ai = {
        skill = "normal",
        skills = {
            easy   = { angle_sigma = 2.5, speed_sigma = 0.08, shoot_bias = 0.2 },
            normal = { angle_sigma = 1.2, speed_sigma = 0.04, shoot_bias = 0.5 },
            hard   = { angle_sigma = 0.5, speed_sigma = 0.02, shoot_bias = 0.8 },
        },
        shoot_under = 0.25,         -- shoots when the opponent's point is closer...
        shoot_always_under = 0.12,  -- ...even its last boule under this
        point_short = 0.15,         -- aims this short of the cochonnet
        contest_min_chance = 0.1,
        -- Chance that the AI bluffs when designating the next boule of the
        -- count (claims its own while another is truly next). Almost never; a
        -- team's `bluff` (personality trait, in teams below) replaces it.
        bluff_p = 0.02,
        think_min = 0.6,            -- seconds before throwing
        think_max = 1.2,
    },

    -- Cochonnet view: round inset (top right), top down over the cochonnet,
    -- growing over the window & closing in when a thrown boule is going to
    -- stop near it. Distances in meters, times in seconds.
    coch_view = {
        fov = 30,
        pitch = -80,            -- tilt (degrees, like camera.pitch): 10° off top down,
                                -- from the near side of the court (as the 3/4 view)
        texture_size = 512,     -- inset's texture (pixels)
        max_texture = 1600,     -- when covering the window
        inset_size = 300,       -- inset's diameter (pixels)
        inset_margin = 24,
        radius_inset = 0.6,     -- ground radius seen in the inset
        radius_close = 0.5,     -- close-up: radius seen around the cochonnet
                                -- (across the window's shorter side)
        close_trigger = 0.6,    -- closes up if the boule's predicted stop
                                -- (or the boule itself) gets this near
        spawn_dist = 0.5,       -- the view only appears once a boule gets this near the cochonnet
        predict_interval = 0.1, -- re-predicting the rolling boule's stop
        border_margin = 0.08,   -- seen beyond the court's edges (the planks);
                                -- off center near them
        damping = 4,            -- camera smoothing (per second)
        expand_time = 0.5,
        hold = 1.2,             -- after everything stopped, before shrinking
    },

    -- Look
    colors = {
        team = { 0x9fb3c8, 0xc9a477 },     -- boules of team 1 & 2
        team_hud = { 0x8fd0ff, 0xffb86b },
        team_line = { 0x2c3440, 0x4a3018 },
        cochonnet = 0xd9822b,
        cochonnet_line = 0x8a4a16,
        border = 0x8a5a33,
        border_top = 0xa8744a,
    },
}
