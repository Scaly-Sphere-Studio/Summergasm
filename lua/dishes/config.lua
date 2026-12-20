-- Dishes minigame: tuning. Read by lua/dishes.lua & lua/dishes/*.lua as
-- dishes_config (run in the scene's environment by dsh_require).
--
-- World units: the dish plane (z = 0) is seen view_height units high, the
-- stations lie side by side along x (see stations).

dishes_config = {
    -- Dishes of a round (3 while testing; the game: 10)
    dish_count = 3,
    -- Dish kinds dealt in turn (see dish_types)
    dish_cycle = { "plate", "plate", "bowl", "glass", "plate", "bowl" },

    -- Game modes: characters on screen (1: you alone, the camera slides
    -- between the stations; 2 & 3: split screen, the others are AI helpers)
    -- and the stations each one owns at the start. Character 1 is the player.
    -- in_flight: dishes out of the dirty pile at once (1 player: one, the
    -- camera following it)
    modes = {
        [1] = { roles = { { "wash", "rinse", "dry" } }, in_flight = 1 },
        [2] = { roles = { { "wash", "rinse" }, { "dry" } } },
        [3] = { roles = { { "wash" }, { "rinse" }, { "dry" } } },
    },

    -- Characters (1: the player, the others AI helpers in modes 2 & 3) &
    -- which hand they use: "right" or "left" (the player's can be set
    -- before loading the scene: dishes_player_hand = "left"; L in game)
    -- AI helpers' skill (see ai.lua): speed (world units/s), reaction
    -- before starting a dish (s), new target at least every retarget (s),
    -- scrubbing wiggle (world units, rad/s)
    -- hair & shirt: their chibi's colors, the shirt their sleeve's too
    characters = {
        { name = "Toi", hand = "right", hair = 0x5a3a24, shirt = 0x4f7cc2 },
        { name = "Aide 1", hand = "left", hair = 0xd9a441, shirt = 0x5fae6e,
            ai = { speed = 650, reaction = 0.6, retarget = 0.45, wiggle = 30, wiggle_freq = 16 } },
        { name = "Aide 2", hand = "right", hair = 0x2f2f3a, shirt = 0xd0574b,
            ai = { speed = 560, reaction = 0.8, retarget = 0.5, wiggle = 36, wiggle_freq = 13 } },
    },
    ai_default = { speed = 600, reaction = 0.7, retarget = 0.5, wiggle = 30, wiggle_freq = 15 },

    -- Stations: their center along x, side by side in the same world
    stations = {
        wash  = { x = 0 },
        rinse = { x = 1600 },
        dry   = { x = 3200 },
    },

    camera = {
        fov = 40,
        -- Units seen across the view's height at the dish plane, and at
        -- least across its width (narrow split screen panels: seen from
        -- farther)
        view_height = 820,
        view_width = 760,
    },

    -- Art: files of resources/assets/ (see resources/assets/dishes/README.txt).
    -- nil, or a file not there yet: a placeholder drawn in Lua (textures.lua)
    assets = {
        -- Brush stamps of the painters, per layer: their dark part, on white
        brushes = {},   -- brushes.scrub = "dishes/brush_scrub.png"
        foam_blobs = {},    -- foam_blobs[variant] = "dishes/foam_1.png"
        -- Hands (right ones: a left hand is drawn mirrored)
        hand_sponge = nil,
        hose = nil,
        hand_towel = nil,
        -- Dirt decals (a dish takes one, in turn: stains on transparent,
        -- clipped to its shape), the wet film (see-through, the same)
        dirt = {},      -- dirt = { "dishes/dirt_1.png", "dishes/dirt_2.png" }
        wet = nil,      -- wet = "dishes/wet.png"
        -- sink, rinse_tub, cloth, drop, splash_ring, glint, marker
        misc = {},
        chibi = {},     -- chibi[i] = { awake =, sleep = }
        arms = {},      -- arms[i]: character i's arm & sleeve (the wrist at the top)
    },

    -- Kinds of dishes: one texture each (art, in resources/assets/: any
    -- shape, its alpha the silhouette; see-through for a glass), the dirt &
    -- the wet film added over it by the game. size: its square plane (world
    -- units, default dish_size). No art: a placeholder (plate, bowl, glass;
    -- radius: their disc, share of the half size). A new kind:
    --     fork = { art = "dishes/fork.png", size = 380 },
    -- then add it to dish_cycle.
    dish_size = 460,
    -- Pixels of the painted layers (square)
    texture_size = 512,
    dish_types = {
        plate = { art = nil, radius = 0.96 },
        bowl  = { art = nil, radius = 0.80 },
        glass = { art = nil, radius = 0.58 },
    },
    -- Placeholder dirt decals (when assets.dirt is empty)
    dirt_variants = 3,

    -- Coverage: each dish keeps a grid of cells inside its silhouette, marked
    -- by the strokes (the same ones the painters draw). A layer is done when
    -- this share of the cells is covered.
    coverage = {
        cells = 24,
        -- A cell is in the shape where the art's mean alpha is over this
        -- (low: see-through dishes count), & shrink: its 4 neighbors too
        -- (the brushes' soft edges cover it)
        alpha = 0.05,
        shrink = true,
    },

    -- Station 1: hand & sponge. Scrubbing wipes the dirt off (the clean
    -- dish painted over the dirty one) & leaves foam particles on the dish
    wash = {
        -- Stamp's height in the dish's uv (the painter's radius) & spacing
        -- between stamps (share of the radius)
        brush_radius = 0.17,
        brush_spacing = 0.2,
        -- Cells marked around each stamp (uv): about the brush's dark part
        -- (the bubbles' cluster: ~0.8 of the stamp's height, squeezed to
        -- 0.72 of it across)
        reach = 0.06,
        -- Share of the cells to scrub for the dish to be clean
        done_at = 0.97,
        -- Strokes' color (sRGB 0-1) & how much it shows over the clean dish
        -- (0: only the clean dish where scrubbed)
        color = { 1, 1, 1 },
        ink = 0,
        -- Hand: plane size, height above the dish (toward the camera)
        hand_size = 300,
        hand_z = 60,
        -- Arm: from the wrist toward this angle (degrees, 0: right, y up;
        -- mirrored for a left hand),
        -- its width & the sleeve's (share of the hand's size: the sprite's
        -- wrist is 0.4 of its half size wide), where the sleeve starts along
        -- it (world units)
        arm_angle = -55,
        arm_width = 0.2,
        sleeve_width = 0.27,
        sleeve_from = 90,
        -- Seconds: dish sliding in / out, pause once clean
        slide_in = 0.45,
        slide_out = 0.4,
        done_pause = 0.35,
        -- How far the dishes slide from / to (world units, along x: out
        -- of view, the dirt left is cleared there)
        slide_dist = 1100,
    },

    -- Foam particles the sponge leaves on the dish (see foam.lua)
    foam = {
        -- One every this many cells newly cleaned (see coverage: a plate
        -- has ~380, a glass ~140), never more than max per dish
        cells_per_blob = 4,
        max = 120,
        -- Scattered around the sponge (uv), size (world units)
        scatter = 0.06,
        size_min = 55,
        size_max = 105,
        variants = 4,
        -- Seconds to pop in; breathing (share of the size, radians/s)
        pop_time = 0.25,
        breathe = 0.04,
        breathe_speed = 2.2,
        -- Seconds to vanish once washed away (the hose) & how fast the
        -- water pushes it off (uv per second, at first)
        wash_time = 0.45,
        wash_push = 0.9,
    },

    -- Station 2: the hose. Held down, the water hits under the cursor: it
    -- washes the foam away & wets the dish (its wet layer). Done once every
    -- foam particle is washed away.
    rinse = {
        -- Wet layer's stamp (uv) & spacing (share of the radius), cells
        -- marked around each stamp (uv)
        brush_radius = 0.32,
        brush_spacing = 0.2,
        reach = 0.11,
        -- Foam washed away within this radius of the water (uv)
        foam_radius = 0.13,
        -- Gun: plane size, height above the dish; the nozzle's tip is
        -- placed this far from the water's impact (world units, on screen:
        -- the gun right of the cursor, left of it for a left hand)
        hose_size = 260,
        hose_z = 90,
        nozzle_dx = 120,
        nozzle_dy = 40,
        -- Arm & hose: from the wrist & the grip, toward these angles
        -- (degrees), widths (share of the gun's size), the sleeve's start
        arm_angle = -40,
        arm_width = 0.15,
        sleeve_width = 0.21,
        sleeve_from = 110,
        hose_angle = -75,
        hose_width = 0.065,
        -- Stream's width (world units)
        stream_width = 26,
        -- Seconds: dish sliding in from the wash / out, pause once rinsed
        slide_in = 0.6,
        slide_out = 0.4,
        done_pause = 0.4,
        slide_dist = 900,
    },

    -- Station 3: the towel. Held down over the wet dish (on a cloth), the
    -- towel dries it (its dry layer); at done_at the dish slides out, put
    -- away.
    dry = {
        -- Dry layer's stamp (uv), spacing, cells marked around each stamp
        brush_radius = 0.26,
        brush_spacing = 0.2,
        reach = 0.085,
        done_at = 0.97,
        -- Hand & towel (as the wash's hand)
        hand_size = 320,
        hand_z = 60,
        arm_angle = -55,
        arm_width = 0.19,
        sleeve_width = 0.26,
        sleeve_from = 90,
        -- Seconds: sliding in from the rinse / out, pause once dry
        slide_in = 0.6,
        slide_out = 0.4,
        done_pause = 0.35,
        slide_dist = 900,
    },

    -- Water particles (see splash.lua): droplets bursting from the impact,
    -- rings spreading on the dish
    splash = {
        pool = 160,
        drops_per_second = 70,
        drop_speed_min = 120,
        drop_speed_max = 420,
        drop_life_min = 0.3,
        drop_life_max = 0.65,
        drop_size_min = 7,
        drop_size_max = 16,
        ring_every = 0.12,
        ring_life = 0.4,
        ring_size = 130,
    },

    -- Arms (one texture per character, see dsh_tex.arm): drawn this long
    -- from the wrist (world units: off the screen), the forearm's share of
    -- it before the sleeve (placeholders)
    arm_length = 1400,
    arm_skin = 0.07,

    -- Progress piles (see hud.lua), pixels: icons' size, squashed (seen at
    -- an angle), height between two in a pile, x jitter, distance from the
    -- window's sides & bottom; seconds flying off / dropping in
    hud = {
        icon_size = 120,
        squash = 0.5,
        step = 14,
        jitter = 4,
        margin = 120,
        bottom = 150,
        fly_time = 0.45,
        drop_time = 0.35,
        drop_height = 140,
        -- Piles between the split screen panels (dishes handed over):
        -- icons' size (their bottom: as the other piles', bottom)
        queue_icon = 80,
        -- On them: bubbles per foamy dish; a wet one's glint & drip
        -- (seconds between two)
        queue_bubbles = 4,
        glint_every = 2.2,
        drip_every = 1.6,
    },

    -- Role bar (split screen, see chibi.lua): a chibi under each panel, its
    -- size & bottom (pixels); dropped on another, the two swap stations.
    -- Asleep after sleep_after seconds with nothing to do. Panels slide
    -- to their new place in swap_time seconds.
    chibi = {
        size = 120,
        bottom = 18,
        lift = 1.15,
        sleep_after = 0.8,
        swap_time = 0.5,
        marker_size = 34,
    },

    -- Sound effects (see sounds.lua): files of folder (relative to
    -- resources/sounds/), each sound one of its files at random, its volume
    -- (0-100); continuous ones (scrub, spray, towel) a grain every `every`
    -- seconds while it lasts (about a grain's length: no overlapping). The helpers' stations: helper_volume times
    -- quieter. Scrubbing & wiping only sound with the hand moving faster
    -- than move_speed (world units/s); pops at most every pop_gap seconds.
    sounds = {
        folder = "../assets/dishes/sounds/",
        -- Every sound's volume times this (the whole minigame's level)
        master = 0.1,
        helper_volume = 0.4,
        move_speed = 120,
        pop_gap = 0.16,
        list = {
            scrub  = { files = { "scrub_1.wav", "scrub_2.wav", "scrub_3.wav" }, volume = 70, every = 0.19 },
            spray  = { files = { "spray_1.wav", "spray_2.wav", "spray_3.wav" }, volume = 55, every = 0.22 },
            splash = { files = { "splash.wav" }, volume = 70 },
            towel  = { files = { "towel_1.wav", "towel_2.wav", "towel_3.wav" }, volume = 60, every = 0.15 },
            pop    = { files = { "pop_1.wav", "pop_2.wav", "pop_3.wav" }, volume = 45 },
            slide  = { files = { "slide.wav" }, volume = 45 },
            clink  = { files = { "clink.wav" }, volume = 80 },
            done   = { files = { "done.wav" }, volume = 65 },
            finish = { files = { "finish.wav" }, volume = 80 },
            pick   = { files = { "pick.wav" }, volume = 60 },
            drop   = { files = { "drop.wav" }, volume = 55 },
            swap   = { files = { "swap.wav" }, volume = 70 },
        },
    },

    -- Finish popup (see finish.lua): shown delay seconds after the last
    -- dish, popping in over pop_time; the game dimmed under it (alpha); its
    -- card's & button's size (pixels)
    finish = {
        delay = 0.9,
        pop_time = 0.35,
        dim = 0.45,
        width = 720,
        height = 460,
        button_width = 260,
        button_height = 70,
    },

    -- Camera sliding from one station to the next (1 player), seconds
    view = {
        slide_time = 0.7,
    },

    colors = {
        skin = 0xf1c3a0,
        sleeve = 0x4f7cc2,
        hose = 0x3c9a4e,
        wall_top = 0xbfe3e0,
        wall_bottom = 0x8fc9c4,
        counter = 0xe9dcc6,
        sink = 0x9aa9b2,
        sink_inner = 0x7d8d97,
        water = 0xa9d4e6,
    },
}
