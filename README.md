# Summergasm

Scenes are Lua scripts (`resources/lua/*.lua`) driving the SSS libraries
(`GL`, `TR`, `Audio`) plus the game's own bindings, listed below.

## Resources folder setup

`resources/` is not part of this repository: it lives on the shared folder
`\\192.168.1.242\Summergasm_res` (mapped as `Z:`) and is reached through a
directory symlink at the repo root. The game loads everything from
`<repo>/resources/` at runtime (see [src/main.cpp](src/main.cpp)), and the
`.vcxproj` items point there too, so the link must exist before building or
running.

From an **elevated** `cmd` (or with Windows Developer Mode on), in the repo root:

```bat
mklink /D resources \\192.168.1.242\Summergasm_res
```

- Target the UNC path, not `Z:\`: mapped drives are per logon session, so an
  elevated prompt doesn't see `Z:`, and a link to `Z:\` breaks for any
  process that doesn't have the mapping.
- A junction (`mklink /J`) can't point to a network share, use `/D`.
- Windows must allow local → remote symlinks. Check with
  `fsutil behavior query SymlinkEvaluation`, and if disabled enable it (admin):
  `fsutil behavior set SymlinkEvaluation L2R:1`.
- The share must grant read/write access to your Windows account (edit assets,
  Lua and shaders in place). Mount it with saved credentials so it is
  available after a reboot:
  `net use Z: \\192.168.1.242\Summergasm_res /persistent:yes`.
- `resources` is git-ignored: changes to resources are shared through the
  network folder, not committed.

## Where things are declared

| What | Where | How to add / edit |
|---|---|---|
| Global functions bound from C++ (`load_scene`, `dialog`, `focus`, `play_sound`…) | [src/mylua.cpp](src/mylua.cpp), `setup_lua()` | `lua["name"] = [](...) { ... };` then add a line to `lua_commands_help` (same file, above `mylua_focus`) so `help()` shows its arguments |
| Usertypes & tables bound from C++ (`SceneRenderer`, `PointLight`, `FoldingMap`, `Dialog`, `vec2`, `signals`, `game`) | [src/mylua.cpp](src/mylua.cpp), `setup_lua()` | `usertype["member"] = &Class::member;` |
| Console aliases (`h`, `?`, `ls`, `us`, `rs`, `m`) | [src/imgui/console.cpp](src/imgui/console.cpp), `ConsoleMemory::pushCmd()` | Add the alias to `alias_regex` **and** to the `if / else` chain below it |
| SSS libraries (`GL`, `TR`, `Audio`, `vec3`, `RGBA`…) | [src/setup_lua.cpp](src/setup_lua.cpp) → `SSS::*::lua_setup_*()` | Bound in the SSS repositories (installed through vcpkg) |
| Global Lua helpers | [resources/lua/model_functions.lua](resources/lua/model_functions.lua) | Plain `function name (args)` |
| Startup (windows, cameras, first scene) | [resources/lua/global_setup.lua](resources/lua/global_setup.lua) | Run once by `setup_lua()` |
| Scene-local helpers | The scene's own script, e.g. [menu.lua](resources/lua/menu.lua) | Only visible in that scene's environment |

Conventions:
- Scene names are given without `.lua` (`load_scene("train")`).
- C++-bound functions return `true` on success.
- Loading / unloading scenes, sounds and musics requested while the scenes
  run are deferred to the end of the frame.
- Arguments in `[brackets]` are optional. `[on]` arguments toggle the value
  when omitted, and the function returns the new value.

## Console aliases

Typed in the in-game console. Quotes around the argument are optional.

| Alias | Runs | Description |
|---|---|---|
| `h`, `?`, `help` `[filter]` | `help([filter])` | List commands & Lua functions |
| `ls` | `list_scenes()` | List scenes & which are running |
| `ls <scene>` | `load_scene("<scene>")` | Load a scene |
| `us [scene]` | `unload_scene(["<scene>"])` | Unload a scene, default: the current one |
| `rs [scene]` | `reload_scene(["<scene>"])` | Reload a scene, default: the current one |
| `m`, `menu` | `menu()` | Return to the menu (also the Escape key) |

## Global variables

| Name | Description |
|---|---|
| `dt` | Seconds since the previous frame (capped at 0.1) |
| `time` | Seconds since the first frame |
| `scenes` | Running scenes' environments, by name (`scenes.train`) |
| `window`, `ui_window` | Main & UI windows, created by `global_setup.lua` |
| `filename` | *(per scene)* The scene's script name |
| `is_loading`, `is_running`, `is_unloading` | *(per scene)* Scene state: scripts run every frame, use these to set up and clean up |

## Functions

### Scenes & console

| Function | Arguments | Description |
|---|---|---|
| `help` | `[filter]` | List commands & Lua functions whose name contains `filter` |
| `file_script` | `path` | Run `lua/<path>.lua` (versioned with the game) or `resources/lua/<path>.lua` once |
| `script_path` | `name` | Full path of `lua/<name>.lua` or `resources/lua/<name>.lua`, e.g. `loadfile(script_path("petanque/rules"), "t", _ENV)` to run a module in a scene's environment |
| `load_scene` | `scene_name, [options]` | Load & run a scene, unloads the menu. `options.transition`: see [Transitions](#transitions) |
| `unload_scene` | `[scene_name]` | Unload a scene, default: the current one |
| `reload_scene` | `[scene_name]` | Reload a scene if its script compiles, default: the current one |
| `auto_reload` | `[on]` | Reload the current scene when its file changes (if it compiles). On by default |
| `list_scenes` | | List scenes & which are running |
| `list_assets` | `folder` | Sorted file names in `resources/assets/<folder>`, empty if missing |
| `menu` | `[options]` | Unload every scene & return to the menu (same options as `load_scene`) |
| `console_set_env` | `scene_name` | Run console commands in a running scene's environment |
| `console_reset_env` | | Run console commands in the global environment |

Scenes are looked up in `lua/` (scripts versioned in this repository, e.g. the pétanque minigame) before `resources/lua/` (shared resources); both are registered at start.

#### Input, camera & dev helpers

| Function | Arguments | Description |
|---|---|---|
| `get_scroll` | | Mouse wheel scrolled this frame (positive: up) |
| `cursor_on_plane` | `camera, cx, cy, w, h, point, normal` | World point `x, y, z` under the cursor (window pixels) on the plane through `point` facing `normal` (`vec3`), `nil` if none |
| `world_to_screen` | `camera, pos, w, h` | Window pixels `x, y` (y down) of a world point, `nil` behind the camera |
| `set_camera_rotation` / `get_camera_rotation` | `camera, pitch, yaw` / `camera` | Camera angles in degrees (`camera.rotation` is mis-bound in SSS::GL) |
| `texture_set_repeat` | `texture, on` | Repeat (wrap) the texture instead of clamping it |
| `texture_size` | `texture` | Its width & height in pixels (`0, 0` while it loads) |
| `texture_alpha_grid` | `texture, n, [threshold = 0.05]` | The texture's shape as `n` x `n` cells, rows from the top: `{ [j * n + i + 1] = mean alpha > threshold }`, `nil` while it isn't loaded |
| `texture_save_png` | `texture, path, [flip]` | Write the texture's first frame as a PNG (read back from the GPU: generated textures too), folders created. `flip`: upside down |
| `screenshot` | | Save the next frame in `screenshots/` (like F10) |
| `quit` | | Close the game |

Dev environment variables: `SUMMERGASM_LUA=<code>` runs once after `global_setup.lua`, then `SUMMERGASM_SCENE=<name>` loads that scene, e.g. `SUMMERGASM_LUA="petanque_autotest='m1'" SUMMERGASM_SCENE=petanque` runs the pétanque scene's scripted checks ([lua/petanque/autotest.lua](lua/petanque/autotest.lua)).

### Transitions

Each transition is a Lua script in [resources/lua/transitions/](resources/lua/transitions/), named after its file (`circle_out.lua` → `"circle_out"`). Scripts are loaded when they are new or saved (hot reload; a script that fails keeps its previous version). The engine is [src/Transition.cpp](src/Transition.cpp). The **Transitions** section of the settings (ImGui) launches and scrubs each one, without switching scene.

A script returns a table. Its `kind` decides how it plays:
- **single**: the scene is drawn behind, the transition covers the screen in front of it. The scene switch (`on_midpoint`) happens at `midpoint` (default `0.5`), while covered, then the screen is revealed. Written as **layers** (below), or as a GLSL **shader** for effects the layers can't express.
- **dual**: the new scene is drawn, the previous frame is available to the layers (`fill = { previous = true }`) or to a shader. `on_midpoint` runs at the first frame.

```lua
-- resources/lua/transitions/circle_out.lua
return {
    label = "Circle out",          -- name in the panel (default: file name)
    kind = "single",               -- "single" or "dual"
    duration = 1.2,                -- seconds, default 1
    midpoint = 0.5,                -- single: progress of the scene switch
    color = 0x000000,              -- default cover color, the call's color overrides it
    layers = {
        { shape = "circle", radius = function(x) return 1.3 * transition_cover(x) end },
    },
}
```

#### Layers

Layers are drawn in order over the scene. A layer is a **field** (its coverage, 0 to 1) × its optional **mask** (another field), filled with its **fill**.

Units: the screen's height is `1`, the origin is its center (`x` in `[-aspect/2, aspect/2]`, `y` in `[-0.5, 0.5]`). Every number can be a constant or a `function(x, aspect)`, where `x` in `[0, 1]` is the progress of the transition (the slider) and `aspect` the screen's width / height. Helpers: `transition_cover(x)` is the cover-then-reveal curve (0, then 1 at the midpoint, then 0), `transition_smooth(x)` is a smoothstep, `corner_radius(aspect)` the radius reaching the screen's farthest corner.

| `shape` | Coverage | Parameters |
|---|---|---|
| `"full"` (default) | everywhere | |
| `"circle"` | SDF circle | `x`, `y`, `radius` |
| `"box"` | SDF box, rounded | `x`, `y`, `width`, `height`, `round` (corner radius), `rotation` |
| `"ring"` | SDF ring | `x`, `y`, `radius`, `thickness` |
| `"diamond"` | SDF diamond (`abs(x) + abs(y)`) | `x`, `y`, `radius` |
| `"heart"` | implicit heart | `x`, `y`, `radius` (scale) |
| `"ramp"` | gradient wipe: covered before `offset`, along `angle` (`0`: from the left) | `angle`, `offset` |
| `"noise"` | random cells (1/256 of the screen), covered below `threshold` | `threshold` |
| `"texture"` | luma of `texture`, covered below `threshold` | `texture`, `threshold` |

All fields also take `softness` (edge width, default `0.05`), `invert = true` (covers the outside), and `rotation` for the SDFs. `threshold` is in `[0, 1]`. Layers take `shape`, the parameters and `invert` directly, and `mask = { ... }` (a field) multiplies their coverage. `blend` (layer key): `"paint"` (default) fills the coverage; `"subtract"` cuts the paint of the layers below it, and `"intersect"` keeps only the paint inside its coverage (both paint nothing themselves, so their fill is unused). Their fill:

| Key | Description |
|---|---|
| `fill = { color = ... }` | `0xRRGGBB`, or a `function(x)` returning one. Default: the cover color |
| `fill = { gradient = { 0x..., 0x... }, angle = ... }` | 2 to 4 colors, spread evenly along `angle` across the screen |
| `fill = { texture = "file.png" }` | File of `resources/assets/transitions/`, stretched over the screen (its alpha counts) |
| `fill = { previous = true, shift_x = ..., shift_y = ... }` | Dual transitions: the previous frame (the old scene), shifted by a uv offset. Not for single ones |
| `opacity` | Number or `function(x, aspect)`, default `1` |

Scene motion, script keys (uv units, applied to the scene drawn behind the layers): `scene_x`, `scene_y` shift it, `wave` is the amplitude of a horizontal wobble.

Limits: 16 layers, 4 distinct textures per transition.

```lua
-- Texture revealed by a gradient wipe, the texture is a mask-affected fill
layers = {
    {
        fill = { texture = "clouds.png" },
        mask = { shape = "ramp", angle = 0, offset = function(x) return -1.0 + 2.0 * x end, softness = 0.1 },
    },
}
-- Dissolve: random cells, the threshold follows the cover
layers = { { shape = "noise", threshold = function(x) return 1.1 * transition_cover(x) - 0.05 end } }
```

All the scripts in the repository are layered, see each file for an example (`anime_slash`, `pokemon_lines` and `seam_slide` show per-band timing, texture-free layers and scene motion).

#### Shaders

For what layers can't express, a script can give a `shader` instead of `layers`. It defines `vec3 transition(vec2 uv, vec2 p)` (`uv` in [0,1], `p` centered and aspect corrected). It can use:

| Name | Description |
|---|---|
| `scene(uv)`, `old(uv)` | Color of the new frame, of the previous frame (the dual ones) |
| `covered(base, color, m)` | Single: mixes `color` over `base` with coverage `m` (1: covered). Full cover at the end of the cover phase |
| `maskValue(uv)`, `u_HasMask` | Mask file of the options, `1` when it is loaded |
| `u_Cover` | Single: coverage (cover then reveal). Dual: progress (0 old, 1 new) |
| `u_Color`, `u_Palette[4]`, `u_PaletteCount`, `u_Strips`, `u_Softness`, `u_Angle`, `u_Aspect` | Options of the call, or the script's defaults |
| `maxRadius()`, `stripeProgress(i, cover)`, `hash1`, `hash2`, `smooth01`, `PI` | Helpers |

No script uses a shader anymore. A script gives either `layers` or `shader`, not both.

#### Playing

| Function | Arguments | Description |
|---|---|---|
| `transition` | `name, [duration, options]` | Play a transition (default 1 s). Returns `true` if it exists |
| `transition_stop` | | Stop the running transition, its callbacks are not called |
| `list_transitions` | | List the transitions, dual ones marked `(dual)` |
| `transition_cover` | `x` | Cover-then-reveal curve for layers, see above |
| `transition_smooth` | `x` | Smoothstep of `x`, clamped to `[0, 1]` |

`options` table of `transition()`, `load_scene()` and `menu()` (all optional):

| Key | Used by | Description |
|---|---|---|
| `color` | all | `0xRRGGBB`, the cover color (default: the script's) |
| `on_midpoint`, `on_done` | all | Functions called at the midpoint & at the end |
| `palette` | shaders | Up to 4 `0xRRGGBB` colors, anime transitions |
| `strips` | shaders | Number of strips (`pokemon_lines`, `anime_slash`), default 12 |
| `softness` | shaders | Edge softness, default `0.05` |
| `angle` | shaders | Radians, seams & slashes (`0`: vertical seam) |
| `mask` | shaders | File of `resources/assets/transitions/` |

```lua
transition("circle_out", 0.8, { color = 0x000000 })
load_scene("beach", { transition = "anime_rings", duration = 1.2, palette = { 0xff5a5a, 0xffd23f } })
load_scene("train", { transition = "crossfade", duration = 0.6 })
```

### Audio

File names are relative to the sounds / musics folders (absolute paths are kept).

| Function | Arguments | Description |
|---|---|---|
| `play_sound` | `file, [volume = 100]` | Play a sound, sounds overlap freely |
| `play_music` | `file, [loop = true], [fade]` | Crossfade to a music, only one plays at a time |
| `stop_music` | `[fade]` | Fade the music out |

### Dialog & display settings

| Function | Arguments | Description |
|---|---|---|
| `dialog` | `name` | Play `resources/dialogs/<name>[.rpy\|.txt]` (or a direct path) over the current scene, replacing the previous one. Returns the `Dialog` |
| `debug_mouths` | `[on]` | Show each character's mouth & direction used by the speech bubble tails. Reloads `resources/characters/*.json` |
| `dialog_tails` | `[on]` | Draw the speech bubble tails. Saved in `settings.ini` |
| `grey_characters` | `[on]` | Draw the characters not talking in black & white. Saved in `settings.ini` |

### Depth of field

Apply to every `SceneRenderer` of the window and print their focus band.
Distances are from the camera.

| Function | Arguments | Description |
|---|---|---|
| `dof` | `[on]` | Toggle depth of field |
| `focus` | `[distance, band_width]` | Sharp band centered on `distance` (width kept if omitted), prints it without argument. `focus(0, 0)`: all blurred |
| `focus_near` | `distance` | Near end of the sharp band (pushes the far one if needed) |
| `focus_far` | `distance` | Far end of the sharp band (pushes the near one if needed). `focus_near(0) focus_far(math.huge)`: all sharp |
| `focus_move` | `delta` | Move the sharp band, away from the camera if positive |

### Material editor

Script-based shader graphs compiled to GLSL, previewed in their own window.
Language, nodes & standalone app: [material_editor/README.md](material_editor/README.md).

| Function | Arguments | Description |
|---|---|---|
| `material_editor` | `[name]` | Open `material_editor/materials/<name>.sgm` (or a path), default: `card_burn` |
| `material_editor_new` | `name, [template]` | Create `materials/<name>.sgm` from a template (`blank`, `unlit`, `lit`, `dissolve`) & open it |
| `material_editor_on_compiled` | `[function(name, shader, uniforms)]` | Called after each successful compile with the `GL.Shaders` & the uniform of each param / texture. No argument: removes it |
| `material_editor_close` | | Close the editor window |

#### `MaterialTexture`

A material drawn into a texture each frame, to show on a plane (see [inc/MaterialTexture.hpp](inc/MaterialTexture.hpp), used by [kettle.lua](resources/lua/kettle.lua)). `Geometry.uv` covers the texture like a card. The file & its imports are hot reloaded when saved (the last good version stays if a compile fails).

| Member | Arguments | Description |
|---|---|---|
| `MaterialTexture.new` | `name, width, height` | `material_editor/materials/<name>.sgm` (or a path), texture size in pixels |
| `.texture` | *read-only* | The result, e.g. `GL.Plane.new(m.texture)` |
| `:update` | `dt` | Advance the time, reload if saved, draw. Call it every frame |
| `:render` | | Draw without advancing the time |
| `:set` | `name, value` | A param: number, bool, `vec2` or `vec3` (colors). `false` if unknown |
| `:get` / `:getVector` | `name` | Current value: number / `x, y, z, w` |
| `:reset` / `:has` | `name` | Back to the default / the param exists |
| `.params` | *read-only* | Param names |
| `:setTexture` | `name, [texture]` | Replace a texture of the material, `nil`: back to its file |
| `.time`, `.speed` | number | `Geometry.time` & its rate |
| `.auto_reload` | bool | Reload when saved (default `true`) |
| `:reload` | | Compile again, `false` on errors |
| `.ready`, `.errors` | *read-only* | A version is drawable, errors of the last compile |

### `SubScene`

A scene drawn into a texture instead of the window, to show inside other scenes, clipped by a mask (see [inc/SubScene.hpp](inc/SubScene.hpp)). Its renderers are added to it instead of to the window. Lit `SceneRenderer`s are drawn with the subscene's aspect ratio; plain `GL.PlaneRenderer`s keep the window's. [kettle.lua](resources/lua/kettle.lua) is one: standalone it fills the window, a host scene shows it with `scenes.kettle.kettle_set_embedded(true)` and `scenes.kettle.kettle_view.texture` (see the top of the script).

| Member | Arguments | Description |
|---|---|---|
| `SubScene.new` | `width, height` | Pixels of the target |
| `.texture` | *read-only* | The masked result, e.g. `GL.Plane.new(sub.texture)`. Kept when resized |
| `:resize` | `width, height` | New size, the planes showing it follow |
| `.width`, `.height` | *read-only* | |
| `:addRenderer` / `:removeRenderer` / `:clearRenderers` | `renderer` | Renderers drawn into it, in order |
| `:setMask` | `[texture \| path]` | Stretched over the target: white & opaque shows, black or transparent hides. `nil`: no mask |
| `.mask_invert` | bool | Shows what the mask hides |
| `:setClearColor` | `r, g, b, [a = 1]` | Cleared to before drawing, transparent by default |
| `:render` | | Draws the renderers & applies the mask. Every frame, from the scene's script |

### Game state (`game`)

Values kept for the whole game and saved with it: strings, integers or booleans.

| Function / field | Arguments | Description |
|---|---|---|
| `game.vars` | | Read & write values by name (`game.vars.met_alex = true`), `nil` erases one, `pairs(game.vars)` iterates on a copy |
| `game.save` | `[name = "save"]` | Save the values in `saves/<name>.json`. `false` on error |
| `game.load` | `[name = "save"]` | Load the values of `saves/<name>.json`. `false` on error or missing save |
| `game.reset` | | Erase every value |

### Signals (`signals`)

Signals sent by the Ren'Py dialog scripts (`background`, `music`, `sound`, or any name).
Handlers run from the latest registered to the first, until one returns `true`.

| Function | Arguments | Description |
|---|---|---|
| `signals.on` | `name, handler` | Register `handler(name, ...)` for a signal (`"*"`: every one). Returns an id. A scene must remove its handlers when it unloads |
| `signals.off` | `id` | Remove a handler |

### `Dialog`

Ren'Py dialog node, see [inc/Dialog.hpp](inc/Dialog.hpp) & [dialog.lua](resources/lua/dialog.lua).
Started dialogs are updated by the main loop.

| Member | Arguments | Description |
|---|---|---|
| `Dialog.new` | `[name]` | New node, starts the conversation at once if given a name |
| `:start` | `name` | Start a conversation (`.rpy` / `.txt`), images relative to `resources/assets/` |
| `:stop` | | End the conversation & destroy its UI, settings kept |
| `:hide` / `:show` | | Stop / resume drawing, the story waits while hidden |
| `.active` | *read-only* | A conversation is loaded, hidden or not |
| `.hidden` | *read-only* | Hidden by `hide()` |
| `.visible` | *read-only* | Active and not hidden: it takes the inputs |
| `.log_open` | *read-only* | The log is open |
| `.end_text` | string | Shown on the story's End step (TR markup) until confirmed. Empty: finishes on the last line |
| `.show_characters`, `.show_box`, `.show_choices`, `.show_controls` | bool | Show each part of the UI |
| `.background_image` | *read-only* | Current image path, or `nil` |
| `.background_color` | *read-only* | Current `0xRRGGBB` color, or `nil` |
| `.on_finished` | *write-only* `function ()` or `nil` | Called once the conversation is over |
| `.on_signal` | *write-only* `function (name, ...)` or `nil` | This dialog's own signal handler, called before `signals`'. Returns `true` when handled |

### `SceneRenderer`

Whole 3D scene of planes seen through a perspective camera, with scroll
layers, point lights, shadows and depth of field. See
[inc/SceneRenderer.hpp](inc/SceneRenderer.hpp). Also has every `GL.PlaneRenderer` member.
Colors are sRGB `vec3`.

| Member | Arguments | Description |
|---|---|---|
| `SceneRenderer.new` | `[camera]` | New renderer |
| `:addPlane` | `plane` | Add a plane |
| `:removePlane` | `plane` | Remove a plane, and forget its settings below |
| `:setSphere` / `:getSphere` | `plane, on` / `plane` | Draw the plane's disc as a ball facing the camera (shared by every renderer) |
| `:setRoll` | `plane, dir, speed` | Rolling as a texture effect: the texture slides along `dir` (`vec2`, texture space) at `speed` texture widths per second (the texture must repeat) |
| `:getRollOffset` / `:resetRoll` | `plane` | Current texture offset / back to none |
| `:addScrollLayer` | `{ planes }` | Add the planes as a scroll layer: tiles lined up along x from x = 0, scrolling & wrapping together |
| `:clearScrollLayers` | | Stop scrolling all layers (their planes stay) |
| `.scroll_layer_count` | *read-only* | Number of scroll layers |
| `.scroll_speed` | number | World units per second, the same for every layer |
| `:play` / `:pause` / `:toggle` | | Scrolling |
| `.is_playing` | *read-only* | Scrolling is playing |
| `.depth_sort` | bool | Sort planes back to front before each render |
| `.lighting` | bool | Off: unlit |
| `.opaque_cutoff` | number | Texels at least this opaque are drawn in the opaque pass |
| `.ambient` | `vec3` | White: planes look unlit when there is no light |
| `.lights` | | The `PointLight`s |
| `:addLight` / `:removeLight` | `light` | Add / remove a `PointLight` |
| `.shadows` | bool | Off: no light casts shadows |
| `.shadow_map_size` | int | Each light's shadow map size, in texels |
| `.shadow_fit_margin` | number | Shadow maps cover the camera's view enlarged by this ratio |
| `.depth_of_field` | bool | Blur planes outside the focus band (lit planes only) |
| `.focus_blur` | number | Blur at infinity behind the band, in pixels |
| `.focus_max_blur` | number | Maximum blur in front of the band, in pixels |
| `.focus_transition` | number | Seconds for the band to move to a new one |
| `:setFocus` | `distance, band_width` | Band centered on `distance` |
| `:moveFocus` | `delta` | Move the band, away from the camera if positive |
| `:setFocusNear` / `:setFocusFar` | `distance` | Set one end, pushing the other if needed |
| `.focus_near`, `.focus_far`, `.focus_distance`, `.focus_band_width` | *read-only* | Band set |
| `:setBlurClamp` / `:getBlurClamp` | `plane, [clamp]` | Keep the blur inside the plane (default: scroll layer tiles only) |
| `.normal_map_y_down` | bool | Normal maps are green down (default: OpenGL, up) |
| `:setNormalMap` / `:getNormalMap` | `plane, [texture \| path \| nil]` | Plane's normal map |
| `:setLightingFactor` / `:getLightingFactor` | `plane, [factor]` | 0: unlit (e.g. a sky), 1: fully lit (default) |
| `:setCastShadow` / `:getCastShadow` | `plane, [cast]` | The plane casts shadows (default: true) |
| `:setShadowTransmission` / `:getShadowTransmission` | `plane, [transmission]` | Light going through, tinted: 0 opaque (default), 1 colored glass |
| `:setEmissiveMap` / `:getEmissiveMap` | `plane, [texture \| path \| nil]` | Added after lighting, not shadowed |
| `:setEmissiveColor` / `:getEmissiveColor` | `plane, [color]` | White by default |
| `:setEmissiveIntensity` / `:getEmissiveIntensity` | `plane, [intensity]` | 1 by default |
| `:addGradient` | `{ { t, 0xRRGGBB \| vec3, [alpha], [ease] }, ... }` | New gradient map (a row of the 256x256 atlas, sRGB), returns its index (-1: full). `ease`: `"Linear"`, `"SineEaseIn"`, `"QuadEaseInOut"`... from that stop to the next |
| `:setGradientStops` | `index, stops` | Replace a gradient |
| `:clearGradients` | | Remove every gradient |
| `.gradient_count` | *read-only* | Number of gradients |
| `:setGradient` / `:getGradient` | `plane, [index \| nil]` | The texture's luminance (0 black .. 1 white) picks the gradient's color, alpha multiplied. -1: none (default) |
| `:setCausticsMap` / `:getCausticsMap` | `plane, [texture \| path \| nil]` | Tiled caustics added after lighting, two scrolling copies combined. Set to repeat |
| `:setCausticsColor` / `:getCausticsColor` | `plane, [color]` | White by default |
| `:setCausticsIntensity` / `:getCausticsIntensity` | `plane, [intensity]` | 1 by default |
| `:setCausticsTile` / `:getCausticsTile` | `plane, [tile]` | World size of a tile, 100 by default |
| `:setCausticsWaterline` / `:getCausticsWaterline` | `plane, [water_y, fade]` | Full at the waterline (world y, 0), fading out over `fade` world units above it (100), none below |
| `.caustics_speed` | number | Tiles per second, for every plane |
| `:addMesh` / `:removeMesh` | `mesh` | Add / remove a `FoldingMap`: opaque, lit only, casts shadows |

### `FoldingMap`

Paper map mesh, 5 columns by 2 rows, folded like a city map: accordion folded
along its vertical lines, then in half along the center line (top half behind,
around a rounded crease). Column 0 stays in place: folded, the bottom left
panel's front is on top. Lies in its local xy plane, centered on the origin,
front toward +z. See [inc/FoldingMap.hpp](inc/FoldingMap.hpp). Also has
`.translation`, `.rotation`, `.scaling` (as planes).

| Member | Arguments | Description |
|---|---|---|
| `FoldingMap.new` | `front, back, width, height` | Textures (`back` can be `nil`: the front one, mirrored) or image paths in the assets folder |
| `.half_fold` | number | 0 flat .. 1 folded in half. Fold it only with the accordion closed |
| `.accordion` | number | 0 flat .. 1 closed |
| `.bend` | number | Bulge of the paper, toward the front, in local units (0 flat). Most at the center line || `.thickness` | number | Distance between the folded layers (1.5) |
| `.crease_radius` | number | Innermost layer's radius around the crease (3) |
| `.width`, `.height` | *read-only* | Local size |
| `.front`, `.back` | `GL.Texture` | Back faces show the back texture mirrored along x (the sheet turned over) |
| `.shade` | `GL.Texture` | Multiplied over the front texture only, under the layers (e.g. shadows: white is none). Layers and characters stay unshaded |
| `.hidden`, `.cast_shadow` | bool | |
| `:getBounds` | | `min, max` (`vec3`): local bounding box of the current shape |

### `map_overlay`

City map shown over the current scene, like the dialog (see
[inc/MapOverlay.hpp](inc/MapOverlay.hpp)): a `FoldingMap` of
`assets/map/map_front.png` & `map_back.png`, 2D (orthographic, unlit, with a
faux perspective pinching the panels folding away). The map is turned 180
degrees in its plane: the folded map shows its blue cover centered on screen,
then unfolds from behind it, away from the viewer, until the map's front fills
the screen (edges cropped), the cover at the top right; the scenes are
blurred behind it. **M** opens it (not while a dialog is shown) or
closes it, **Escape** closes it, and a dialog showing up closes it.

| Function | Description |
|---|---|
| `map_overlay.open()` / `.close()` / `.toggle()` | Open (ignored while a dialog is shown) / fold back & close |
| `map_overlay.hide()` | Remove at once, without folding back |
| `map_overlay.is_open()` | Opening or open |
| `map_overlay.is_shown()` | Drawn: opening, open or closing |

### `PointLight`

Created with `PointLight.new()`, added with `SceneRenderer:addLight()`. Distances in world units.

| Field | Type | Description |
|---|---|---|
| `position` | `vec3` | |
| `color` | `vec3` | sRGB |
| `intensity` | number | |
| `radius` | number | Distance at which the light reaches 0 |
| `falloff` | number | Attenuation: `(1 - distance / radius) ^ falloff` |
| `terminator_color` | `vec3` | Color at the terminator (fake subsurface scattering) |
| `terminator_width` | number | In N.L units, 0 disables the terminator color & wrap |
| `shadow_color` | `vec3` | Fills the unlit part of the light's area |
| `enabled` | bool | |
| `follow` | plane or `nil` | The light moves with this plane |
| `follow_offset` | `vec3` | Offset from the followed plane |
| `cast_shadows` | bool | |
| `shadow_direction` | `vec3` | Shadow cone direction when the camera isn't on one side of the light |
| `shadow_fov` | number | Maximum cone angle, in degrees |
| `shadow_bias` | number | Against self-shadowing (planes 1 unit apart need < 1) |
| `shadow_softness` | number | Minimum penumbra size, in shadow map texels |
| `shadow_ambient` | number | Share of the ambient light hidden by the cast shadows |
| `size` | number | Radius of the light source (0: point), widens penumbras |

### Pétanque minigame

3v3 against the AI team on a court whose ground is a live texture of materials (gravel, sand, dirt, grass). Scene: [lua/petanque.lua](lua/petanque.lua), modules in [lua/petanque/](lua/petanque/) (`config.lua`: every tunable). Physics & terrain in C++: [inc/Petanque/](inc/Petanque/). Court coordinates in meters: `x` along (0: the throwing end), `y` across (centered), `z` up.

#### `TerrainMap`

| Member | Arguments | Description |
|---|---|---|
| `TerrainMap.new` | `cells_x, cells_y, size_x, size_y, [display_scale = 4]` | Grid of cells over the court (meters), texture of `display_scale` texels per cell |
| `TerrainMap.GRAVEL`, `.SAND`, `.DIRT`, `.GRASS` | | Material ids |
| `.texture` | *read-only* | The ground's look, e.g. `GL.Plane.new(terrain.texture)` |
| `.size_x`, `.size_y`, `.cells_x`, `.cells_y` | *read-only* | |
| `.light_dir`, `.height_shade`, `.disturb_shade` | `vec3`, number | Slope shading & darkening of disturbed ground |
| `:setMaterial` / `:getMaterial` | `id, {fields}` / `id` | `roll_friction`, `drag`, `restitution`, `absorb`, `deflection`, `softness`, `disturb_gain`, `grip`, `color_a`, `color_b`, `grain` (see [TerrainMap.hpp](inc/Petanque/TerrainMap.hpp)); missing fields kept |
| `:setSwatch` | `id, texture \| path \| nil, tile` | An image tiled every `tile` meters instead of the material's grain |
| `:setScuff` / `:clearScuff` / `.has_scuff` | `{ x, y, radius, fray, feather, strength, patchiness, scratches, scratch_scale, angle, color_a, color_b, seed, core_radius }` / | A scuffed patch drawn into the texture only (frayed edge, holes, streaks; the cells & the grass untouched), fully scuffed within `core_radius`; set again to move it (the throwing circle's, see `circle_scuff` in `config.lua`) |
| `:setScuffTexture` | `texture \| path \| nil, [tile = 0]` | An image instead of the scuff's grain (its alpha thins the patch): tiled every `tile` meters, `0` stretched over the patch |
| `:fill` | `id` | Whole court of one material, flat (relief cleared) |
| `:paintCircle` | `id, x, y, radius, strength, feather` | Weights shifted toward a material in a disc |
| `:paintRect` | `id, x0, y0, x1, y1, strength, feather` | Same in a rectangle, fading over `feather` meters inside its edges |
| `:paintNoise` | `id, threshold, scale, [seed]` | Patches where a noise (`scale`: per meter) is over `threshold` |
| `:paintImage` | `texture, [{ [id] = 0xRRGGBB }], [blur = 1]` | Materials painted in an image (stretched over the court, top = far side), each pixel the material of the nearest color (default: the colors of `petanque/terrain_materials.png`). `false` while the image loads (nothing painted) |
| `.revision` | *read-only* | Bumped by every change of the materials' layout |
| `:stampCrater` | `x, y, radius, depth, rim` | Dent with a raised rim, ground disturbed |
| `:disturb` | `x, y, radius, amount` | Disturbance added in a disc |
| `:resetHeight` / `:relax` | / `rate, dt` | Marks (craters, disturbance) gone / healing over time; the relief stays |
| `:addElevationNoise` | `amplitude, scale, [seed = 1], [octaves = 4], [roughness = 0.45]` | Relief: hills & hollows of fbm noise (`scale` bumps per meter, peaks about +- `amplitude` meters), the court's average kept |
| `:addElevationTilt` | `rise_x, rise_y` | Relief: the court leaning (meters per meter) |
| `:flattenElevation` | `x, y, radius, feather` | Relief: a level disc (e.g. the throwing circle) |
| `:addElevationImage` | `texture \| path, amplitude` | Relief from a grey image (stretched over the court; black `-amplitude`, mid grey 0, white `+amplitude`). `false` while it loads |
| `:clearElevation` / `:elevationRange` | / | Flat relief / its lowest & highest points |
| `:height`, `:elevation`, `:gradient` | `x, y` | Ground height (relief + marks) / relief alone / slope (`dh/dx, dh/dy`) |
| `:dominant`, `:disturbance`, `:weights` | `x, y` | Ground at a point (`weights`: 4 values, sum 1) |
| `:update` | | Recompose what changed & upload. Every frame |
| `.update_ms` | *read-only* | Time the last `update` took (milliseconds) |

The height is the relief (lasting, the preset's `elevation`, `tilt`, `flatten` & `elevation_image` ops, see `terrain_presets` in `config.lua`) plus the marks of the throws (craters, healing). The balls roll down its slopes.

#### `TerrainSurface`

The ground as a mesh on the terrain's heights ([TerrainSurface.hpp](inc/Petanque/TerrainSurface.hpp), shaders `resources/shaders/petanque_ground.vert` & `.frag`, hot reloaded), with its **relief view**: heights as a color ramp, contour lines and a grid drifting downhill (faster where steeper), as a golf green read before a putt. In game: **E** (or the button) on the player's turn; tunables: `petanque_config.relief_view`.

| Member | Arguments | Description |
|---|---|---|
| `TerrainSurface.new` | `terrain` | |
| `:attach` / `:detach` | `scene` | Drawn by a `SceneRenderer` (after its opaque texels, depth tested) |
| `.visible`, `.world_scale` | bool, number | As `GrassField`'s |
| `.relief_view`, `.relief_origin` | number 0-1, `vec2` | Relief view shown (spreading from the origin, court meters) |
| `:setRelief` | `{fields}` | See `TerrainSurface::Relief`; colors `0xRRGGBB`, missing fields kept |

#### `GrassField`

Cartoon grass blades on the terrain's grass patches ([GrassField.hpp](inc/Petanque/GrassField.hpp), shaders `resources/shaders/petanque_grass.vert` & `.frag`, hot reloaded). They spawn from a mask: 0 off the grass, rising to 1 at `edge_fade` meters inside a patch (the planks are not an edge), rebuilt when the terrain's materials change. Balls on the ground stamp a trail texture the blades read to lie down. Tunables: `petanque_config.grass`.

| Member | Arguments | Description |
|---|---|---|
| `GrassField.new` | `terrain` | |
| `:setParams` | `{fields}` | See `GrassField::Params`; colors `0xRRGGBB`, missing fields kept |
| `:attach` / `:detach` | `scene` | Drawn by a `SceneRenderer` (after its opaque texels, depth tested) |
| `.visible`, `.world_scale` | bool, number | World units per meter (`world = ((x - L/2) * S, z * S, -y * S)`) |
| `:update` | `dt` | Every frame: rebuild if the terrain changed, trail recovery & upload |
| `:rebuild` | | Spawn again now (after changing spawn params) |
| `:stampBall` | `id, x, y, radius, grounded` | Every frame per ball: lays the blades down along its motion while on the ground |
| `:forgetBall` / `:clearTrail` / `:turnTrail` | `id` / / | Trail upkeep (`turnTrail`: with `TerrainMap:turn`) |
| `:setBareSpot` / `:clearBareSpot` | `x, y, radius` / | No blades within `radius` of a point (the throwing circle, see `circle_grass_clear` in `config.lua`); set again to move it |
| `:mask`, `:trailAmount` | `x, y` | Spawn mask / how much the blades lie down (0-1) at a point |
| `.blade_count`, `.mask_texture`, `.trail_texture` | *read-only* | |

#### `PetanqueSim`

| Member | Arguments | Description |
|---|---|---|
| `PetanqueSim.new` | `terrain` | Physics on a `TerrainMap` |
| `:setParams` / `:getParam` | `{fields}` / `name` | See `SimParams` in [PetanqueSim.hpp](inc/Petanque/PetanqueSim.hpp) |
| `:addBall` | `"boule" \| "cochonnet", [team], [owner]` | New ball in the hand, returns its id |
| `:removeBall` / `:clearBalls` | `id` / | |
| `:setMods` / `:clearMods` | `id, {fields}` / `id` | Power-up modifiers (`BallMods`) |
| `:place` / `:pickUp` | `id, x, y, [z]` / `id` | At rest on the court / back in the hand |
| `:throw` | `id, ox, oy, oz, angle, speed, loft, [spin]` | Angle & loft in degrees, speed in m/s |
| `:steer` / `:steerAuthority` | `id, input` / `id` | Bend a thrown ball's path (-1 right, 1 left) this frame / what's left of the control (0-1) |
| `:getBall` | `id` | `x, y, z, vx, vy, vz, phase` (`"hand"`, `"flight"`, `"rolling"`, `"rest"`, `"dead"`) |
| `:phase`, `:radius` | `id` | |
| `:distance` | `a, b` | Gap between two balls' surfaces on the ground |
| `:isSettled` | | No ball flying or rolling |
| `:step` | `dt` | Fixed substeps |
| `:pollEvents` | | `{ {type, id, other, x, y, z, speed}, ... }`, types `land`, `bounce`, `stop`, `hit`, `out` |
| `:predict` | `ox, oy, oz, angle, speed, loft, spin, mods, "flight" \| "full", [kind]` | `points` (flat `x, y, z`), `land_x, land_y, stop_x, stop_y, out, landed`: alone, no randomness |
| `:solveSpeed` | `ox, oy, oz, angle, loft, distance, mods, mode, [kind]` | Speed to stop (`"full"`) / land at a distance |
| `:renderSide` | `texture, w, h, ox, oy, angle, points, trail, range, height` | Side view of a throw's line into a texture |
| `:seed` | `n` | Seed of the randomness (gravel kicks) |

`petanque_tex.ball(size, rgb, line_rgb, "boule" \| "cochonnet", [seed])`, `.shadow(size)`, `.disc(size, rgb, [soft])`, `.ring(size, rgb, thickness)`, `.gradient(w, h, top, bottom, [alpha_top], [alpha_bottom])`: procedural textures (colors `0xRRGGBB`).

### `vec2`

| Member | Arguments | Description |
|---|---|---|
| `vec2.new` | `[x[, y]]` | 2D vector (e.g. `Camera:rotate`'s pitch & yaw, in degrees) |
| `.x`, `.y` | number | |

### Lua helpers ([model_functions.lua](resources/lua/model_functions.lua))

| Function | Arguments | Description |
|---|---|---|
| `audio_plane` | `plane` | Left click: play / pause audio source 0, right click: restart it |
| `scale_when_loaded` | `plane, scaling` | Apply `scaling` (a `vec3`, or `function (plane, w, h)`) once the plane's image is loaded |
| `apply_loaded_scalings` | | Call every frame to apply the pending `scale_when_loaded` |
| `drag_plane` | `plane` | Drag a held plane with the mouse (normalized coordinates) |
| `drag_plane_fixed` | `plane` | Drag a held plane with the mouse (pixel coordinates) |
| `perspective_distance` | `camera, win_h` | Distance at which a perspective camera sees 1 world unit as 1 pixel on z = 0 |
| `depth_scale` | `D, z` | Scale keeping a plane at depth `z` the same pixel size, from distance `D` |
| `move_camera` | `camera, speed` | Move the camera with the arrow keys |
| `zoom_camera` | `camera, zoom` | Zoom with keypad + / - |

### Boats ([boat_factory.lua](resources/lua/boat_factory.lua))

Sailboats assembled from greyscale parts in `resources/assets/boat/parts/`:
`boat_<i>.png` (hull), `mat_<i>.png` (mast), `toile_<i>.png` (sail), all on the
same canvas. Any index of each part combines with the others, tinted by the
gradients of `boat_palettes`.

| Function / value | Arguments | Description |
|---|---|---|
| `boat_parts` | `[refresh]` | Indices found per part (`{ boat = { 1, 2 }, ... }`), scanned once or again if `refresh` |
| `boat_palettes` | | Gradient stops per part (`boat`, `mat`, `toile`), placed on the parts' grey levels |
| `register_boat_palettes` | `renderer` | Add every palette to a `SceneRenderer` (done by `create_boat` if needed) |
| `create_boat` | `renderer, [{ x, z, height, mirror, boat, mat, toile, palettes }]` | New random boat, waterline at y = 0. Returns `{ planes, hull, x, z, height... }` |
| `update_boat` | `boat, t` | Bobbing & roll, `t` in seconds |
| `remove_boat` | `renderer, boat` | Remove its planes |
| `boat_waterline` | | Waterline, as a share of the canvas height from its bottom |

### Scene-local helpers & callbacks

| Function | Arguments | Defined in | Description |
|---|---|---|---|
| `on_escape` | | any scene | Optional: called on Escape for the current scene, return `true` if handled (else returns to the menu) |
| `tr_color` | `rgb` | [menu.lua](resources/lua/menu.lua) | Convert `0xRRGGBB` to TR's `0xBBGGRR` |
| `colored` | `text, rgb` | [menu.lua](resources/lua/menu.lua) | Prefix `text` with a TR color markup |
| `set_button_style` | `button, style_name` | [menu.lua](resources/lua/menu.lua) | Apply a menu button style (`selected`, `disabled`…) |
| `bg_texture` | `image, color` | [dialog.lua](resources/lua/dialog.lua) | Cached texture of an image path or `0xRRGGBB` color |
| `update_background` | | [dialog.lua](resources/lua/dialog.lua) | Follow the dialog's background, covering the window |
| `update_watermark` | | [global_setup.lua](resources/lua/global_setup.lua) | Keep the watermark pixel-perfect when the window is resized |

## Tip

In the in-game console, `help [filter]` lists the live API (including Lua
functions with their arguments), and Tab autocompletes (e.g. `GL.Plane.`).
