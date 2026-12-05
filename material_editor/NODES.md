# SGM node reference

Generated from the node library: `MaterialEditor.exe --doc -o NODES.md` (do not edit by hand).

Call nodes with positional or named arguments: `Noise.simplex(uv * 4.0, fractal: fbm, octaves: 5)`. Inputs with a default can be omitted; options take one of the listed words. `float/vecN` inputs share one size per call (scalars are broadcast), `vec2/vec3` positions pick 2D or 3D noise.

### Geometry

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Geometry.uv` | - | - | vec2 | Texture coordinates of the mesh. | Blender: Texture Coordinate > UV / Unity: UV |
| `Geometry.position` | - | `space`: object \| world | vec3 | Position of the shaded point. | Blender: Geometry > Position / Unity: Position |
| `Geometry.normal` | - | `space`: world \| object | vec3 | Interpolated normal, flipped on back faces. | Blender: Geometry > Normal / Unity: Normal Vector |
| `Geometry.tangent` | - | - | vec3 | Tangent (world space), along the U direction. | Blender: Tangent / Unity: Tangent Vector |
| `Geometry.view_dir` | - | - | vec3 | Direction from the point towards the camera (world). | Blender: Geometry > Incoming / Unity: View Direction |
| `Geometry.camera_pos` | - | - | vec3 | Camera position (world). | Unity: Camera > Position |
| `Geometry.screen_uv` | - | - | vec2 | Position on the screen, 0 to 1. | Blender: Texture Coordinate > Window / Unity: Screen Position |
| `Geometry.time` | - | - | float | Time in seconds. | Unity: Time |
| `Geometry.fresnel` | `float ior = 1.45` | - | float | Dielectric fresnel factor. | Blender: Fresnel / Unity: Fresnel Effect |
| `Geometry.layer_weight` | `float blend = 0.5` | `mode`: fresnel \| facing | float | Fresnel or facing ratio for layering. | Blender: Layer Weight |
| `Geometry.facing` | - | - | float | 1 where the surface faces the camera, 0 at grazing angles. | Blender: Layer Weight > Facing (inverted) |
| `Geometry.backfacing` | - | - | float | 1 on back faces. | Blender: Geometry > Backfacing / Unity: Is Front Face (inverted) |
| `Geometry.object_random` | - | - | float | Random value per object, 0 to 1. | Blender: Object Info > Random |
| `Geometry.light_dir` | - | - | vec3 | Direction towards the main light (world). | Unity: Main Light Direction |
| `Geometry.lambert` | - | - | float | Diffuse light factor N.L (for toon shading). | Unity: Dot Product of Normal & Light Direction |

### Texture

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Texture.sample` | `texture tex`, `vec2 uv = Geometry.uv` | - | vec4 | Color of a texture (rgba). | Blender: Image Texture / Unity: Sample Texture 2D |
| `Texture.sample_lod` | `texture tex`, `vec2 uv = Geometry.uv`, `float lod = 0` | - | vec4 | Color of a texture at a mip level. | Unity: Sample Texture 2D LOD |
| `Texture.size` | `texture tex` | - | vec2 | Size of a texture in pixels. | Unity: Texel Size |
| `Texture.triplanar` | `texture tex`, `vec3 position = Geometry.position(space: world)`, `vec3 normal = Geometry.normal`, `float tile = 1`, `float blend = 4` | - | vec4 | Texture projected along the 3 axes, blended by the normal. | Blender: Image Texture (Box) / Unity: Triplanar |
| `Texture.gradient` | `vec3 vector = vec3(Geometry.uv, 0.0)` | `type`: linear \| quadratic \| easing \| diagonal \| radial \| quadratic_sphere \| spherical | float | Gradient factor. | Blender: Gradient Texture |
| `Texture.checker` | `vec3 vector = vec3(Geometry.uv, 0.0)`, `float scale = 5` | - | float | Checkerboard factor (0 or 1). | Blender: Checker Texture / Unity: Checkerboard |
| `Texture.brick` | `vec2 uv = Geometry.uv`, `float scale = 5`, `float mortar = 0.05`, `float offset = 0.5`, `float ratio = 2` | - | float | Bricks factor: 1 on the bricks, 0 in the mortar. | Blender: Brick Texture |
| `Texture.wave` | `vec3 vector = vec3(Geometry.uv, 0.0)`, `float scale = 5`, `float phase = 0` | `type`: bands \| rings<br>`profile`: sine \| saw \| triangle | float | Bands or rings. | Blender: Wave Texture |
| `Texture.magic` | `vec3 vector = vec3(Geometry.uv, 0.0)`, `float scale = 5`, `int depth = 2`, `float distortion = 1` | - | vec3 | Psychedelic color pattern. | Blender: Magic Texture |
| `Texture.voronoi` | `vec2/vec3 vector = Geometry.uv`, `float scale = 5`, `float randomness = 1`, `float smoothness = 0.5` | `feature`: f1 \| f2 \| edge \| smooth_f1 \| cell | float | Worley / cells: distance to the closest points (f1, f2), edges (f2 - f1), smooth f1, or a random value per cell. | Blender: Voronoi Texture / Unity: Voronoi |
| `Texture.white_noise` | `float/vecN vector = Geometry.uv` | - | float | Random value per input value. | Blender: White Noise Texture |

### Noise

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Noise.simplex` | `vec2/vec3 p = Geometry.uv`, `float frequency = 1`, `int seed = 1337`, `int octaves = 3`, `float lacunarity = 2`, `float gain = 0.5`, `float weighted_strength = 0`, `float ping_pong = 2` | `fractal`: none \| fbm \| ridged \| ping_pong<br>`range`: unit \| signed | float | OpenSimplex2 gradient noise, smooth & isotropic. The usual choice. 2D or 3D depending on p. Range [0, 1] by default (range: signed for [-1, 1]). | FastNoiseLite OPENSIMPLEX2 / Blender: Noise Texture / Unity: Gradient Noise |
| `Noise.simplex_s` | `vec2/vec3 p = Geometry.uv`, `float frequency = 1`, `int seed = 1337`, `int octaves = 3`, `float lacunarity = 2`, `float gain = 0.5`, `float weighted_strength = 0`, `float ping_pong = 2` | `fractal`: none \| fbm \| ridged \| ping_pong<br>`range`: unit \| signed | float | OpenSimplex2S: smoother, slightly slower variant of simplex. 2D or 3D depending on p. Range [0, 1] by default (range: signed for [-1, 1]). | FastNoiseLite OPENSIMPLEX2S / Blender: Noise Texture / Unity: Gradient Noise |
| `Noise.perlin` | `vec2/vec3 p = Geometry.uv`, `float frequency = 1`, `int seed = 1337`, `int octaves = 3`, `float lacunarity = 2`, `float gain = 0.5`, `float weighted_strength = 0`, `float ping_pong = 2` | `fractal`: none \| fbm \| ridged \| ping_pong<br>`range`: unit \| signed | float | Classic Perlin gradient noise. 2D or 3D depending on p. Range [0, 1] by default (range: signed for [-1, 1]). | FastNoiseLite PERLIN / Blender: Noise Texture / Unity: Gradient Noise |
| `Noise.value` | `vec2/vec3 p = Geometry.uv`, `float frequency = 1`, `int seed = 1337`, `int octaves = 3`, `float lacunarity = 2`, `float gain = 0.5`, `float weighted_strength = 0`, `float ping_pong = 2` | `fractal`: none \| fbm \| ridged \| ping_pong<br>`range`: unit \| signed | float | Value noise: blockier look. 2D or 3D depending on p. Range [0, 1] by default (range: signed for [-1, 1]). | FastNoiseLite VALUE / Blender: Noise Texture / Unity: Gradient Noise |
| `Noise.value_cubic` | `vec2/vec3 p = Geometry.uv`, `float frequency = 1`, `int seed = 1337`, `int octaves = 3`, `float lacunarity = 2`, `float gain = 0.5`, `float weighted_strength = 0`, `float ping_pong = 2` | `fractal`: none \| fbm \| ridged \| ping_pong<br>`range`: unit \| signed | float | Value noise with cubic interpolation. 2D or 3D depending on p. Range [0, 1] by default (range: signed for [-1, 1]). | FastNoiseLite VALUE_CUBIC / Blender: Noise Texture / Unity: Gradient Noise |
| `Noise.cellular` | `vec2/vec3 p = Geometry.uv`, `float frequency = 1`, `int seed = 1337`, `int octaves = 3`, `float lacunarity = 2`, `float gain = 0.5`, `float weighted_strength = 0`, `float ping_pong = 2`, `float jitter = 1` | `fractal`: none \| fbm \| ridged \| ping_pong<br>`range`: unit \| signed<br>`distance`: euclidean \| euclidean_sq \| manhattan \| hybrid<br>`return`: distance \| cell_value \| distance2 \| distance2_add \| distance2_sub \| distance2_mul \| distance2_div | float | Cellular (Worley) noise from FastNoiseLite. 'return' chooses the distance or the cell value. | FastNoiseLite CELLULAR / Blender: Voronoi Texture / Unity: Voronoi |
| `Noise.warp` | `vec2/vec3 p = Geometry.uv`, `float amplitude = 0.1`, `float frequency = 1`, `int seed = 1337`, `int octaves = 3`, `float lacunarity = 2`, `float gain = 0.5` | `type`: simplex \| simplex_reduced \| gradient<br>`fractal`: none \| progressive \| independent | same as inputs | Domain warp: returns p displaced by noise (up to 'amplitude'). Feed the result to another noise. | FastNoiseLite DomainWarp / Blender: Noise Texture > Distortion |

### Color

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Color.mix` | `vec3 a`, `vec3 b`, `float fac = 0.5` | `mode`: mix \| add \| multiply \| screen \| overlay \| darken \| lighten \| difference \| exclusion \| subtract \| divide \| dodge \| burn \| soft_light \| linear_light \| hue \| saturation \| color \| value | vec3 | Blends b over a with a blend mode, by fac. | Blender: Mix (Color) / Unity: Blend |
| `Color.ramp` | `float fac`, `ramp stops` | `interpolation`: linear \| ease \| constant | color / rgba / float | Maps fac to a gradient of colors: [0.0: #000000, 0.5: #ff8000, 1.0: #ffffff]. The result is a color (vec3), rgba if a stop has alpha, or a float if all stops are numbers. | Blender: Color Ramp / Unity: Sample Gradient |
| `Color.hsv_adjust` | `vec3 color`, `float hue = 0`, `float saturation = 1`, `float value = 1`, `float fac = 1` | - | vec3 | Shifts the hue (0: none, 1: full turn), scales saturation & value. | Blender: Hue/Saturation/Value / Unity: Hue |
| `Color.rgb_to_hsv` | `vec3 color` | - | vec3 | RGB to HSV (all 0 to 1). | Blender: Separate Color (HSV) / Unity: Colorspace Conversion |
| `Color.hsv_to_rgb` | `vec3 hsv` | - | vec3 | HSV to RGB. | Blender: Combine Color (HSV) |
| `Color.hsv` | `float h = 0`, `float s = 1`, `float v = 1` | - | vec3 | Color from hue, saturation & value. | Blender: Combine Color (HSV) |
| `Color.separate_hsv` | `vec3 color` | `channel`: h \| s \| v | float | One HSV channel of a color. | Blender: Separate Color (HSV) |
| `Color.rgb` | `float r = 0`, `float g = 0`, `float b = 0` | - | vec3 | Color from components. | Blender: Combine Color / Unity: Combine |
| `Color.rgba` | `vec3 color`, `float alpha = 1` | - | vec4 | Color with alpha. | Unity: Combine |
| `Color.invert` | `vec3 color`, `float fac = 1` | - | vec3 | Inverted color. | Blender: Invert Color / Unity: Invert Colors |
| `Color.bright_contrast` | `vec3 color`, `float bright = 0`, `float contrast = 0` | - | vec3 | Brightness & contrast. | Blender: Brightness/Contrast / Unity: Contrast |
| `Color.gamma` | `vec3 color`, `float gamma = 1` | - | vec3 | Gamma curve. | Blender: Gamma |
| `Color.saturation` | `vec3 color`, `float amount = 1` | - | vec3 | Saturation: 0 is grey, 1 unchanged. | Unity: Saturation |
| `Color.blackbody` | `float temperature = 1500` | - | vec3 | Color of a black body at a temperature in Kelvin (fire: 1000-2500). | Blender: Blackbody |
| `Color.luminance` | `vec3 color` | - | float | Perceived brightness. | Blender: RGB to BW |
| `Color.posterize` | `float/vecN value`, `float/vecN steps = 4` | - | same as inputs | Quantizes to a number of steps. | Unity: Posterize |
| `Color.srgb_to_linear` | `vec3 color` | - | vec3 | sRGB to linear. | Unity: Colorspace Conversion |
| `Color.linear_to_srgb` | `vec3 color` | - | vec3 | Linear to sRGB. | Unity: Colorspace Conversion |

### Math

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Math.add` | `float/vecN a`, `float/vecN b` | - | same as inputs | a + b | Blender: Math / Unity: Math |
| `Math.subtract` | `float/vecN a`, `float/vecN b` | - | same as inputs | a - b | Blender: Math / Unity: Math |
| `Math.multiply` | `float/vecN a`, `float/vecN b` | - | same as inputs | a * b | Blender: Math / Unity: Math |
| `Math.divide` | `float/vecN a`, `float/vecN b` | - | same as inputs | a / b | Blender: Math / Unity: Math |
| `Math.min` | `float/vecN a`, `float/vecN b` | - | same as inputs | Smallest value. | Blender: Math / Unity: Math |
| `Math.max` | `float/vecN a`, `float/vecN b` | - | same as inputs | Largest value. | Blender: Math / Unity: Math |
| `Math.atan2` | `float/vecN a`, `float/vecN b` | - | same as inputs | Angle of (x = b, y = a). | Blender: Math / Unity: Math |
| `Math.sqrt` | `float/vecN value` | - | same as inputs | Square root. | Blender: Math / Unity: Math |
| `Math.inv_sqrt` | `float/vecN value` | - | same as inputs | 1 / sqrt(value). | Blender: Math / Unity: Math |
| `Math.abs` | `float/vecN value` | - | same as inputs | Absolute value. | Blender: Math / Unity: Math |
| `Math.sign` | `float/vecN value` | - | same as inputs | -1, 0 or 1. | Blender: Math / Unity: Math |
| `Math.exp` | `float/vecN value` | - | same as inputs | e^value. | Blender: Math / Unity: Math |
| `Math.floor` | `float/vecN value` | - | same as inputs | Rounds down. | Blender: Math / Unity: Math |
| `Math.ceil` | `float/vecN value` | - | same as inputs | Rounds up. | Blender: Math / Unity: Math |
| `Math.fract` | `float/vecN value` | - | same as inputs | Fractional part. | Blender: Math / Unity: Math |
| `Math.trunc` | `float/vecN value` | - | same as inputs | Rounds towards zero. | Blender: Math / Unity: Math |
| `Math.round` | `float/vecN value` | - | same as inputs | Rounds to the nearest integer. | Blender: Math / Unity: Math |
| `Math.sin` | `float/vecN value` | - | same as inputs | Sine (radians). | Blender: Math / Unity: Math |
| `Math.cos` | `float/vecN value` | - | same as inputs | Cosine (radians). | Blender: Math / Unity: Math |
| `Math.tan` | `float/vecN value` | - | same as inputs | Tangent (radians). | Blender: Math / Unity: Math |
| `Math.asin` | `float/vecN value` | - | same as inputs | Arc sine. | Blender: Math / Unity: Math |
| `Math.acos` | `float/vecN value` | - | same as inputs | Arc cosine. | Blender: Math / Unity: Math |
| `Math.atan` | `float/vecN value` | - | same as inputs | Arc tangent. | Blender: Math / Unity: Math |
| `Math.sinh` | `float/vecN value` | - | same as inputs | Hyperbolic sine. | Blender: Math / Unity: Math |
| `Math.cosh` | `float/vecN value` | - | same as inputs | Hyperbolic cosine. | Blender: Math / Unity: Math |
| `Math.tanh` | `float/vecN value` | - | same as inputs | Hyperbolic tangent. | Blender: Math / Unity: Math |
| `Math.radians` | `float/vecN value` | - | same as inputs | Degrees to radians. | Blender: Math / Unity: Math |
| `Math.degrees` | `float/vecN value` | - | same as inputs | Radians to degrees. | Blender: Math / Unity: Math |
| `Math.power` | `float/vecN base`, `float/vecN exponent = 2` | - | same as inputs | base^exponent. | Blender: Math / Unity: Math |
| `Math.log` | `float/vecN value`, `float/vecN base = 2.718281828` | - | same as inputs | Logarithm (natural by default). | Blender: Math / Unity: Math |
| `Math.negate` | `float/vecN value` | - | same as inputs | -value. | Blender: Math / Unity: Math |
| `Math.reciprocal` | `float/vecN value` | - | same as inputs | 1 / value. | Blender: Math / Unity: Math |
| `Math.one_minus` | `float/vecN value` | - | same as inputs | 1 - value. | Blender: Math / Unity: Math |
| `Math.saturate` | `float/vecN value` | - | same as inputs | Clamps to [0, 1]. | Blender: Math / Unity: Math |
| `Math.clamp` | `float/vecN value`, `float/vecN min = 0`, `float/vecN max = 1` | - | same as inputs | Clamps to [min, max]. | Blender: Math / Unity: Math |
| `Math.mod` | `float/vecN a`, `float/vecN b = 1` | - | same as inputs | Floored modulo. | Blender: Math / Unity: Math |
| `Math.smooth_min` | `float/vecN a`, `float/vecN b`, `float/vecN distance = 0.1` | - | same as inputs | Smooth minimum. | Blender: Math / Unity: Math |
| `Math.smooth_max` | `float/vecN a`, `float/vecN b`, `float/vecN distance = 0.1` | - | same as inputs | Smooth maximum. | Blender: Math / Unity: Math |
| `Math.snap` | `float/vecN value`, `float/vecN increment = 0.1` | - | same as inputs | Rounds down to a multiple of increment. | Blender: Math / Unity: Math |
| `Math.wrap` | `float/vecN value`, `float/vecN min = 0`, `float/vecN max = 1` | - | same as inputs | Wraps into [min, max). | Blender: Math / Unity: Math |
| `Math.ping_pong` | `float/vecN value`, `float/vecN scale = 1` | - | same as inputs | Bounces between 0 and scale. | Blender: Math / Unity: Math |
| `Math.compare` | `float/vecN a`, `float/vecN b`, `float/vecN epsilon = 0.001` | - | same as inputs | 1 if |a - b| <= epsilon, else 0. | Blender: Math / Unity: Math |
| `Math.step` | `float/vecN edge`, `float/vecN value` | - | same as inputs | 0 below edge, 1 above. | Blender: Math / Unity: Math |
| `Math.smoothstep` | `float/vecN edge0`, `float/vecN edge1`, `float/vecN value` | - | same as inputs | Smooth Hermite step. | Blender: Math / Unity: Math |
| `Math.lerp` | `float/vecN a`, `float/vecN b`, `float/vecN t = 0.5` | - | same as inputs | Linear interpolation. | Blender: Math / Unity: Math |
| `Math.multiply_add` | `float/vecN a`, `float/vecN b`, `float/vecN c` | - | same as inputs | a * b + c. | Blender: Math / Unity: Math |
| `Math.remap` | `float/vecN value`, `float/vecN from_min = 0`, `float/vecN from_max = 1`, `float/vecN to_min = 0`, `float/vecN to_max = 1` | - | same as inputs | Linear remap (unclamped). | Blender: Math / Unity: Math |
| `Math.map_range` | `float/vecN value`, `float/vecN from_min = 0`, `float/vecN from_max = 1`, `float/vecN to_min = 0`, `float/vecN to_max = 1`, `float/vecN steps = 4` | `interpolation`: linear \| stepped \| smoothstep \| smootherstep | same as inputs | Remaps value from [from_min, from_max] to [to_min, to_max]. Only 'linear' is unclamped. | Blender: Map Range / Unity: Remap |

### Vector

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Vector.dot` | `vecN a`, `vecN b` | - | float | Dot product. | Blender: Vector Math > Dot / Unity: Dot Product |
| `Vector.cross` | `vec3 a`, `vec3 b` | - | vec3 | Cross product. | Blender: Vector Math > Cross / Unity: Cross Product |
| `Vector.length` | `vecN v` | - | float | Length. | Blender: Vector Math > Length / Unity: Length |
| `Vector.distance` | `vecN a`, `vecN b` | - | float | Distance between points. | Blender: Vector Math > Distance / Unity: Distance |
| `Vector.normalize` | `vecN v` | - | same as inputs | Unit vector. | Blender: Vector Math > Normalize / Unity: Normalize |
| `Vector.reflect` | `vecN incident`, `vecN normal` | - | same as inputs | Reflection. | Blender: Vector Math > Reflect / Unity: Reflection |
| `Vector.refract` | `vecN incident`, `vecN normal`, `float eta = 0.67` | - | same as inputs | Refraction. | Blender: Vector Math > Refract |
| `Vector.faceforward` | `vecN n`, `vecN incident`, `vecN nref` | - | same as inputs | Orients n against incident. | Blender: Vector Math > Faceforward |
| `Vector.project` | `vecN a`, `vecN b` | - | same as inputs | Projection of a onto b. | Blender: Vector Math > Project / Unity: Projection |
| `Vector.scale` | `vecN v`, `float scale = 1` | - | same as inputs | v * scale. | Blender: Vector Math > Scale |
| `Vector.rotate` | `vec3 vector`, `vec3 center = vec3(0.0)`, `vec3 axis = vec3(0.0, 0.0, 1.0)`, `float angle = 0` | - | vec3 | Rotation around an axis (radians). | Blender: Vector Rotate (Axis Angle) / Unity: Rotate About Axis |
| `Vector.rotate_euler` | `vec3 vector`, `vec3 center = vec3(0.0)`, `vec3 rotation = vec3(0.0)` | - | vec3 | Euler XYZ rotation (radians). | Blender: Vector Rotate (Euler) |
| `Vector.mapping` | `vec3 vector`, `vec3 location = vec3(0.0)`, `vec3 rotation = vec3(0.0)`, `vec3 scale = vec3(1.0)` | `type`: point \| texture \| vector \| normal | vec3 | Translate, rotate & scale. | Blender: Mapping |
| `Vector.combine` | `float x = 0`, `float y = 0`, `float z = 0` | - | vec3 | vec3 from components (use .x, .y, .z to separate). | Blender: Combine XYZ / Unity: Combine |
| `Vector.combine2` | `float x = 0`, `float y = 0` | - | vec2 | vec2 from components. | Unity: Vector 2 |
| `Vector.bump` | `float height`, `float strength = 1`, `float distance = 1` | - | vec3 | World normal perturbed by a height value (plug into output.normal). | Blender: Bump / Unity: Normal From Height |
| `Vector.normal_map` | `vec3 color`, `float strength = 1` | - | vec3 | World normal from a tangent space normal map color. | Blender: Normal Map / Unity: Normal Unpack + Strength |
| `Vector.normal_blend` | `vec3 a`, `vec3 b` | - | vec3 | Blends two tangent space normals. | Unity: Normal Blend |
| `Vector.transform` | `vec3 vector` | `from`: object \| world \| view<br>`to`: world \| object \| view<br>`type`: point \| vector \| normal | vec3 | Changes the space of a point, vector or normal. | Blender: Vector Transform / Unity: Transform |

### UV

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `UV.tiling_offset` | `vec2 uv = Geometry.uv`, `vec2 tiling = vec2(1.0)`, `vec2 offset = vec2(0.0)` | - | vec2 | uv * tiling + offset. | Unity: Tiling And Offset |
| `UV.rotate` | `vec2 uv = Geometry.uv`, `vec2 center = vec2(0.5)`, `float angle = 0` | - | vec2 | Rotation around center (radians). | Unity: Rotate |
| `UV.polar` | `vec2 uv = Geometry.uv`, `vec2 center = vec2(0.5)`, `float radial_scale = 1`, `float length_scale = 1` | - | vec2 | Polar coordinates: x = radius, y = angle (turns). | Unity: Polar Coordinates |
| `UV.twirl` | `vec2 uv = Geometry.uv`, `vec2 center = vec2(0.5)`, `float strength = 10`, `vec2 offset = vec2(0.0)` | - | vec2 | Swirl around center. | Unity: Twirl |
| `UV.spherize` | `vec2 uv = Geometry.uv`, `vec2 center = vec2(0.5)`, `float strength = 10`, `vec2 offset = vec2(0.0)` | - | vec2 | Fish-eye distortion. | Unity: Spherize |
| `UV.radial_shear` | `vec2 uv = Geometry.uv`, `vec2 center = vec2(0.5)`, `vec2 strength = vec2(10.0)`, `vec2 offset = vec2(0.0)` | - | vec2 | Radial shear distortion. | Unity: Radial Shear |
| `UV.flipbook` | `vec2 uv = Geometry.uv`, `float width = 4`, `float height = 4`, `float tile = 0` | - | vec2 | UV of a tile of a sprite sheet (from the top left). | Unity: Flipbook |
| `UV.parallax` | `vec2 uv = Geometry.uv`, `float height = 0`, `float amplitude = 0.05` | - | vec2 | Parallax offset from a height value. | Unity: Parallax Mapping |
| `UV.scroll` | `vec2 uv = Geometry.uv`, `vec2 speed = vec2(0.1, 0.0)` | - | vec2 | Scrolls uv over time. | Unity: Tiling And Offset + Time |

### Shapes

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Shapes.rectangle` | `vec2 uv = Geometry.uv`, `float width = 0.5`, `float height = 0.5` | - | float | Antialiased rectangle mask. | Unity: Rectangle |
| `Shapes.rounded_rect` | `vec2 uv = Geometry.uv`, `float width = 0.5`, `float height = 0.5`, `float radius = 0.1` | - | float | Antialiased rounded rectangle mask. | Unity: Rounded Rectangle |
| `Shapes.ellipse` | `vec2 uv = Geometry.uv`, `float width = 0.5`, `float height = 0.5` | - | float | Antialiased ellipse mask. | Unity: Ellipse |
| `Shapes.polygon` | `vec2 uv = Geometry.uv`, `float sides = 6`, `float width = 0.5`, `float height = 0.5` | - | float | Antialiased regular polygon mask. | Unity: Polygon |
| `Shapes.sdf_circle` | `vec2 p = Geometry.uv`, `vec2 center = vec2(0.5)`, `float radius = 0.25` | - | float | Signed distance to a circle (negative inside). | SDF |
| `Shapes.sdf_box` | `vec2 p = Geometry.uv`, `vec2 center = vec2(0.5)`, `vec2 half_size = vec2(0.25)` | - | float | Signed distance to a box. | SDF |
| `Shapes.sdf_line` | `vec2 p = Geometry.uv`, `vec2 a = vec2(0.25)`, `vec2 b = vec2(0.75)`, `float thickness = 0.01` | - | float | Signed distance to a segment. | SDF |
| `Shapes.sdf_fill` | `float distance`, `float softness = 0` | - | float | Mask from a signed distance (1 inside). | SDF |

### Utility

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `Utility.dither` | `float value` | - | float | Ordered (Bayer 4x4) dithering of a value to 0 or 1, e.g. for alpha clip fades. | Unity: Dither |
| `Utility.hash` | `float/vecN p = Geometry.uv` | - | float | Random value from a seed (float to vec4). | Blender: White Noise |
| `Utility.random_range` | `float/vecN seed = Geometry.uv`, `float min = 0`, `float max = 1` | - | float | Random value in [min, max]. | Unity: Random Range |
| `Utility.time_wave` | `float frequency = 1`, `float phase = 0` | `shape`: sine \| square \| saw \| triangle | float | Periodic 0..1 signal over time. | Unity: Time > Sine Time |

### Built-in functions

| Node | Inputs (defaults) | Options | Output | Description | Equivalent |
|---|---|---|---|---|---|
| `abs` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `floor` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `ceil` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `fract` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `sin` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `cos` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `tan` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `asin` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `acos` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `atan` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `exp` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `log` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `sqrt` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `sign` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `round` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `trunc` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `min` | `float/vecN a`, `float/vecN b` | - | same as inputs | GLSL built-in. |  |
| `max` | `float/vecN a`, `float/vecN b` | - | same as inputs | GLSL built-in. |  |
| `pow` | `float/vecN x`, `float/vecN y` | - | same as inputs | GLSL built-in. |  |
| `mod` | `float/vecN x`, `float/vecN y` | - | same as inputs | GLSL built-in. |  |
| `clamp` | `float/vecN x`, `float/vecN lo = 0`, `float/vecN hi = 1` | - | same as inputs | GLSL built-in. |  |
| `saturate` | `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `mix` | `float/vecN a`, `float/vecN b`, `float/vecN t` | - | same as inputs | GLSL built-in. |  |
| `lerp` | `float/vecN a`, `float/vecN b`, `float/vecN t` | - | same as inputs | GLSL built-in. |  |
| `step` | `float/vecN edge`, `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `smoothstep` | `float/vecN edge0`, `float/vecN edge1`, `float/vecN x` | - | same as inputs | GLSL built-in. |  |
| `length` | `vecN v` | - | float | GLSL built-in. |  |
| `distance` | `vecN a`, `vecN b` | - | float | GLSL built-in. |  |
| `dot` | `vecN a`, `vecN b` | - | float | GLSL built-in. |  |
| `cross` | `vec3 a`, `vec3 b` | - | vec3 | GLSL built-in. |  |
| `normalize` | `vecN v` | - | same as inputs | GLSL built-in. |  |
| `reflect` | `vecN i`, `vecN n` | - | same as inputs | GLSL built-in. |  |
