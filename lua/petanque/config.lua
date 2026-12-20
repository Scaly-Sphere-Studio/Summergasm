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
    -- Throwing circle: center (court meters). Its home spot: free play &
    -- the reference of circle_range (the match moves circle_x & circle_y,
    -- see lua/petanque/circle.lua)
    circle_x = 1.0,
    circle_y = 0.0,
    -- Each mène the circle is drawn at a new spot, at random around its home
    -- spot: up to +- y across (up & down the court) & +- x along. Kept
    -- margin meters off the planks (its scuff included).
    circle_range = { x = 0.25, y = 1.1, margin = 0.1 },
    -- No grass blades within this radius of the circle (meters, the ring's:
    -- 0.25), moved with it each mène
    circle_grass_clear = 0.32,
    -- The ground scuffed under the circle by the players' feet: drawn into
    -- the ground's texture only (the materials, the relief & the grass
    -- untouched), a patch with no clear outline, moved with the circle each
    -- mène. Meters, colors 0xRRGGBB. (The ring's radius: 0.25.)
    circle_scuff = {
        enabled = true,
        radius = 0.42,          -- mean radius
        fray = 0.35,            -- share of the radius the edge wanders in & out
        feather = 0.45,         -- share of the radius fading out
        strength = 0.85,        -- opacity at its densest
        patchiness = 0.55,      -- holes & blotches inside (0: even)
        scratches = 0.6,        -- streaks dragged by the feet (0: none)
        scratch_scale = 28,     -- streaks per meter, across them
        angle_spread = 25,      -- degrees: the streaks' direction, around the throwing line
        core_radius = 0.3,      -- fully scuffed within (the circle's inside)
        color_a = 0xa88c6e,     -- bare scraped earth: grain between these
        color_b = 0x785e45,
        -- An image instead of the grain (its alpha thins the patch out):
        -- tile > 0 tiled every tile meters, 0 stretched over the patch
        texture = nil,          -- e.g. "petanque/circle_scuff.png"
        tile = 0,
    },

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
        -- The cochonnet: softer hits (wood on steel), brakes harder rolling,
        -- a ball landing on it mostly presses it into the ground (pinch:
        -- share of the vertical hit turned into a push), & a top speed
        cochonnet_restitution = 0.45,
        cochonnet_roll_friction = 2.5,
        cochonnet_pinch = 0.3,
        cochonnet_max_speed = 3,    -- m/s: fastest a hit sends it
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

    -- Terrain presets (the game uses default_preset only, for the whole match).
    -- Operations in order, positions as shares of the court (x: 0-1 along,
    -- y: -0.5-0.5 across), material names as in TerrainMap (GRAVEL, SAND,
    -- DIRT, GRASS):
    --   { "fill", mat }
    --   { "rect", mat, x0, y0, x1, y1, strength, feather (meters) }
    --   { "circle", mat, x, y, radius (meters), strength, feather (share) }
    --   { "noise", mat, threshold (0-1, higher: fewer patches), scale (per meter) }
    --   { "image", path (assets), blur (cells, 1) }: the materials painted in
    --     an image stretched over the court (its top: the far side), by color
    --     (terrain_image_colors), e.g. petanque/terrain_materials.png (one
    --     pixel per cell: 320 x 112)
    -- Relief (elevation, meters; kept by the marks' healing, cleared by fill
    -- & each preset; balls roll down its slopes). Mind the slopes: about
    -- amplitude * scale * 3 (m/m); past ~0.08 a boule on grass won't stop.
    --   { "elevation", amplitude, scale (bumps per meter), octaves (3),
    --     roughness (0-1: each finer octave's share, 0.45), seed (the
    --     preset's) }: hills & hollows of noise, peaks about +- amplitude
    --   { "tilt", rise_x, rise_y }: the whole court leaning (m per m)
    --   { "flatten", x, y, radius (m), feather (m) }: a level disc (e.g. the
    --     throwing circle: both ends, the court turns when the teams swap)
    --   { "elevation_image", path (assets), amplitude }: a grey heightmap
    --     stretched over the court (black -amplitude, mid grey 0, white +)
    terrain_presets = {
        { name = "Carte", ops = {
            { "image", "petanque/terrain_materials.png", 1 },
            { "elevation", 0.03, 0.32, 3, 0.35 },
            { "flatten", 0.1, 0, 0.45, 0.5 },
            { "flatten", 0.9, 0, 0.45, 0.5 },
        } },
        { name = "Terre battue", ops = {
            { "fill", "DIRT" },
            { "noise", "GRASS", 0.74, 0.55 },
            { "elevation", 0.025, 0.3, 3, 0.35 },
            { "flatten", 0.1, 0, 0.45, 0.5 },
            { "flatten", 0.9, 0, 0.45, 0.5 },
        } },
        { name = "Gravier", ops = {
            { "fill", "GRAVEL" },
            { "rect", "SAND", 0.42, -0.5, 0.54, 0.5, 1, 0.25 },
            { "noise", "GRASS", 0.76, 0.5 },
            { "elevation", 0.02, 0.4, 3, 0.4 },
        } },
        { name = "Plage", ops = {
            { "fill", "SAND" },
            { "rect", "DIRT", 0.0, -0.14, 1.0, 0.14, 0.85, 0.35 },
            { "elevation", 0.05, 0.22, 2, 0.3 },
            { "flatten", 0.1, 0, 0.45, 0.5 },
            { "flatten", 0.9, 0, 0.45, 0.5 },
        } },
        { name = "Mixte", ops = {
            { "fill", "DIRT" },
            { "rect", "GRAVEL", 0.3, -0.5, 0.65, 0.5, 1, 0.5 },
            { "circle", "SAND", 0.82, -0.22, 0.75, 1, 0.4 },
            { "noise", "GRASS", 0.72, 0.55 },
            { "elevation", 0.03, 0.3, 3, 0.4 },
            { "tilt", 0, 0.008 },
            { "flatten", 0.1, 0, 0.45, 0.5 },
            { "flatten", 0.9, 0, 0.45, 0.5 },
        } },
        { name = "Plat", ops = {
            { "fill", "DIRT" },
        } },
    },
    -- The terrain of every match
    default_preset = "Carte",
    -- Colors of the materials in the "image" op's images
    terrain_image_colors = { GRAVEL = 0x808080, SAND = 0xffd800, DIRT = 0x8b4513, GRASS = 0x00c000 },

    -- Relief view (E, or the button while aiming): the ground turns into a
    -- map of its relief, as a golf green read before a putt (see
    -- Petanque/TerrainSurface.hpp). Meters, seconds, colors 0xRRGGBB.
    relief_view = {
        spread_time = 0.45,         -- to spread over the court (from the circle) & back
        hide_grass = true,          -- grass blades hidden while shown
        -- Ramp from the court's lowest point to its highest
        colors = { 0x2c5fa8, 0x40b0a0, 0x9cd65a, 0xf2d14a, 0xe0613b },
        ground_mix = 0.22,          -- share of the ground's look kept under it
        contour = 0.004,            -- height between contour lines
        contour_dark = 0.3,
        -- Grid drifting downhill (faster & bolder where steeper)
        grid = 0.25,                -- spacing
        grid_width = 0.06,          -- share of the spacing
        grid_alpha = 0.7,
        grid_color = 0xffffff,
        flow_gain = 6,              -- m/s per unit of slope
        flow_max = 0.15,            -- m/s (* flow_period: under grid, else it shears)
        flow_period = 1.1,          -- the grid starts over (crossfading) every period
        flat_slope = 0.004,         -- flatter: the grid keeps still
        reveal_edge = 0.8,          -- width of the spreading front
    },

    -- Grass blades on the grass patches (see Petanque/GrassField.hpp). Meters,
    -- radians, colors 0xRRGGBB. Spawn fields apply when the terrain changes
    -- (or grass:rebuild()), the others at once.
    grass = {
        enabled = true,
        -- Spawn: blades per m² at the patch's heart, thinning & shortening
        -- toward its edge over edge_fade (wobbling by edge_noise: tufts).
        -- The planks aren't an edge: blades grow up to border_margin from them.
        density = 550,              -- fewer, bigger blades: readable from the court view
        max_blades = 120000,
        edge_fade = 0.22,
        edge_noise = 0.08,
        border_margin = 0.012,
        height_min = 0.06,
        height_max = 0.11,
        edge_height = 0.45,         -- share of the height at the edge
        width = 0.028,
        -- Clumps (per meter): height +- clump_height (share), colors in patches
        clump_scale = 6,
        clump_height = 0.35,
        -- Uneven patches: a broader noise (per meter) thins the blades out
        -- (patch_holes 0-1: bare spots) & varies their height (share)
        patch_scale = 2.2,
        patch_holes = 0.6,
        patch_height = 0.3,
        -- Shape & wind
        bend = 0.5,                 -- natural curve (up to)
        face_camera = 0.7,          -- 0: random facing, 1: all facing the camera
        lay_angle = 1.35,           -- tilt when fully laid down by a ball
        wind_strength = 0.12,
        wind_speed = 1.3,
        wind_scale = 0.9,           -- gusts per meter
        wind_dir = { 0.8, 0.6 },
        -- Look: a round brush stroke per blade, one of colors jittered per
        -- blade (color_jitter: brightness & warmth), darker toward the base
        -- (base_dark: brightness at the root, up to base_height of the
        -- blade); laid down blades lighter (flat_tint)
        colors = { 0x4f9e33, 0x5cb338, 0x458f3d },
        color_jitter = 0.14,
        base_dark = 0.55,
        base_height = 0.6,
        flat_tint = 0xb3d666,
        flat_tint_amount = 0.35,
        -- Blades under a boule on the ground fade out, within fade_radius of
        -- its radius, gone at fade_inner
        fade_radius = 1.7,          -- (the blades are taller than a boule: cleared around it)
        fade_inner = 0.9,
        -- Trail of the balls: texels per meter, width (share of the ball's
        -- radius), how fast the blades stand back up (per second, 0: never),
        -- how much they're pushed aside from the path
        trail_res = 64,
        trail_radius = 1.05,
        trail_recover = 0.05,
        trail_spread = 0.45,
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
        -- (a loft's own curve first)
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
    -- power, release height (meters, the ball's center), power curve
    -- (missing: throw.curve; higher: finer control of the soft throws)
    lofts = {
        -- (released low: it touches down within a meter or so, before a sand
        -- strip, and rolls from there; full power crosses the court)
        { name = "Roulette",     angle = 3,  max_speed = 9.0,  release_z = 0.12, curve = 1.6 },
        { name = "Demi-portée",  angle = 35, max_speed = 8.5,  release_z = 0.6 },
        { name = "Plombée",      angle = 62, max_speed = 10.0, release_z = 0.8 },
    },

    -- Aim preview: share of the whole path (flight + roll, cut at the first
    -- contact with another ball) shown per loft (index in lofts) and role,
    -- fading out towards its end. Missing: only the line to the landing point.
    -- from_landing: the line to the landing point, then this share of the
    -- roll (landing -> stop) only
    roll_preview = {
        [1] = { pointeur = 1.0, milieu = 0.8 },                     -- roulette
        [2] = { from_landing = true, pointeur = 0.6, milieu = 0.9, tireur = 0.4 },   -- demi-portée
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
    -- Lofts (indices in lofts) a role throws with full precision: the
    -- player's throw lands exactly on the aimed point (no spread)
    -- (the pointeur's aim preview then shows exactly the path thrown)
    role_exact = {
        pointeur = { 1, 2 },    -- roulette, demi-portée
        tireur = { 3 },         -- plombée
        milieu = { 2 },         -- demi-portée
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
        cochonnet_min = 3.5,        -- cochonnet's distance from the circle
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
    -- Between mènes the players switch ends: the court turns 180 degrees
    terrain_swap_sides = true,
    -- Craters & trails cleared at each new mène (false: they stay, turned
    -- with the court)
    terrain_reset_marks = false,
    -- Between mènes (terrain_reset_marks false) the impacts are smudged:
    -- craters & trails blurred over radius (meters), keep of their depth
    -- kept (the relief untouched)
    terrain_rake = {
        enabled = true,
        radius = 0.07,
        keep = 0.65,
    },
    -- Craters & trails heal at this rate (per second, 0: they stay all mène)
    terrain_relax = 0.0,

    -- Teams: 1 is the player's, 2 the AI's. Roles: pointeur (points),
    -- milieu, tireur (shoots). Every player has perks (see perks below), but
    -- only the team leader's apply, to the whole team. The intro draws the
    -- leader at random (`leader = true` here is the default when there is no intro).
    -- grooves: the image of the player's boules' grooves (see textures)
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
        smooth   = { label = "Lisse", desc = "Glisse partout comme sur l'herbe, sans dévier",
                     mods = { ignore_material = true, ignore_as = 3, deflection = 0 } },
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
        hold = 2.5,             -- after everything stopped, before shrinking
        manual_radius = 1.2,    -- opened by the player (V / button): radius seen around the cochonnet
    },

    -- Effects: dead-ball crosses, screen shake, collision particles
    fx = {
        out_mark_size = 0.3,        -- meters: cross on the court where a ball died
        shake = {
            frequency = 8,          -- GL ShakeGenerator noise speed over the shake
            amplitude = 0.06,       -- meters at strength 1 (~4 px on the full court view)
            coch_scale = 0.15,      -- share of it on the cochonnet close-up (much nearer)
            decay = 5,              -- exponential fade over the shake
            duration = 0.35,        -- seconds
            ref_speed = 3,          -- m/s: a border hit this fast shakes at full strength
            min_strength = 0.35,
            carreau = 0.6,          -- strength of the carreau's shake
        },
        -- Collision particles: anchored on the impact in 3D, sized & moving
        -- in pixels (for a 1080 px high view, scaled with it)
        pool_size = 40,             -- particle planes
        gravity = 720,              -- px/s² pulling them down
        drag = 3,                   -- slow-down per second
        hit_min = 0.15,             -- m/s: slower hits (resting contacts) make no particles
        hit_small = 1.2,            -- m/s: below, a "tap"; above, a "hit"
        hit_ref = 4,                -- m/s: a hit this fast is full strength
        carreau_min_speed = 2,      -- m/s: impact needed for a carreau
        carreau_radius = 0.12,      -- m: the shooter stops this close to the impact
        carreau_target_moved = 0.3, -- m: the hit boule went at least this far
        -- Contacts (tap, hit): one color, a few shades of it (jitter:
        -- brightness & warmth, 0-1); the carreau's own colors
        contact_color = 0xfff2a8,
        contact_jitter = 0.12,
        contact_shades = 5,
        carreau_colors = { 0xffcf40, 0x8fd8ff, 0xff9ccf },   -- gold, light blue, pink
        -- Per burst kind: count {min, max} (by strength), shapes (picked at
        -- random: star5, star4, dot), palette, speed (px/s, outward), up
        -- (px/s), size (px), spin (deg/s), life (s), twinkles (white sparkles)
        kinds = {
            tap = { count = { 1, 1 }, shapes = { "dot", "star4" }, palette = "contact",
                speed = 70, up = 40, size = 18, spin = 120, life = 0.45 },
            hit = { count = { 1, 2 }, shapes = { "star5", "star5", "star4", "dot" }, palette = "contact",
                speed = 110, up = 60, size = 30, spin = 220, life = 0.7 },
            carreau = { count = { 6, 6 }, shapes = { "star5", "star5", "star4" }, palette = "carreau",
                speed = 520, up = 220, size = 44, spin = 160, life = 1.1, twinkles = 3 },
        },
    },

    -- Look
    -- Ball images (paths in the assets folder), square & tiling (the left
    -- edge meets the right one, the top the bottom).
    -- A boule: the material (the same for all, tinted by colors.team: white
    -- keeps the image's colors; nil: procedural brushed steel) & its grooves
    -- (rainures) over it (transparent where there is none, not tinted): the
    -- player's (teams[].players[].grooves), else one of the files of
    -- grooves_folder matching grooves_pattern (a Lua pattern, the names with
    -- "blank" skipped): exactly 2 found, one per team, else dealt to the
    -- players in turn; none found: boule_grooves (nil: no grooves).
    -- Cochonnet: one image (nil: procedural wood, colors below)
    textures = {
        boule_material = nil,
        grooves_folder = "petanque",
        grooves_pattern = "^boule_grooves.*%.png$",
        boule_grooves = "petanque/boule_grooves_test.png",
        cochonnet = "petanque/cochonnet_wood.png",
    },
    -- How much the balls' textures wrap around them, 0-1 (see
    -- SceneRenderer:setSphereCurve): 0 flat (the grooves as drawn, straight
    -- lines stay straight), 1 squeezed toward the rim like a real ball.
    -- Tuned live in the grooves test (G, then PageUp / PageDown).
    sphere_curve = { boule = 0, cochonnet = 1 },

    colors = {
        team = { 0x9fb3c8, 0xc9a477 },     -- boules of team 1 & 2 (their material's tint)
        team_hud = { 0x8fd0ff, 0xffb86b },
        team_line = { 0x2c3440, 0x4a3018 },
        cochonnet = 0xd9822b,
        cochonnet_line = 0x8a4a16,
        border = 0x8a5a33,
        border_top = 0xa8744a,
    },
}
