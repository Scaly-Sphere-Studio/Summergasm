# Material Editor (SGM)

Materials written as scripts, the way you would wire shader nodes in Blender or Unity. The compiler turns a `.sgm` file into a GLSL vertex & fragment shader, and the editor previews it live on a card, a sphere, a cube or any model (obj, fbx, gltf, ...).

- **Compiler** (`inc/sgm`, `src/sgm`): plain C++20, no dependency. Language, 170+ nodes, modules & templates, FastNoiseLite noise on the GPU.
- **Editor** (`inc/editor`, `src/editor`): an embeddable component (SSS::GL + ImGuiH + Assimp). Script, preview, parameters, problems, generated GLSL & node browser.
- **Hosts**: the standalone `MaterialEditor.exe` (`standalone/`), and Summergasm (`src/MaterialEditorHost.cpp`).

The whole folder is meant to move into the GL component later: the compiler has no engine dependency, and the editor only uses public SSS::GL / ImGuiH APIs.

```
material_editor/
  inc/sgm, src/sgm          compiler (Lexer/Parser, NodeLibrary, GlslLibrary, Compiler)
  inc/editor, src/editor    editor component (MaterialEditor, PreviewRenderer, PreviewMeshes)
  standalone/main.cpp       standalone app & command line
  modules/                  bundled modules: dissolve, uv_fx, color_fx
  templates/                "New material" starting points: blank, unlit, lit, dissolve
  materials/                materials (card_burn.sgm)
  models/                   preview models (teapot.obj, add yours)
  assets/                   textures (card.png: not in git, see .gitignore)
  third_party/              FastNoiseLite.glsl (MIT)
  NODES.md                  node reference (generated)
```

## Running it

**Standalone**: build `MaterialEditor` (in `Summergasm.sln`), then:

```
MaterialEditor.exe [file.sgm] [--modules <dir>]...     editor (start page without a file)
MaterialEditor.exe --compile file.sgm [-o out.frag]   headless compile, exit code 1 on errors
MaterialEditor.exe --selftest [-o out.frag]           compiles every node with every option
MaterialEditor.exe --doc -o NODES.md                  regenerates the node reference
```

Materials can live anywhere on disk. Imports look next to the file first, then in the `--modules` folders and the folders added in *Search paths*, then in the bundled `modules/`. Recent files & search paths are saved in `%APPDATA%/SummergasmMaterialEditor/settings.json`.

**In Summergasm** (console or Lua):

| Command | |
|---|---|
| `material_editor("card_burn")` | Opens `material_editor/materials/card_burn.sgm` (or a path) in its own window |
| `material_editor_new("my_fx", "dissolve")` | Creates `materials/my_fx.sgm` from a template & opens it |
| `material_editor_on_compiled(function(name, shader, uniforms) ... end)` | Called after each successful compile with the `GL.Shaders` and the uniform name of each param / texture, to try the material in a scene |
| `material_editor_close()` | Closes the window |

In the game, textures are also searched in `resources/assets/`, and *Export GLSL* writes to `resources/shaders/`.

**Editor keys**: Ctrl+S saves, F5 / Ctrl+B compiles (auto compile runs 300 ms after the last keystroke). In the preview, left drag orbits, right drag pans, the wheel zooms and a double click resets the camera. Clicking a problem selects its line, and double clicking a node in the *Nodes* tab inserts it. A float param's checkbox animates it (ping-pong over its range). The editor reloads the file when it changes on disk (checked every 500 ms, so it can be edited in VS Code or another editor at the same time), and recompiles when an imported module changes. If the script has unsaved edits in the editor, a bar asks whether to reload or keep them instead. If a compile fails, the preview keeps the last good version.

## The language

```
material card_burn                     // or: module <name> for a library file
settings { blend: alpha_clip, lighting: unlit, cull: none, preview: card }

import "dissolve"                      // module, by file name
texture card = "card.png"              // sampler, file next to the material or in assets/

param float progress = 0.0 range(0, 1) // uniform + slider
param color edge = #ff5a00             // uniform + color picker

let uv = Geometry.uv                   // local value, its type is inferred
let n = Noise.simplex(uv * 4.0, fractal: fbm, octaves: 5)
let base = Texture.sample(card, uv)

output.color = Color.mix(base.rgb, edge, Math.step(progress, n), mode: multiply)
output.alpha = base.a
```

- **Types**: `float int bool vec2 vec3 vec4`, `color` (= vec3), `rgba` (= vec4), `texture`.
  - Scalars broadcast to vectors and ints convert to floats.
  - `vec4` converts to `vec3` (drops alpha) and `vec3` to `vec4` (alpha 1).
  - Every other mismatch is an error, with a hint.
- **Literals**:
  - numbers `1`, `0.5`, `2e-3`
  - colors `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`
  - `true`, `false`
  - constructors `vec3(uv, 0.0)`, `vec4(c, 1.0)`
- **Operators**: `+ - * / %` (float `/` and `%` are float division and floored modulo), `< > <= >= == !=`, `&& || !`, `cond ? a : b`, and swizzles `.xy .rgb .x`.
- **Calls**: positional or named arguments, `Node(a, b, name: value, option: word)`. Inputs with a default can be omitted, so `Geometry.uv` needs no parentheses. Common GLSL functions also work unqualified: `sin`, `mix`, `clamp`, `smoothstep`, `length`, `dot`, ...
- **Outputs**:

  | Output | Type | Default |
  |---|---|---|
  | `color` | vec3 | 0.8 grey |
  | `alpha` | float | 1 |
  | `emission` | vec3 | 0 |
  | `normal` | vec3, world space | geometry normal |
  | `roughness` | float | 0.5 |
  | `metallic` | float | 0 |

  `output.color` can also be read back, e.g. to tweak a template's result.
- **Settings**:

  | Setting | Values |
  |---|---|
  | `blend` | `opaque`, `alpha`, `alpha_clip`, `additive` |
  | `lighting` | `lit` (Lambert + Blinn-Phong), `unlit` |
  | `cull` | `back`, `none` |
  | `alpha_clip_threshold` | number (default 0.5) |
  | `preview` | `card`, `sphere`, `cube`, or a model file |

- **Comments**: `//` and `/* */`. Newlines don't matter: a statement starts with its keyword.

### Modules, imports & templates

A file starting with `module <name>` is a library. It may contain:
- `fn` functions
- `glsl fn` raw GLSL functions
- `const` values
- `template` material bodies
- its own `import`s

```
import "dissolve"                 // dissolve.burn_noise(...), dissolve.burn
import "fx/fire" as fire          // alias
import "color_fx" use *           // heat(t), fire_orange, ... unqualified
```

- **Lookup order**: the importing file's folder, then the extra module folders, then the bundled `modules/`. The `.sgm` extension is optional, and a file never imports itself.
- Each module is compiled once per material. Its functions are emitted only when the material reaches them.
- Import cycles are errors that show the chain.
- Errors inside a module show where it was imported from: `b.sgm:2:1: error: ... (imported from a.sgm:2 <- card.sgm:3)`.

**Functions** are typed. They can call nodes, other functions and imported functions. Recursion isn't allowed, since GLSL forbids it.

```
fn mask(vec2 uv, vec2 origin = vec2(0.5, -0.1), float spread = 0.45) -> float {
    let d = Math.saturate(distance(uv, origin) / 1.2)
    return Math.lerp(burn_noise(uv), d, spread)
}
```

**Templates** are reusable material bodies. Their `param` and `texture` lines are the template's inputs.

```
use dissolve.burn(albedo: card, glow: 6.0) as burn   // arguments bind params / textures by name
output.color = output.color * (1.0 - burn.edge * 0.3) // read 'export let' values, override outputs
```

Unbound params become params of the material, prefixed with the alias: `burn.progress` in the UI, `u_burn_progress` in GLSL.

**Raw GLSL**: `glsl fn float luma601(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }`. The signature is checked, the body is copied as is under its own name, so keep these names unique across modules.

### Noise (FastNoiseLite on the GPU)

`Noise.simplex`, `simplex_s`, `perlin`, `value`, `value_cubic`, `cellular` and `warp` inline the GLSL port of [FastNoiseLite](https://github.com/Auburn/FastNoiseLite) (`third_party/FastNoiseLite.glsl`, MIT). They only add it to the shader when a noise node is used. Their options mirror FastNoiseLite and `GL::Noise`:

| Option | Values |
|---|---|
| `fractal` | `none`, `fbm`, `ridged`, `ping_pong` |
| inputs | `octaves`, `lacunarity`, `gain`, `weighted_strength`, `ping_pong`, `seed`, `frequency` |
| cellular `distance` | `euclidean`, `euclidean_sq`, `manhattan`, `hybrid` |
| cellular `return` | `distance`, `cell_value`, `distance2`, ... |
| warp `type` | `simplex`, `simplex_reduced`, `gradient` |
| warp `fractal` | `none`, `progressive`, `independent` |

A `vec2` position gives 2D noise and a `vec3` gives 3D, so `vec3(uv, time)` animates. Results are in [0, 1], or [-1, 1] with `range: signed`. `frequency` defaults to 1: scale the coordinates instead (`uv * 4.0`).

### Nodes

See **[NODES.md](NODES.md)** for every node with its inputs, defaults, options and Blender / Unity equivalent. The categories:

| Category | Contents |
|---|---|
| `Geometry` | uv, position, normal, view_dir, fresnel, layer_weight, time, screen_uv, ... |
| `Texture` | sample, triplanar, gradient, checker, brick, wave, magic, voronoi, white_noise |
| `Noise` | FastNoiseLite, see above |
| `Color` | mix (19 blend modes), ramp, hsv_adjust, invert, bright_contrast, gamma, saturation, blackbody, luminance, posterize, sRGB conversions |
| `Math` | 50+ operations: map_range (linear, stepped, smoothstep, smootherstep), smooth_min/max, snap, wrap, ping_pong, compare, ... |
| `Vector` | dot, cross, normalize, reflect, refract, project, rotate, mapping, transform, bump, normal_map, normal_blend |
| `UV` | tiling_offset, rotate, polar, twirl, spherize, radial_shear, flipbook, parallax, scroll |
| `Shapes` | rectangle, rounded_rect, ellipse, polygon, sdf_circle/box/line, sdf_fill |
| `Utility` | dither, hash, random_range, time_wave |

## Using the generated shaders in a host

The vertex shader (`sgm::vertexShader()`) reads these attributes:

| Location | Attribute | Type |
|---|---|---|
| 0 | position | vec3 |
| 1 | normal | vec3 |
| 2 | uv | vec2 |
| 3 | tangent | vec3 |

It writes the varyings `v_ObjPos`, `v_WorldPos`, `v_Normal`, `v_Tangent` and `v_UV`. A host can use its own vertex shader if it writes the same varyings.

The host sets these uniforms (any of them can be optimized out):

| Uniform | Type |
|---|---|
| `u_Model`, `u_View`, `u_Proj` | mat4 |
| `u_Time` | float |
| `u_CameraPos` | vec3 |
| `u_LightDir` (towards the light) | vec3 |
| `u_LightColor` | vec3 |
| `u_Ambient` | vec3 |
| `u_Resolution` | vec2 |
| `u_ObjectRandom` | float |

Params are `u_<name>` (`u_<alias>_<name>` from templates) and textures are `t_<name>` `sampler2DArray`s, since SSS::GL textures are 2D arrays (layer 0, v flipped like the planes). `sgm::Result` lists them with their defaults & ranges (`params`, `textures`), together with the `settings` (blend, cull, lighting).

## The card burn

`materials/card_burn.sgm` uses the `burn_sweep` template of `modules/dissolve.sgm` (`burn` is the same effect spreading from an ignition point):
- a linear gradient across the card (`burn.angle`), bent by a domain-warped fbm simplex field (`burn.raggedness`), so progress works like a progress bar and 1 burns the whole card
- a charred band ahead of the front
- a flickering emissive edge (dark red, orange, yellow, white)
- alpha-clip holes

Put the card texture at `material_editor/assets/card.png` (a generated placeholder is shown until then). Drive `burn.progress` from 0 to 1, in the game through the uniform `u_burn_progress`.
