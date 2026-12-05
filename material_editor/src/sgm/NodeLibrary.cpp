#include "sgm/NodeLibrary.hpp"

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <sstream>

namespace sgm {

// ================================================================ Utilities

std::string floatLiteral(double v)
{
    char buf[64];
    std::snprintf(buf, sizeof(buf), "%.9g", v);
    std::string s = buf;
    if (s.find_first_of(".eEn") == std::string::npos)
        s += ".0";
    if (v < 0.0)
        s = "(" + s + ")";
    return s;
}

int NodeDef::inputIndex(std::string const& n) const
{
    for (size_t i = 0; i < inputs.size(); ++i)
        if (inputs[i].name == n)
            return static_cast<int>(i);
    return -1;
}

int NodeDef::optionIndex(std::string const& n) const
{
    for (size_t i = 0; i < options.size(); ++i)
        if (options[i].name == n)
            return static_cast<int>(i);
    return -1;
}

static std::string trim(std::string const& s)
{
    size_t a = s.find_first_not_of(" \t\n");
    if (a == std::string::npos)
        return "";
    size_t b = s.find_last_not_of(" \t\n");
    return s.substr(a, b - a + 1);
}

// Splits on a separator at parenthesis depth 0
static std::vector<std::string> splitTop(std::string const& s, char sep)
{
    std::vector<std::string> parts;
    int depth = 0;
    std::string cur;
    for (char c : s) {
        if (c == '(' || c == '[' || c == '{') ++depth;
        if (c == ')' || c == ']' || c == '}') --depth;
        if (c == sep && depth == 0) {
            parts.push_back(cur);
            cur.clear();
        }
        else {
            cur += c;
        }
    }
    parts.push_back(cur);
    return parts;
}

static bool isIdentifier(std::string const& s)
{
    if (s.empty() || !(std::isalpha(static_cast<unsigned char>(s[0])) || s[0] == '_'))
        return false;
    for (char c : s)
        if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '_'))
            return false;
    return true;
}

// ================================================================ Templates

// Resolves {?option:a|b|c} constructs (nesting allowed)
static std::string selectAlternatives(std::string const& tmpl, NodeDef const& node, EmitArgs const& args)
{
    std::string out;
    size_t i = 0;
    while (i < tmpl.size()) {
        if (tmpl[i] == '{' && i + 1 < tmpl.size() && tmpl[i + 1] == '?') {
            // Find the matching '}'
            int depth = 0;
            size_t j = i;
            for (; j < tmpl.size(); ++j) {
                if (tmpl[j] == '{') ++depth;
                else if (tmpl[j] == '}' && --depth == 0) break;
            }
            std::string inner = tmpl.substr(i + 2, j - i - 2);
            size_t colon = inner.find(':');
            std::string opt = inner.substr(0, colon);
            std::vector<std::string> alts = splitTop(inner.substr(colon + 1), '|');
            int const oi = node.optionIndex(opt);
            int idx = oi >= 0 ? args.opt_index[oi] : 0;
            if (idx >= static_cast<int>(alts.size()))
                idx = static_cast<int>(alts.size()) - 1;
            out += selectAlternatives(alts[idx], node, args);
            i = j + 1;
        }
        else {
            out += tmpl[i++];
        }
    }
    return out;
}

Value expandTemplate(NodeDef const& node, EmitArgs& args, EmitContext& ctx, std::string const* tmpl_ptr)
{
    std::string const tmpl = selectAlternatives(tmpl_ptr ? *tmpl_ptr : node.tmpl, node, args);

    // Count uses of the inputs, hoist the ones used more than once
    std::vector<int> uses(node.inputs.size(), 0);
    for (size_t i = 0; i < tmpl.size(); ++i) {
        if (tmpl[i] != '{')
            continue;
        size_t j = tmpl.find('}', i);
        if (j == std::string::npos)
            break;
        int idx = node.inputIndex(tmpl.substr(i + 1, j - i - 1));
        if (idx >= 0)
            ++uses[idx];
        i = j;
    }
    for (size_t i = 0; i < uses.size(); ++i)
        if (uses[i] > 1 && i < args.in.size())
            args.in[i] = ctx.hoist(args.in[i]);

    std::string out;
    for (size_t i = 0; i < tmpl.size(); ++i) {
        if (tmpl[i] != '{') {
            out += tmpl[i];
            continue;
        }
        size_t j = tmpl.find('}', i);
        std::string key = tmpl.substr(i + 1, j - i - 1);
        i = j;
        if (key == "T") {
            out += glslName(args.gen);
        }
        else if (key == "N") {
            out += std::to_string(width(args.gen));
        }
        else if (!key.empty() && key[0] == '@') {
            int oi = node.optionIndex(key.substr(1));
            out += oi >= 0 ? args.opt[oi] : "";
        }
        else if (!key.empty() && key[0] == '#') {
            int oi = node.optionIndex(key.substr(1));
            out += std::to_string(oi >= 0 ? args.opt_index[oi] : 0);
        }
        else {
            int idx = node.inputIndex(key);
            if (idx >= 0 && idx < static_cast<int>(args.in.size()))
                out += args.in[idx].code;
            else
                out += "{" + key + "}";
        }
    }

    Value v;
    v.type = node.out_gen ? args.gen : node.out;
    v.code = out;
    v.trivial = isIdentifier(out);
    for (auto const& h : node.helpers)
        ctx.require(h);
    return v;
}

// ================================================================ Library

NodeLibrary const& NodeLibrary::get()
{
    static NodeLibrary const lib;
    return lib;
}

NodeDef const* NodeLibrary::find(std::string const& name) const
{
    auto it = _index.find(name);
    return it == _index.end() ? nullptr : &_nodes[it->second];
}

bool NodeLibrary::hasNamespace(std::string const& ns) const
{
    return std::find(_namespaces.begin(), _namespaces.end(), ns) != _namespaces.end();
}

static size_t editDistance(std::string const& a, std::string const& b)
{
    std::vector<size_t> prev(b.size() + 1), cur(b.size() + 1);
    for (size_t j = 0; j <= b.size(); ++j) prev[j] = j;
    for (size_t i = 1; i <= a.size(); ++i) {
        cur[0] = i;
        for (size_t j = 1; j <= b.size(); ++j) {
            size_t const cost = std::tolower(a[i - 1]) == std::tolower(b[j - 1]) ? 0 : 1;
            cur[j] = std::min({ prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost });
        }
        std::swap(prev, cur);
    }
    return prev[b.size()];
}

std::string NodeLibrary::suggest(std::string const& name) const
{
    std::string best;
    size_t best_d = 4;
    for (auto const& n : _nodes) {
        size_t d = editDistance(name, n.name);
        if (d < best_d) {
            best_d = d;
            best = n.name;
        }
    }
    return best;
}

NodeDef& NodeLibrary::_add(std::string const& name, std::string const& sig, std::string const& out,
    std::string const& tmpl, std::vector<std::string> helpers)
{
    NodeDef n;
    n.name = name;
    n.signature = sig;
    n.tmpl = tmpl;
    n.helpers = std::move(helpers);
    if (out == "gen") {
        n.out_gen = true;
    }
    else if (!parseType(out, n.out)) {
        Diagnostic d;
        d.file = "<node library>";
        d.message = name + ": unknown output type '" + out + "'";
        _self_errors.push_back(d);
    }

    for (std::string entry : splitTop(sig, ',')) {
        entry = trim(entry);
        if (entry.empty())
            continue;
        if (entry[0] == '@') {
            size_t colon = entry.find(':');
            NodeOption opt;
            opt.name = trim(entry.substr(1, colon - 1));
            for (auto const& v : splitTop(entry.substr(colon + 1), '|'))
                opt.values.push_back(trim(v));
            n.options.push_back(std::move(opt));
            continue;
        }
        NodeInput in;
        std::string decl = entry;
        size_t eq = entry.find('=');
        if (eq != std::string::npos) {
            decl = trim(entry.substr(0, eq));
            in.def_text = trim(entry.substr(eq + 1));
        }
        size_t space = decl.find(' ');
        std::string type = decl.substr(0, space);
        in.name = trim(decl.substr(space + 1));
        if (type == "gen")       { in.kind = InputKind::Gen; n.gen_min = 1; n.gen_max = 4; }
        else if (type == "genV") { in.kind = InputKind::Gen; n.gen_min = 2; n.gen_max = 4; }
        else if (type == "genP") { in.kind = InputKind::Gen; n.gen_min = 2; n.gen_max = 3; }
        else if (type == "ramp") { in.kind = InputKind::Ramp; }
        else if (!parseType(type, in.type)) {
            Diagnostic d;
            d.file = "<node library>";
            d.message = name + ": unknown input type '" + type + "'";
            _self_errors.push_back(d);
        }
        if (!in.def_text.empty()) {
            Parser p(in.def_text, "<node library: " + name + "." + in.name + ">", _self_errors);
            in.def = p.parseLoneExpression();
        }
        n.inputs.push_back(std::move(in));
    }

    size_t dot = name.find('.');
    if (dot != std::string::npos) {
        std::string ns = name.substr(0, dot);
        if (!hasNamespace(ns))
            _namespaces.push_back(ns);
    }
    _index[name] = _nodes.size();
    _nodes.push_back(std::move(n));
    return _nodes.back();
}

NodeLibrary::NodeLibrary()
{
    _nodes.reserve(256);
    _geometry();
    _texture();
    _noise();
    _color();
    _math();
    _vector();
    _uv();
    _shapes();
    _utility();
    _aliases();
}

// ---------------------------------------------------------------- Geometry / Input

void NodeLibrary::_geometry()
{
    auto doc = [](NodeDef& n, char const* d, char const* eq) { n.doc = d; n.equivalent = eq; };
    doc(_add("Geometry.uv", "", "vec2", "v_UV"),
        "Texture coordinates of the mesh.", "Blender: Texture Coordinate > UV / Unity: UV");
    doc(_add("Geometry.position", "@space: object|world", "vec3", "{?space:v_ObjPos|v_WorldPos}"),
        "Position of the shaded point.", "Blender: Geometry > Position / Unity: Position");
    doc(_add("Geometry.normal", "@space: world|object", "vec3",
        "{?space:sgm_geom_normal()|normalize(transpose(mat3(u_Model)) * sgm_geom_normal())}"),
        "Interpolated normal, flipped on back faces.", "Blender: Geometry > Normal / Unity: Normal Vector");
    doc(_add("Geometry.tangent", "", "vec3", "normalize(v_Tangent)"),
        "Tangent (world space), along the U direction.", "Blender: Tangent / Unity: Tangent Vector");
    doc(_add("Geometry.view_dir", "", "vec3", "sgm_view_dir()"),
        "Direction from the point towards the camera (world).", "Blender: Geometry > Incoming / Unity: View Direction");
    doc(_add("Geometry.camera_pos", "", "vec3", "u_CameraPos"),
        "Camera position (world).", "Unity: Camera > Position");
    doc(_add("Geometry.screen_uv", "", "vec2", "(gl_FragCoord.xy / u_Resolution)"),
        "Position on the screen, 0 to 1.", "Blender: Texture Coordinate > Window / Unity: Screen Position");
    doc(_add("Geometry.time", "", "float", "u_Time"),
        "Time in seconds.", "Unity: Time");
    doc(_add("Geometry.fresnel", "float ior = 1.45", "float",
        "sgm_fresnel({ior}, sgm_geom_normal(), sgm_view_dir())", { "geometry" }),
        "Dielectric fresnel factor.", "Blender: Fresnel / Unity: Fresnel Effect");
    doc(_add("Geometry.layer_weight", "float blend = 0.5, @mode: fresnel|facing", "float",
        "sgm_layer_weight({blend}, {#mode})", { "geometry" }),
        "Fresnel or facing ratio for layering.", "Blender: Layer Weight");
    doc(_add("Geometry.facing", "", "float", "abs(dot(sgm_geom_normal(), sgm_view_dir()))"),
        "1 where the surface faces the camera, 0 at grazing angles.", "Blender: Layer Weight > Facing (inverted)");
    doc(_add("Geometry.backfacing", "", "float", "(gl_FrontFacing ? 0.0 : 1.0)"),
        "1 on back faces.", "Blender: Geometry > Backfacing / Unity: Is Front Face (inverted)");
    doc(_add("Geometry.object_random", "", "float", "u_ObjectRandom"),
        "Random value per object, 0 to 1.", "Blender: Object Info > Random");
    doc(_add("Geometry.light_dir", "", "vec3", "normalize(u_LightDir)"),
        "Direction towards the main light (world).", "Unity: Main Light Direction");
    doc(_add("Geometry.lambert", "", "float", "max(dot(sgm_geom_normal(), normalize(u_LightDir)), 0.0)"),
        "Diffuse light factor N.L (for toon shading).", "Unity: Dot Product of Normal & Light Direction");
}

// ---------------------------------------------------------------- Textures

void NodeLibrary::_texture()
{
    auto doc = [](NodeDef& n, char const* d, char const* eq) { n.doc = d; n.equivalent = eq; };
    std::vector<std::string> const t = { "textures" };
    doc(_add("Texture.sample", "texture tex, vec2 uv = Geometry.uv", "vec4", "sgm_sample({tex}, {uv})", t),
        "Color of a texture (rgba).", "Blender: Image Texture / Unity: Sample Texture 2D");
    doc(_add("Texture.sample_lod", "texture tex, vec2 uv = Geometry.uv, float lod = 0", "vec4",
        "sgm_sample_lod({tex}, {uv}, {lod})", t),
        "Color of a texture at a mip level.", "Unity: Sample Texture 2D LOD");
    doc(_add("Texture.size", "texture tex", "vec2", "vec2(textureSize({tex}, 0).xy)"),
        "Size of a texture in pixels.", "Unity: Texel Size");
    doc(_add("Texture.triplanar", "texture tex, vec3 position = Geometry.position(space: world), "
        "vec3 normal = Geometry.normal, float tile = 1, float blend = 4", "vec4",
        "sgm_triplanar({tex}, {position}, {normal}, {tile}, {blend})", t),
        "Texture projected along the 3 axes, blended by the normal.", "Blender: Image Texture (Box) / Unity: Triplanar");
    doc(_add("Texture.gradient", "vec3 vector = vec3(Geometry.uv, 0.0), "
        "@type: linear|quadratic|easing|diagonal|radial|quadratic_sphere|spherical", "float",
        "sgm_gradient({vector}, {#type})", t),
        "Gradient factor.", "Blender: Gradient Texture");
    doc(_add("Texture.checker", "vec3 vector = vec3(Geometry.uv, 0.0), float scale = 5", "float",
        "sgm_checker({vector}, {scale})", t),
        "Checkerboard factor (0 or 1).", "Blender: Checker Texture / Unity: Checkerboard");
    doc(_add("Texture.brick", "vec2 uv = Geometry.uv, float scale = 5, float mortar = 0.05, float offset = 0.5, float ratio = 2",
        "float", "sgm_brick({uv}, {scale}, {mortar}, {offset}, {ratio})", t),
        "Bricks factor: 1 on the bricks, 0 in the mortar.", "Blender: Brick Texture");
    doc(_add("Texture.wave", "vec3 vector = vec3(Geometry.uv, 0.0), float scale = 5, float phase = 0, "
        "@type: bands|rings, @profile: sine|saw|triangle", "float",
        "sgm_wave({vector}, {scale}, {phase}, {#type}, {#profile})", t),
        "Bands or rings.", "Blender: Wave Texture");
    doc(_add("Texture.magic", "vec3 vector = vec3(Geometry.uv, 0.0), float scale = 5, int depth = 2, float distortion = 1",
        "vec3", "sgm_magic({vector}, {scale}, {depth}, {distortion})", t),
        "Psychedelic color pattern.", "Blender: Magic Texture");
    doc(_add("Texture.voronoi", "genP vector = Geometry.uv, float scale = 5, float randomness = 1, float smoothness = 0.5, "
        "@feature: f1|f2|edge|smooth_f1|cell", "float",
        "sgm_voronoi({vector}, {scale}, {randomness}, {smoothness}, {#feature})", t),
        "Worley / cells: distance to the closest points (f1, f2), edges (f2 - f1), "
        "smooth f1, or a random value per cell.", "Blender: Voronoi Texture / Unity: Voronoi");
    doc(_add("Texture.white_noise", "gen vector = Geometry.uv", "float", "sgm_white({vector})", { "hash" }),
        "Random value per input value.", "Blender: White Noise Texture");
}

// ---------------------------------------------------------------- Noise (FastNoiseLite)

namespace {

char const* const noise_common =
    "genP p = Geometry.uv, float frequency = 1, int seed = 1337, int octaves = 3, float lacunarity = 2, "
    "float gain = 0.5, float weighted_strength = 0, float ping_pong = 2, "
    "@fractal: none|fbm|ridged|ping_pong, @range: unit|signed";

std::string upper(std::string s)
{
    for (char& c : s)
        c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

Emitter noiseEmitter(std::string const& fnl_type)
{
    return [fnl_type](NodeDef const& node, EmitArgs& a, EmitContext& ctx) -> Value {
        int const dim = width(a.gen);
        bool const cellular = fnl_type == "CELLULAR";
        std::string const fractal = a.opt[node.optionIndex("fractal")];
        std::string name = "sgm_noise_" + fnl_type + "_" + fractal;
        std::string dist, ret;
        if (cellular) {
            dist = a.opt[node.optionIndex("distance")];
            ret = a.opt[node.optionIndex("return")];
            name += "_" + dist + "_" + ret;
        }
        name += "_" + std::to_string(dim) + "d";
        for (char& c : name)
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));

        static char const* const fractals[] = { "NONE", "FBM", "RIDGED", "PINGPONG" };
        int const fi = a.opt_index[node.optionIndex("fractal")];
        std::string code = "float " + name + "(" + glslName(a.gen) +
            " p, float freq, int seed, int oct, float lac, float gain, float ws, float pp, float jit)\n{\n"
            "    fnl_state s = fnlCreateState(seed);\n"
            "    s.noise_type = FNL_NOISE_" + fnl_type + ";\n"
            "    s.fractal_type = FNL_FRACTAL_" + fractals[fi] + ";\n"
            "    s.frequency = freq;\n"
            "    s.octaves = oct;\n"
            "    s.lacunarity = lac;\n"
            "    s.gain = gain;\n"
            "    s.weighted_strength = ws;\n"
            "    s.ping_pong_strength = pp;\n";
        if (cellular) {
            static char const* const dists[] = { "EUCLIDEAN", "EUCLIDEANSQ", "MANHATTAN", "HYBRID" };
            static char const* const rets[] = { "DISTANCE", "CELLVALUE", "DISTANCE2", "DISTANCE2ADD",
                "DISTANCE2SUB", "DISTANCE2MUL", "DISTANCE2DIV" };
            code += std::string("    s.cellular_distance_func = FNL_CELLULAR_DISTANCE_") +
                dists[a.opt_index[node.optionIndex("distance")]] + ";\n";
            code += std::string("    s.cellular_return_type = FNL_CELLULAR_RETURN_TYPE_") +
                rets[a.opt_index[node.optionIndex("return")]] + ";\n";
            code += "    s.cellular_jitter_mod = jit;\n";
        }
        code += dim == 2 ? "    return fnlGetNoise2D(s, p.x, p.y);\n}\n"
                         : "    return fnlGetNoise3D(s, p.x, p.y, p.z);\n}\n";
        ctx.defineHelper(name, code, { "fnl" });

        auto in = [&](char const* n) -> std::string {
            int i = node.inputIndex(n);
            return i >= 0 ? a.in[i].code : "1.0";
        };
        std::string call = name + "(" + in("p") + ", " + in("frequency") + ", " + in("seed") + ", " +
            in("octaves") + ", " + in("lacunarity") + ", " + in("gain") + ", " + in("weighted_strength") + ", " +
            in("ping_pong") + ", " + in("jitter") + ")";
        Value v;
        v.type = Type::Float;
        bool const unit = a.opt[node.optionIndex("range")] == "unit";
        v.code = unit ? "(" + call + " * 0.5 + 0.5)" : call;
        return v;
    };
}

} // namespace

void NodeLibrary::_noise()
{
    struct Def { char const* name; char const* fnl; char const* doc; };
    Def const defs[] = {
        { "simplex", "OPENSIMPLEX2", "OpenSimplex2 gradient noise, smooth & isotropic. The usual choice." },
        { "simplex_s", "OPENSIMPLEX2S", "OpenSimplex2S: smoother, slightly slower variant of simplex." },
        { "perlin", "PERLIN", "Classic Perlin gradient noise." },
        { "value", "VALUE", "Value noise: blockier look." },
        { "value_cubic", "VALUE_CUBIC", "Value noise with cubic interpolation." },
    };
    for (auto const& d : defs) {
        NodeDef& n = _add(std::string("Noise.") + d.name, noise_common, "float", "");
        n.emit = noiseEmitter(d.fnl);
        n.doc = std::string(d.doc) + " 2D or 3D depending on p. Range [0, 1] by default (range: signed for [-1, 1]).";
        n.equivalent = std::string("FastNoiseLite ") + d.fnl + " / Blender: Noise Texture / Unity: Gradient Noise";
    }
    NodeDef& cell = _add("Noise.cellular", std::string(noise_common) + ", float jitter = 1, "
        "@distance: euclidean|euclidean_sq|manhattan|hybrid, "
        "@return: distance|cell_value|distance2|distance2_add|distance2_sub|distance2_mul|distance2_div", "float", "");
    cell.emit = noiseEmitter("CELLULAR");
    cell.doc = "Cellular (Worley) noise from FastNoiseLite. 'return' chooses the distance or the cell value.";
    cell.equivalent = "FastNoiseLite CELLULAR / Blender: Voronoi Texture / Unity: Voronoi";

    NodeDef& warp = _add("Noise.warp", "genP p = Geometry.uv, float amplitude = 0.1, float frequency = 1, int seed = 1337, "
        "int octaves = 3, float lacunarity = 2, float gain = 0.5, "
        "@type: simplex|simplex_reduced|gradient, @fractal: none|progressive|independent", "gen", "");
    warp.doc = "Domain warp: returns p displaced by noise (up to 'amplitude'). Feed the result to another noise.";
    warp.equivalent = "FastNoiseLite DomainWarp / Blender: Noise Texture > Distortion";
    warp.emit = [](NodeDef const& node, EmitArgs& a, EmitContext& ctx) -> Value {
        int const dim = width(a.gen);
        static char const* const types[] = { "OPENSIMPLEX2", "OPENSIMPLEX2_REDUCED", "BASICGRID" };
        static char const* const fractals[] = { "NONE", "DOMAIN_WARP_PROGRESSIVE", "DOMAIN_WARP_INDEPENDENT" };
        int const ti = a.opt_index[node.optionIndex("type")];
        int const fi = a.opt_index[node.optionIndex("fractal")];
        std::string const vt = glslName(a.gen);
        std::string name = "sgm_warp_" + a.opt[node.optionIndex("type")] + "_" + a.opt[node.optionIndex("fractal")] +
            "_" + std::to_string(dim) + "d";
        std::string code = vt + " " + name + "(" + vt +
            " p, float amp, float freq, int seed, int oct, float lac, float gain)\n{\n"
            "    fnl_state s = fnlCreateState(seed);\n"
            "    s.domain_warp_type = FNL_DOMAIN_WARP_" + types[ti] + ";\n"
            "    s.fractal_type = FNL_FRACTAL_" + fractals[fi] + ";\n"
            "    s.domain_warp_amp = amp;\n"
            "    s.frequency = freq;\n"
            "    s.octaves = oct;\n"
            "    s.lacunarity = lac;\n"
            "    s.gain = gain;\n";
        if (dim == 2)
            code += "    float x = p.x, y = p.y;\n    fnlDomainWarp2D(s, x, y);\n    return vec2(x, y);\n}\n";
        else
            code += "    float x = p.x, y = p.y, z = p.z;\n    fnlDomainWarp3D(s, x, y, z);\n    return vec3(x, y, z);\n}\n";
        ctx.defineHelper(name, code, { "fnl" });
        auto in = [&](char const* n) { return a.in[node.inputIndex(n)].code; };
        Value v;
        v.type = a.gen;
        v.code = name + "(" + in("p") + ", " + in("amplitude") + ", " + in("frequency") + ", " + in("seed") + ", " +
            in("octaves") + ", " + in("lacunarity") + ", " + in("gain") + ")";
        return v;
    };
}

// ---------------------------------------------------------------- Color

void NodeLibrary::_color()
{
    auto doc = [](NodeDef& n, char const* d, char const* eq) { n.doc = d; n.equivalent = eq; };

    NodeDef& mix = _add("Color.mix", "color a, color b, float fac = 0.5, "
        "@mode: mix|add|multiply|screen|overlay|darken|lighten|difference|exclusion|subtract|divide|dodge|burn|"
        "soft_light|linear_light|hue|saturation|color|value", "vec3", "");
    doc(mix, "Blends b over a with a blend mode, by fac.", "Blender: Mix (Color) / Unity: Blend");
    mix.emit = [](NodeDef const& node, EmitArgs& a, EmitContext& ctx) -> Value {
        std::string const mode = a.opt[node.optionIndex("mode")];
        if (mode == "mix") {
            std::string t = "mix({a}, {b}, {fac})";
            return expandTemplate(node, a, ctx, &t);
        }
        ctx.require("blend");
        std::string t = "mix({a}, sgm_blend_" + mode + "({a}, {b}), {fac})";
        return expandTemplate(node, a, ctx, &t);
    };

    NodeDef& ramp = _add("Color.ramp", "float fac, ramp stops, @interpolation: linear|ease|constant", "vec3", "");
    doc(ramp, "Maps fac to a gradient of colors: [0.0: #000000, 0.5: #ff8000, 1.0: #ffffff]. "
        "The result is a color (vec3), rgba if a stop has alpha, or a float if all stops are numbers.",
        "Blender: Color Ramp / Unity: Sample Gradient");
    ramp.emit = [](NodeDef const& node, EmitArgs& a, EmitContext& ctx) -> Value {
        std::string const interp = a.opt[node.optionIndex("interpolation")];
        size_t const n = a.ramp.size();
        std::string const t = glslName(a.ramp_type);
        std::string name = "sgm_ramp_" + interp + "_" + std::to_string(n) + "_" + t;
        std::string code = t + " " + name + "(float f";
        for (size_t i = 0; i < n; ++i)
            code += ", float p" + std::to_string(i) + ", " + t + " c" + std::to_string(i);
        code += ")\n{\n";
        code += "    if (f <= p0) return c0;\n";
        for (size_t i = 0; i + 1 < n; ++i) {
            std::string const s0 = std::to_string(i), s1 = std::to_string(i + 1);
            if (interp == "constant") {
                code += "    if (f < p" + s1 + ") return c" + s0 + ";\n";
            }
            else {
                std::string w = "(f - p" + s0 + ") / max(p" + s1 + " - p" + s0 + ", 1.0e-6)";
                if (interp == "ease")
                    w = "smoothstep(0.0, 1.0, " + w + ")";
                code += "    if (f < p" + s1 + ") return mix(c" + s0 + ", c" + s1 + ", " + w + ");\n";
            }
        }
        code += "    return c" + std::to_string(n - 1) + ";\n}\n";
        ctx.defineHelper(name, code, {});
        Value v;
        v.type = a.ramp_type;
        v.code = name + "(" + a.in[node.inputIndex("fac")].code;
        for (auto const& [p, c] : a.ramp)
            v.code += ", " + p.code + ", " + c.code;
        v.code += ")";
        return v;
    };

    std::vector<std::string> const hsv = { "hsv" };
    doc(_add("Color.hsv_adjust", "color color, float hue = 0, float saturation = 1, float value = 1, float fac = 1",
        "vec3", "sgm_hsv_adjust({color}, {hue}, {saturation}, {value}, {fac})", hsv),
        "Shifts the hue (0: none, 1: full turn), scales saturation & value.", "Blender: Hue/Saturation/Value / Unity: Hue");
    doc(_add("Color.rgb_to_hsv", "color color", "vec3", "sgm_rgb_to_hsv({color})", hsv),
        "RGB to HSV (all 0 to 1).", "Blender: Separate Color (HSV) / Unity: Colorspace Conversion");
    doc(_add("Color.hsv_to_rgb", "vec3 hsv", "vec3", "sgm_hsv_to_rgb({hsv})", hsv),
        "HSV to RGB.", "Blender: Combine Color (HSV)");
    doc(_add("Color.hsv", "float h = 0, float s = 1, float v = 1", "vec3", "sgm_hsv_to_rgb(vec3({h}, {s}, {v}))", hsv),
        "Color from hue, saturation & value.", "Blender: Combine Color (HSV)");
    doc(_add("Color.separate_hsv", "color color, @channel: h|s|v", "float",
        "sgm_rgb_to_hsv({color}).{?channel:x|y|z}", hsv),
        "One HSV channel of a color.", "Blender: Separate Color (HSV)");
    doc(_add("Color.rgb", "float r = 0, float g = 0, float b = 0", "vec3", "vec3({r}, {g}, {b})"),
        "Color from components.", "Blender: Combine Color / Unity: Combine");
    doc(_add("Color.rgba", "color color, float alpha = 1", "vec4", "vec4({color}, {alpha})"),
        "Color with alpha.", "Unity: Combine");
    doc(_add("Color.invert", "color color, float fac = 1", "vec3", "mix({color}, 1.0 - {color}, {fac})"),
        "Inverted color.", "Blender: Invert Color / Unity: Invert Colors");
    doc(_add("Color.bright_contrast", "color color, float bright = 0, float contrast = 0", "vec3",
        "sgm_bright_contrast({color}, {bright}, {contrast})", { "color" }),
        "Brightness & contrast.", "Blender: Brightness/Contrast / Unity: Contrast");
    doc(_add("Color.gamma", "color color, float gamma = 1", "vec3", "pow(max({color}, vec3(0.0)), vec3({gamma}))"),
        "Gamma curve.", "Blender: Gamma");
    doc(_add("Color.saturation", "color color, float amount = 1", "vec3",
        "mix(vec3(sgm_luminance({color})), {color}, {amount})", { "luminance" }),
        "Saturation: 0 is grey, 1 unchanged.", "Unity: Saturation");
    doc(_add("Color.blackbody", "float temperature = 1500", "vec3", "sgm_blackbody({temperature})", { "color" }),
        "Color of a black body at a temperature in Kelvin (fire: 1000-2500).", "Blender: Blackbody");
    doc(_add("Color.luminance", "color color", "float", "sgm_luminance({color})", { "luminance" }),
        "Perceived brightness.", "Blender: RGB to BW");
    doc(_add("Color.posterize", "gen value, gen steps = 4", "gen", "(floor({value} * {steps}) / {steps})"),
        "Quantizes to a number of steps.", "Unity: Posterize");
    doc(_add("Color.srgb_to_linear", "color color", "vec3", "sgm_srgb_to_linear({color})", { "color" }),
        "sRGB to linear.", "Unity: Colorspace Conversion");
    doc(_add("Color.linear_to_srgb", "color color", "vec3", "sgm_linear_to_srgb({color})", { "color" }),
        "Linear to sRGB.", "Unity: Colorspace Conversion");
}

// ---------------------------------------------------------------- Math

void NodeLibrary::_math()
{
    auto un = [this](char const* name, char const* glsl, char const* doc) {
        NodeDef& n = _add(std::string("Math.") + name, "gen value", "gen", std::string(glsl) + "({value})");
        n.doc = doc;
        n.equivalent = "Blender: Math / Unity: Math";
    };
    auto bin = [this](char const* name, char const* tmpl, char const* doc) {
        NodeDef& n = _add(std::string("Math.") + name, "gen a, gen b", "gen", tmpl);
        n.doc = doc;
        n.equivalent = "Blender: Math / Unity: Math";
    };
    bin("add", "({a} + {b})", "a + b");
    bin("subtract", "({a} - {b})", "a - b");
    bin("multiply", "({a} * {b})", "a * b");
    bin("divide", "({a} / {b})", "a / b");
    bin("min", "min({a}, {b})", "Smallest value.");
    bin("max", "max({a}, {b})", "Largest value.");
    bin("atan2", "atan({a}, {b})", "Angle of (x = b, y = a).");
    un("sqrt", "sqrt", "Square root.");
    un("inv_sqrt", "inversesqrt", "1 / sqrt(value).");
    un("abs", "abs", "Absolute value.");
    un("sign", "sign", "-1, 0 or 1.");
    un("exp", "exp", "e^value.");
    un("floor", "floor", "Rounds down.");
    un("ceil", "ceil", "Rounds up.");
    un("fract", "fract", "Fractional part.");
    un("trunc", "trunc", "Rounds towards zero.");
    un("round", "round", "Rounds to the nearest integer.");
    un("sin", "sin", "Sine (radians).");
    un("cos", "cos", "Cosine (radians).");
    un("tan", "tan", "Tangent (radians).");
    un("asin", "asin", "Arc sine.");
    un("acos", "acos", "Arc cosine.");
    un("atan", "atan", "Arc tangent.");
    un("sinh", "sinh", "Hyperbolic sine.");
    un("cosh", "cosh", "Hyperbolic cosine.");
    un("tanh", "tanh", "Hyperbolic tangent.");
    un("radians", "radians", "Degrees to radians.");
    un("degrees", "degrees", "Radians to degrees.");
    auto add = [this](char const* name, char const* sig, char const* tmpl, char const* doc,
        std::vector<std::string> helpers = {}) {
        NodeDef& n = _add(std::string("Math.") + name, sig, "gen", tmpl, std::move(helpers));
        n.doc = doc;
        n.equivalent = "Blender: Math / Unity: Math";
    };
    std::vector<std::string> const m = { "math" };
    add("power", "gen base, gen exponent = 2", "pow({base}, {exponent})", "base^exponent.");
    add("log", "gen value, gen base = 2.718281828", "(log({value}) / log({base}))", "Logarithm (natural by default).");
    add("negate", "gen value", "(-{value})", "-value.");
    add("reciprocal", "gen value", "(1.0 / {value})", "1 / value.");
    add("one_minus", "gen value", "(1.0 - {value})", "1 - value.");
    add("saturate", "gen value", "clamp({value}, 0.0, 1.0)", "Clamps to [0, 1].");
    add("clamp", "gen value, gen min = 0, gen max = 1", "clamp({value}, {min}, {max})", "Clamps to [min, max].");
    add("mod", "gen a, gen b = 1", "mod({a}, {b})", "Floored modulo.");
    add("smooth_min", "gen a, gen b, gen distance = 0.1", "sgm_smin({a}, {b}, {distance})", "Smooth minimum.", m);
    add("smooth_max", "gen a, gen b, gen distance = 0.1", "sgm_smax({a}, {b}, {distance})", "Smooth maximum.", m);
    add("snap", "gen value, gen increment = 0.1", "sgm_snap({value}, {increment})", "Rounds down to a multiple of increment.", m);
    add("wrap", "gen value, gen min = 0, gen max = 1", "sgm_wrap({value}, {min}, {max})", "Wraps into [min, max).", m);
    add("ping_pong", "gen value, gen scale = 1", "sgm_ping_pong({value}, {scale})", "Bounces between 0 and scale.", m);
    add("compare", "gen a, gen b, gen epsilon = 0.001", "sgm_compare({a}, {b}, {epsilon})", "1 if |a - b| <= epsilon, else 0.", m);
    add("step", "gen edge, gen value", "step({edge}, {value})", "0 below edge, 1 above.");
    add("smoothstep", "gen edge0, gen edge1, gen value", "smoothstep({edge0}, {edge1}, {value})", "Smooth Hermite step.");
    add("lerp", "gen a, gen b, gen t = 0.5", "mix({a}, {b}, {t})", "Linear interpolation.");
    add("multiply_add", "gen a, gen b, gen c", "({a} * {b} + {c})", "a * b + c.");
    add("remap", "gen value, gen from_min = 0, gen from_max = 1, gen to_min = 0, gen to_max = 1",
        "sgm_map_linear({value}, {from_min}, {from_max}, {to_min}, {to_max})", "Linear remap (unclamped).", { "map_range" });

    NodeDef& map = _add("Math.map_range", "gen value, gen from_min = 0, gen from_max = 1, gen to_min = 0, gen to_max = 1, "
        "gen steps = 4, @interpolation: linear|stepped|smoothstep|smootherstep", "gen", "", { "map_range" });
    map.doc = "Remaps value from [from_min, from_max] to [to_min, to_max]. Only 'linear' is unclamped.";
    map.equivalent = "Blender: Map Range / Unity: Remap";
    map.emit = [](NodeDef const& node, EmitArgs& a, EmitContext& ctx) -> Value {
        std::string const interp = a.opt[node.optionIndex("interpolation")];
        std::string t = "sgm_map_" + interp + "({value}, {from_min}, {from_max}, {to_min}, {to_max}" +
            (interp == "stepped" ? ", {steps})" : ")");
        return expandTemplate(node, a, ctx, &t);
    };
}

// ---------------------------------------------------------------- Vector

void NodeLibrary::_vector()
{
    auto add = [this](char const* name, char const* sig, char const* out, char const* tmpl, char const* doc,
        char const* eq, std::vector<std::string> helpers = {}) {
        NodeDef& n = _add(std::string("Vector.") + name, sig, out, tmpl, std::move(helpers));
        n.doc = doc;
        n.equivalent = eq;
    };
    std::vector<std::string> const r = { "rotate" };
    std::vector<std::string> const nrm = { "normal" };
    add("dot", "genV a, genV b", "float", "dot({a}, {b})", "Dot product.", "Blender: Vector Math > Dot / Unity: Dot Product");
    add("cross", "vec3 a, vec3 b", "vec3", "cross({a}, {b})", "Cross product.", "Blender: Vector Math > Cross / Unity: Cross Product");
    add("length", "genV v", "float", "length({v})", "Length.", "Blender: Vector Math > Length / Unity: Length");
    add("distance", "genV a, genV b", "float", "distance({a}, {b})", "Distance between points.", "Blender: Vector Math > Distance / Unity: Distance");
    add("normalize", "genV v", "gen", "normalize({v})", "Unit vector.", "Blender: Vector Math > Normalize / Unity: Normalize");
    add("reflect", "genV incident, genV normal", "gen", "reflect({incident}, {normal})", "Reflection.", "Blender: Vector Math > Reflect / Unity: Reflection");
    add("refract", "genV incident, genV normal, float eta = 0.67", "gen", "refract({incident}, {normal}, {eta})", "Refraction.", "Blender: Vector Math > Refract");
    add("faceforward", "genV n, genV incident, genV nref", "gen", "faceforward({n}, {incident}, {nref})", "Orients n against incident.", "Blender: Vector Math > Faceforward");
    add("project", "genV a, genV b", "gen", "sgm_project({a}, {b})", "Projection of a onto b.", "Blender: Vector Math > Project / Unity: Projection", { "math" });
    add("scale", "genV v, float scale = 1", "gen", "({v} * {scale})", "v * scale.", "Blender: Vector Math > Scale");
    add("rotate", "vec3 vector, vec3 center = vec3(0.0), vec3 axis = vec3(0.0, 0.0, 1.0), float angle = 0", "vec3",
        "sgm_rotate_axis({vector}, {center}, {axis}, {angle})", "Rotation around an axis (radians).",
        "Blender: Vector Rotate (Axis Angle) / Unity: Rotate About Axis", r);
    add("rotate_euler", "vec3 vector, vec3 center = vec3(0.0), vec3 rotation = vec3(0.0)", "vec3",
        "sgm_rotate_euler({vector}, {center}, {rotation})", "Euler XYZ rotation (radians).", "Blender: Vector Rotate (Euler)", r);
    add("mapping", "vec3 vector, vec3 location = vec3(0.0), vec3 rotation = vec3(0.0), vec3 scale = vec3(1.0), "
        "@type: point|texture|vector|normal", "vec3", "sgm_mapping({vector}, {location}, {rotation}, {scale}, {#type})",
        "Translate, rotate & scale.", "Blender: Mapping", r);
    add("combine", "float x = 0, float y = 0, float z = 0", "vec3", "vec3({x}, {y}, {z})", "vec3 from components (use .x, .y, .z to separate).",
        "Blender: Combine XYZ / Unity: Combine");
    add("combine2", "float x = 0, float y = 0", "vec2", "vec2({x}, {y})", "vec2 from components.", "Unity: Vector 2");
    add("bump", "float height, float strength = 1, float distance = 1", "vec3", "sgm_bump({height}, {strength}, {distance})",
        "World normal perturbed by a height value (plug into output.normal).", "Blender: Bump / Unity: Normal From Height", nrm);
    add("normal_map", "color color, float strength = 1", "vec3", "sgm_normal_map({color}, {strength})",
        "World normal from a tangent space normal map color.", "Blender: Normal Map / Unity: Normal Unpack + Strength", nrm);
    add("normal_blend", "vec3 a, vec3 b", "vec3", "sgm_normal_blend({a}, {b})",
        "Blends two tangent space normals.", "Unity: Normal Blend", nrm);

    NodeDef& tr = _add("Vector.transform", "vec3 vector, @from: object|world|view, @to: world|object|view, "
        "@type: point|vector|normal", "vec3", "");
    tr.doc = "Changes the space of a point, vector or normal.";
    tr.equivalent = "Blender: Vector Transform / Unity: Transform";
    tr.emit = [](NodeDef const& node, EmitArgs& a, EmitContext& ctx) -> Value {
        std::string const from = a.opt[node.optionIndex("from")];
        std::string const to = a.opt[node.optionIndex("to")];
        std::string const type = a.opt[node.optionIndex("type")];
        auto toWorld = [](std::string const& space) -> std::string {
            if (space == "object") return "u_Model";
            if (space == "view") return "inverse(u_View)";
            return "";
        };
        std::string const w = type == "point" ? "1.0" : "0.0";
        std::string expr = "vec4({vector}, " + w + ")";
        if (from != to) {
            std::string const mf = toWorld(from);
            std::string const mt = toWorld(to);
            if (!mf.empty()) expr = "(" + mf + " * " + expr + ")";
            if (!mt.empty()) expr = "(inverse(" + mt + ") * " + expr + ")";
        }
        std::string t = type == "normal" ? "normalize(" + expr + ".xyz)" : "(" + expr + ".xyz)";
        return expandTemplate(node, a, ctx, &t);
    };
}

// ---------------------------------------------------------------- UV

void NodeLibrary::_uv()
{
    auto add = [this](char const* name, char const* sig, char const* tmpl, char const* doc, char const* eq,
        std::vector<std::string> helpers = { "uv" }) {
        NodeDef& n = _add(std::string("UV.") + name, sig, "vec2", tmpl, std::move(helpers));
        n.doc = doc;
        n.equivalent = eq;
    };
    add("tiling_offset", "vec2 uv = Geometry.uv, vec2 tiling = vec2(1.0), vec2 offset = vec2(0.0)",
        "({uv} * {tiling} + {offset})", "uv * tiling + offset.", "Unity: Tiling And Offset", {});
    add("rotate", "vec2 uv = Geometry.uv, vec2 center = vec2(0.5), float angle = 0",
        "sgm_uv_rotate({uv}, {center}, {angle})", "Rotation around center (radians).", "Unity: Rotate");
    add("polar", "vec2 uv = Geometry.uv, vec2 center = vec2(0.5), float radial_scale = 1, float length_scale = 1",
        "sgm_polar({uv}, {center}, {radial_scale}, {length_scale})", "Polar coordinates: x = radius, y = angle (turns).",
        "Unity: Polar Coordinates");
    add("twirl", "vec2 uv = Geometry.uv, vec2 center = vec2(0.5), float strength = 10, vec2 offset = vec2(0.0)",
        "sgm_twirl({uv}, {center}, {strength}, {offset})", "Swirl around center.", "Unity: Twirl");
    add("spherize", "vec2 uv = Geometry.uv, vec2 center = vec2(0.5), float strength = 10, vec2 offset = vec2(0.0)",
        "sgm_spherize({uv}, {center}, {strength}, {offset})", "Fish-eye distortion.", "Unity: Spherize");
    add("radial_shear", "vec2 uv = Geometry.uv, vec2 center = vec2(0.5), vec2 strength = vec2(10.0), vec2 offset = vec2(0.0)",
        "sgm_radial_shear({uv}, {center}, {strength}, {offset})", "Radial shear distortion.", "Unity: Radial Shear");
    add("flipbook", "vec2 uv = Geometry.uv, float width = 4, float height = 4, float tile = 0",
        "sgm_flipbook({uv}, {width}, {height}, {tile})", "UV of a tile of a sprite sheet (from the top left).", "Unity: Flipbook");
    add("parallax", "vec2 uv = Geometry.uv, float height = 0, float amplitude = 0.05",
        "sgm_parallax({uv}, {height}, {amplitude})", "Parallax offset from a height value.", "Unity: Parallax Mapping",
        { "view_ts" });
    add("scroll", "vec2 uv = Geometry.uv, vec2 speed = vec2(0.1, 0.0)", "({uv} + u_Time * {speed})",
        "Scrolls uv over time.", "Unity: Tiling And Offset + Time", {});
}

// ---------------------------------------------------------------- Shapes

void NodeLibrary::_shapes()
{
    auto add = [this](char const* name, char const* sig, char const* tmpl, char const* doc, char const* eq) {
        NodeDef& n = _add(std::string("Shapes.") + name, sig, "float", tmpl, { "shapes" });
        n.doc = doc;
        n.equivalent = eq;
    };
    add("rectangle", "vec2 uv = Geometry.uv, float width = 0.5, float height = 0.5",
        "sgm_rectangle({uv}, {width}, {height})", "Antialiased rectangle mask.", "Unity: Rectangle");
    add("rounded_rect", "vec2 uv = Geometry.uv, float width = 0.5, float height = 0.5, float radius = 0.1",
        "sgm_rounded_rect({uv}, {width}, {height}, {radius})", "Antialiased rounded rectangle mask.", "Unity: Rounded Rectangle");
    add("ellipse", "vec2 uv = Geometry.uv, float width = 0.5, float height = 0.5",
        "sgm_ellipse({uv}, {width}, {height})", "Antialiased ellipse mask.", "Unity: Ellipse");
    add("polygon", "vec2 uv = Geometry.uv, float sides = 6, float width = 0.5, float height = 0.5",
        "sgm_polygon({uv}, {sides}, {width}, {height})", "Antialiased regular polygon mask.", "Unity: Polygon");
    add("sdf_circle", "vec2 p = Geometry.uv, vec2 center = vec2(0.5), float radius = 0.25",
        "sgm_sdf_circle({p}, {center}, {radius})", "Signed distance to a circle (negative inside).", "SDF");
    add("sdf_box", "vec2 p = Geometry.uv, vec2 center = vec2(0.5), vec2 half_size = vec2(0.25)",
        "sgm_sdf_box({p}, {center}, {half_size})", "Signed distance to a box.", "SDF");
    add("sdf_line", "vec2 p = Geometry.uv, vec2 a = vec2(0.25), vec2 b = vec2(0.75), float thickness = 0.01",
        "sgm_sdf_segment({p}, {a}, {b}, {thickness})", "Signed distance to a segment.", "SDF");
    add("sdf_fill", "float distance, float softness = 0",
        "sgm_sdf_fill({distance}, {softness})", "Mask from a signed distance (1 inside).", "SDF");
}

// ---------------------------------------------------------------- Utility

void NodeLibrary::_utility()
{
    NodeDef& d = _add("Utility.dither", "float value", "float", "sgm_dither({value})", { "dither" });
    d.doc = "Ordered (Bayer 4x4) dithering of a value to 0 or 1, e.g. for alpha clip fades.";
    d.equivalent = "Unity: Dither";
    NodeDef& h = _add("Utility.hash", "gen p = Geometry.uv", "float", "sgm_white({p})", { "hash" });
    h.doc = "Random value from a seed (float to vec4).";
    h.equivalent = "Blender: White Noise";
    NodeDef& rr = _add("Utility.random_range", "gen seed = Geometry.uv, float min = 0, float max = 1", "float",
        "mix({min}, {max}, sgm_white({seed}))", { "hash" });
    rr.doc = "Random value in [min, max].";
    rr.equivalent = "Unity: Random Range";
    NodeDef& tw = _add("Utility.time_wave", "float frequency = 1, float phase = 0, @shape: sine|square|saw|triangle", "float",
        "{?shape:(sin((u_Time * {frequency} + {phase}) * SGM_TAU) * 0.5 + 0.5)"
        "|step(0.5, fract(u_Time * {frequency} + {phase}))"
        "|fract(u_Time * {frequency} + {phase})"
        "|(1.0 - abs(fract(u_Time * {frequency} + {phase}) * 2.0 - 1.0))}");
    tw.doc = "Periodic 0..1 signal over time.";
    tw.equivalent = "Unity: Time > Sine Time";
}

// ---------------------------------------------------------------- Bare GLSL-like functions

void NodeLibrary::_aliases()
{
    auto un = [this](char const* name) {
        NodeDef& n = _add(name, "gen x", "gen", std::string(name) + "({x})");
        n.doc = "GLSL built-in.";
    };
    for (char const* f : { "abs", "floor", "ceil", "fract", "sin", "cos", "tan", "asin", "acos", "atan",
        "exp", "log", "sqrt", "sign", "round", "trunc" })
        un(f);
    auto add = [this](char const* name, char const* sig, char const* out, char const* tmpl) {
        NodeDef& n = _add(name, sig, out, tmpl);
        n.doc = "GLSL built-in.";
    };
    add("min", "gen a, gen b", "gen", "min({a}, {b})");
    add("max", "gen a, gen b", "gen", "max({a}, {b})");
    add("pow", "gen x, gen y", "gen", "pow({x}, {y})");
    add("mod", "gen x, gen y", "gen", "mod({x}, {y})");
    add("clamp", "gen x, gen lo = 0, gen hi = 1", "gen", "clamp({x}, {lo}, {hi})");
    add("saturate", "gen x", "gen", "clamp({x}, 0.0, 1.0)");
    add("mix", "gen a, gen b, gen t", "gen", "mix({a}, {b}, {t})");
    add("lerp", "gen a, gen b, gen t", "gen", "mix({a}, {b}, {t})");
    add("step", "gen edge, gen x", "gen", "step({edge}, {x})");
    add("smoothstep", "gen edge0, gen edge1, gen x", "gen", "smoothstep({edge0}, {edge1}, {x})");
    add("length", "genV v", "float", "length({v})");
    add("distance", "genV a, genV b", "float", "distance({a}, {b})");
    add("dot", "genV a, genV b", "float", "dot({a}, {b})");
    add("cross", "vec3 a, vec3 b", "vec3", "cross({a}, {b})");
    add("normalize", "genV v", "gen", "normalize({v})");
    add("reflect", "genV i, genV n", "gen", "reflect({i}, {n})");
}

// ---------------------------------------------------------------- Documentation

std::string NodeLibrary::markdown() const
{
    std::ostringstream out;
    std::string current_ns = "?";
    for (auto const& n : _nodes) {
        size_t dot = n.name.find('.');
        std::string ns = dot == std::string::npos ? "Built-in functions" : n.name.substr(0, dot);
        if (ns != current_ns) {
            current_ns = ns;
            out << "\n### " << ns << "\n\n";
            out << "| Node | Inputs (defaults) | Options | Output | Description | Equivalent |\n";
            out << "|---|---|---|---|---|---|\n";
        }
        std::string inputs, options;
        for (auto const& in : n.inputs) {
            if (!inputs.empty()) inputs += ", ";
            std::string t = in.kind == InputKind::Gen ? (n.gen_min == 2 && n.gen_max == 3 ? "vec2/vec3" :
                n.gen_min == 2 ? "vecN" : "float/vecN") : in.kind == InputKind::Ramp ? "ramp" : typeName(in.type);
            inputs += "`" + t + " " + in.name + (in.def_text.empty() ? "" : " = " + in.def_text) + "`";
        }
        for (auto const& o : n.options) {
            if (!options.empty()) options += "<br>";
            std::string vals;
            for (auto const& v : o.values) vals += (vals.empty() ? "" : " \\| ") + v;
            options += "`" + o.name + "`: " + vals;
        }
        std::string outType = n.out_gen ? "same as inputs" : typeName(n.out);
        if (n.name == "Color.ramp") outType = "color / rgba / float";
        out << "| `" << n.name << "` | " << (inputs.empty() ? "-" : inputs) << " | " << (options.empty() ? "-" : options)
            << " | " << outType << " | " << n.doc << " | " << n.equivalent << " |\n";
    }
    return out.str();
}

} // namespace sgm
