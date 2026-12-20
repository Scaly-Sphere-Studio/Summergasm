// Lua bindings of the pétanque minigame's classes (TerrainMap, PetanqueSim),
// see the README and lua/petanque.lua
#include "Petanque/PetanqueLua.hpp"
#include "Petanque/PetanqueSim.hpp"
#include "Petanque/GrassField.hpp"
#include "Petanque/TerrainSurface.hpp"
#include "lua_include.hpp"

using namespace SSS;
using namespace Petanque;

namespace {
    // Fields of a Lua table over a material (missing ones kept)
    void read_material(Material& m, sol::table const& t)
    {
        m.name = t.get_or("name", m.name);
        m.roll_friction = t.get_or("roll_friction", m.roll_friction);
        m.drag = t.get_or("drag", m.drag);
        m.restitution = t.get_or("restitution", m.restitution);
        m.absorb = t.get_or("absorb", m.absorb);
        m.deflection = t.get_or("deflection", m.deflection);
        m.softness = t.get_or("softness", m.softness);
        m.disturb_gain = t.get_or("disturb_gain", m.disturb_gain);
        m.grip = t.get_or("grip", m.grip);
        m.color_a = t.get_or("color_a", m.color_a);
        m.color_b = t.get_or("color_b", m.color_b);
        m.grain = t.get_or("grain", m.grain);
    }

    // A color: 0xRRGGBB, or a vec3 (sRGB 0-1)
    glm::vec3 read_color(sol::object const& o, glm::vec3 const& fallback)
    {
        if (o.is<glm::vec3>())
            return o.as<glm::vec3>();
        if (o.get_type() == sol::type::number) {
            uint32_t const rgb = static_cast<uint32_t>(o.as<double>());
            return glm::vec3((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff) / 255.f;
        }
        return fallback;
    }

    // Fields of a Lua table over a scuff (missing ones: the defaults)
    Scuff read_scuff(sol::table const& t)
    {
        Scuff s;
        s.center.x = t.get_or("x", s.center.x);
        s.center.y = t.get_or("y", s.center.y);
        s.radius = t.get_or("radius", s.radius);
        s.fray = t.get_or("fray", s.fray);
        s.feather = t.get_or("feather", s.feather);
        s.strength = t.get_or("strength", s.strength);
        s.patchiness = t.get_or("patchiness", s.patchiness);
        s.scratches = t.get_or("scratches", s.scratches);
        s.scratch_scale = t.get_or("scratch_scale", s.scratch_scale);
        s.angle = t.get_or("angle", s.angle);
        s.color_a = read_color(t["color_a"], s.color_a);
        s.color_b = read_color(t["color_b"], s.color_b);
        s.seed = static_cast<uint32_t>(t.get_or("seed", static_cast<int>(s.seed)));
        s.core_radius = t.get_or("core_radius", s.core_radius);
        return s;
    }

    sol::table material_table(sol::state_view lua, Material const& m)
    {
        sol::table t = lua.create_table();
        t["name"] = m.name;
        t["roll_friction"] = m.roll_friction;
        t["drag"] = m.drag;
        t["restitution"] = m.restitution;
        t["absorb"] = m.absorb;
        t["deflection"] = m.deflection;
        t["softness"] = m.softness;
        t["disturb_gain"] = m.disturb_gain;
        t["grip"] = m.grip;
        t["color_a"] = m.color_a;
        t["color_b"] = m.color_b;
        t["grain"] = m.grain;
        return t;
    }

    BallMods read_mods(sol::object const& o)
    {
        BallMods m;
        if (o.get_type() != sol::type::table)
            return m;
        sol::table const s = o.as<sol::table>();
        m.mass = s.get_or("mass", m.mass);
        m.restitution = s.get_or("restitution", m.restitution);
        m.absorb = s.get_or("absorb", m.absorb);
        m.roll_friction = s.get_or("roll_friction", m.roll_friction);
        m.drag = s.get_or("drag", m.drag);
        m.deflection = s.get_or("deflection", m.deflection);
        m.crater = s.get_or("crater", m.crater);
        m.air_drag = s.get_or("air_drag", m.air_drag);
        m.steer = s.get_or("steer", m.steer);
        m.spin = s.get_or("spin", m.spin);
        m.magnet = s.get_or("magnet", m.magnet);
        m.magnet_radius = s.get_or("magnet_radius", m.magnet_radius);
        m.ignore_material = s.get_or("ignore_material", m.ignore_material);
        m.ignore_as = s.get_or("ignore_as", m.ignore_as);
        m.paint_material = s.get_or("paint_material", m.paint_material);
        m.paint_radius = s.get_or("paint_radius", m.paint_radius);
        m.stick_on_land = s.get_or("stick_on_land", m.stick_on_land);
        return m;
    }

    BallKind kind_of(std::string const& kind)
    {
        return kind == "cochonnet" ? BallKind::Cochonnet : BallKind::Boule;
    }

    // Flat {x1, y1, z1, x2, ...} to points
    std::vector<glm::vec3> read_points(sol::object const& o)
    {
        std::vector<glm::vec3> points;
        if (o.get_type() != sol::type::table)
            return points;
        sol::table const t = o.as<sol::table>();
        size_t const n = t.size();
        for (size_t i = 1; i + 2 <= n; i += 3)
            points.emplace_back(t.get_or(i, 0.f), t.get_or(i + 1, 0.f), t.get_or(i + 2, 0.f));
        return points;
    }
}

namespace {
    uint32_t hash2(int x, int y, uint32_t seed)
    {
        uint32_t h = static_cast<uint32_t>(x) * 374761393U + static_cast<uint32_t>(y) * 668265263U + seed * 2246822519U;
        h = (h ^ (h >> 13)) * 1274126177U;
        return h ^ (h >> 16);
    }
    // Value noise tiling every period lattice cells, 0-1
    float tiled_noise(float x, float y, int period, uint32_t seed)
    {
        int const xi = static_cast<int>(std::floor(x)), yi = static_cast<int>(std::floor(y));
        float const fx = x - xi, fy = y - yi;
        auto const at = [&](int i, int j) {
            return (hash2(((i % period) + period) % period, ((j % period) + period) % period, seed) & 0xffff) / 65535.f;
        };
        float const ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy);
        float const a = at(xi, yi), b = at(xi + 1, yi), c = at(xi, yi + 1), d = at(xi + 1, yi + 1);
        return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy;
    }
    glm::vec3 rgb_of(int rgb)
    {
        return glm::vec3((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff) / 255.f;
    }
    SSS::RGBA32 pixel(glm::vec3 c, float a)
    {
        SSS::RGBA32 p;
        p.r = static_cast<uint8_t>(std::clamp(c.r, 0.f, 1.f) * 255.f + 0.5f);
        p.g = static_cast<uint8_t>(std::clamp(c.g, 0.f, 1.f) * 255.f + 0.5f);
        p.b = static_cast<uint8_t>(std::clamp(c.b, 0.f, 1.f) * 255.f + 0.5f);
        p.a = static_cast<uint8_t>(std::clamp(a, 0.f, 1.f) * 255.f + 0.5f);
        return p;
    }
    GL::Texture::Shared make_texture(int w, int h, std::function<SSS::RGBA32(int, int)> const& f)
    {
        std::vector<SSS::RGBA32> px(static_cast<size_t>(w) * h);
        for (int y = 0; y < h; ++y)
            for (int x = 0; x < w; ++x)
                px[static_cast<size_t>(y) * w + x] = f(x, y);
        GL::Texture::Shared tex = GL::Texture::create();
        tex->editRawPixels(px.data(), w, h);
        return tex;
    }
}

void petanque_setup_lua(sol::state& lua)
{
    // Procedural textures of the minigame (no art needed to play)
    sol::table tex = lua.create_named_table("petanque_tex");
    // ball(size, base 0xRRGGBB, line 0xRRGGBB, "boule" | "cochonnet", [seed]): tileable,
    // repeating (for SceneRenderer:setSphere / setRoll)
    tex["ball"] = [](int size, int base, int line, std::string const& pattern, sol::optional<int> seed_) {
        size = std::clamp(size, 16, 1024);
        uint32_t const seed = static_cast<uint32_t>(seed_.value_or(1));
        glm::vec3 const cb = rgb_of(base), cl = rgb_of(line);
        bool const wood = pattern == "cochonnet";
        GL::Texture::Shared t = make_texture(size, size, [&](int x, int y) {
            float const u = (x + 0.5f) / size, v = (y + 0.5f) / size;
            glm::vec3 c;
            if (wood) {
                // Wood: grain bands along v, wavy
                float const warp = tiled_noise(u * 4.f, v * 4.f, 4, seed) * 0.8f;
                float const band = 0.5f + 0.5f * std::sin((v * 6.f + warp) * 6.2831853f);
                float const fine = tiled_noise(u * 32.f, v * 32.f, 32, seed + 3);
                c = glm::mix(cb, cl, 0.55f * band * band + 0.25f * fine);
            }
            else {
                // Brushed steel: streaks along u, engraved stripes (2 bands of
                // latitude, 1 of longitude), tiling
                float const streak = tiled_noise(u * 3.f, v * 64.f, 64, seed) * 0.6f
                    + tiled_noise(u * 6.f, v * 128.f, 128, seed + 1) * 0.4f;
                c = cb * (0.82f + 0.3f * streak);
                auto const groove = [](float d, float width) {
                    return std::clamp(1.f - std::abs(d) / width, 0.f, 1.f);
                };
                float const g = std::max({ groove(std::fmod(v + 1.f, 0.5f) - 0.25f, 0.018f),
                    groove(std::fmod(u + 1.f, 1.f) - 0.5f, 0.015f),
                    groove(std::fmod(u + 1.f, 1.f) - 0.0f, 0.015f) });
                c = glm::mix(c, cl, g * 0.9f);
            }
            return pixel(c, 1.f);
        });
        t->setRepeat(true);
        return t;
    };
    // compose_boule(out, material | nil, grooves | nil, tint 0xRRGGBB, [seed]):
    // draws into out (repeating) the material image tinted (multiplied by
    // tint; nil: procedural brushed steel), the grooves image over it by its
    // alpha (not tinted). Both images tile; out takes the material's size
    // (else the grooves', else 128). Returns false while a given image is
    // still loading (drawn without it): call again until true.
    tex["compose_boule"] = [](GL::Texture* out, sol::object const& material_, sol::object const& grooves_,
        int tint, sol::optional<int> seed_) {
        if (!out)
            return true;
        uint32_t const seed = static_cast<uint32_t>(seed_.value_or(1));
        // Pixels of a loaded image, nullptr if none or still loading
        bool pending = false;
        auto const image = [&](sol::object const& o, int& w, int& h) -> SSS::RGBA32 const* {
            if (!o.is<GL::Texture*>() || !o.as<GL::Texture*>())
                return nullptr;
            GL::Texture const* t = o.as<GL::Texture*>();
            t->getCurrentDimensions(w, h);
            if (w <= 0 || h <= 0 || t->getFrames().empty()
                || t->getRawPixels(0).size() < static_cast<size_t>(w) * h) {
                pending = true;
                return nullptr;
            }
            return t->getRawPixels(0).data();
        };
        int mw = 0, mh = 0, gw = 0, gh = 0;
        SSS::RGBA32 const* mat = image(material_, mw, mh);
        SSS::RGBA32 const* grv = image(grooves_, gw, gh);
        int const w = mat ? mw : grv ? gw : 128;
        int const h = mat ? mh : grv ? gh : 128;
        glm::vec3 const ct = rgb_of(tint);
        std::vector<SSS::RGBA32> px(static_cast<size_t>(w) * h);
        for (int y = 0; y < h; ++y) {
            for (int x = 0; x < w; ++x) {
                glm::vec3 c;
                if (mat) {
                    SSS::RGBA32 const p = mat[static_cast<size_t>(y) * w + x];
                    c = glm::vec3(p.r, p.g, p.b) / 255.f;
                }
                else {
                    // Brushed steel: streaks along u
                    float const u = (x + 0.5f) / w, v = (y + 0.5f) / h;
                    float const streak = tiled_noise(u * 3.f, v * 64.f, 64, seed) * 0.6f
                        + tiled_noise(u * 6.f, v * 128.f, 128, seed + 1) * 0.4f;
                    c = glm::vec3(0.82f + 0.3f * streak);
                }
                c *= ct;
                if (grv) {
                    SSS::RGBA32 const g = grv[static_cast<size_t>(y * gh / h) * gw + (x * gw / w)];
                    c = glm::mix(c, glm::vec3(g.r, g.g, g.b) / 255.f, g.a / 255.f);
                }
                px[static_cast<size_t>(y) * w + x] = pixel(c, 1.f);
            }
        }
        out->editRawPixels(px.data(), w, h);
        out->setRepeat(true);
        return !pending;
    };
    // shadow(size): soft black disc
    tex["shadow"] = [](int size) {
        size = std::clamp(size, 8, 512);
        return make_texture(size, size, [&](int x, int y) {
            float const d = std::hypot((x + 0.5f) / size * 2.f - 1.f, (y + 0.5f) / size * 2.f - 1.f);
            float const a = std::clamp(1.f - d, 0.f, 1.f);
            return pixel(glm::vec3(0.f), a * a * (3.f - 2.f * a) * 0.75f);
        });
    };
    // disc(size, 0xRRGGBB, [softness 0-1]): filled circle
    tex["disc"] = [](int size, int rgb, sol::optional<float> soft) {
        size = std::clamp(size, 4, 512);
        float const s = std::max(soft.value_or(0.f), 1.5f / size);
        glm::vec3 const c = rgb_of(rgb);
        return make_texture(size, size, [&](int x, int y) {
            float const d = std::hypot((x + 0.5f) / size * 2.f - 1.f, (y + 0.5f) / size * 2.f - 1.f);
            return pixel(c, std::clamp((1.f - d) / s, 0.f, 1.f));
        });
    };
    // ring(size, 0xRRGGBB, thickness (share of the radius))
    tex["ring"] = [](int size, int rgb, float thickness) {
        size = std::clamp(size, 4, 512);
        float const aa = 1.5f / size;
        glm::vec3 const c = rgb_of(rgb);
        return make_texture(size, size, [&](int x, int y) {
            float const d = std::hypot((x + 0.5f) / size * 2.f - 1.f, (y + 0.5f) / size * 2.f - 1.f);
            float const outer = std::clamp((1.f - d) / aa, 0.f, 1.f);
            float const inner = std::clamp((d - (1.f - thickness)) / aa, 0.f, 1.f);
            return pixel(c, outer * inner);
        });
    };
    // sdf(size, { shape, ... }): square texture drawn with SDF shapes, in order
    // (each over the previous). Coordinates & radii in the texture's half-size
    // (-1..1, x right, y DOWN, 0 = center). Common fields: color 0xRRGGBB,
    // alpha (default 1). Shapes ("shape" =):
    //   "circle":   x, y, r, [inner] (ring: half-thickness, in the same unit)
    //   "segment":  x1, y1, x2, y2, r (half-thickness, round ends)
    //   "box":      x, y, hw, hh, [radius] (rounded corners)
    //   "triangle": x1, y1, x2, y2, x3, y3, [radius]
    tex["sdf"] = [](int size, sol::table const& list) {
        size = std::clamp(size, 8, 512);
        float const k = size / 2.f;
        std::vector<UIPrimitive> prims;
        for (size_t i = 1; i <= list.size(); ++i) {
            sol::optional<sol::table> const s_ = list[i];
            if (!s_) continue;
            sol::table const& s = *s_;
            auto const num = [&](char const* key, float def = 0.f) { return s.get_or(key, def); };
            std::string const shape = s.get_or<std::string>("shape", "circle");
            UIPrimitive p;
            p.color = glm::vec4(rgb_of(s.get_or("color", 0xffffff)), num("alpha", 1.f));
            if (shape == "segment") {
                p.shapeId = sdSegment;
                p.pos = glm::vec2(num("x1"), num("y1")) * k;
                p.pos2 = glm::vec2(num("x2"), num("y2")) * k;
                p.size.r = num("r", 0.05f) * k;
            }
            else if (shape == "box") {
                p.shapeId = sdRoundedBox;
                p.pos = glm::vec2(num("x"), num("y")) * k;
                p.size = glm::vec2(num("hw", 0.5f), num("hh", 0.5f)) * k;
                p.pos2 = p.pos3 = glm::vec2(num("radius") * k);
            }
            else if (shape == "triangle") {
                p.shapeId = sdTriangle;
                p.pos = glm::vec2(num("x1"), num("y1")) * k;
                p.pos2 = glm::vec2(num("x2"), num("y2")) * k;
                p.pos3 = glm::vec2(num("x3"), num("y3")) * k;
                p.cornerRadius = num("radius") * k;
            }
            else {
                p.shapeId = sdCircle;
                p.pos = glm::vec2(num("x"), num("y")) * k;
                p.size = glm::vec2(num("r", 0.5f) * k);
                p.innerRadius = num("inner") * k;
            }
            prims.push_back(p);
        }
        // SDF textures make raw GL calls: the window's context must be current
        // (Lua scenes run without any)
        GL::Context const context = g->window->setContext();
        return GL::Texture::createSDF(prims, size, size);
    };
    // gradient(w, h, top 0xRRGGBB, bottom 0xRRGGBB, [alpha_top], [alpha_bottom])
    tex["gradient"] = [](int w, int h, int top, int bottom, sol::optional<float> at, sol::optional<float> ab) {
        w = std::clamp(w, 1, 1024);
        h = std::clamp(h, 2, 1024);
        glm::vec3 const ct = rgb_of(top), cb = rgb_of(bottom);
        float const a0 = at.value_or(1.f), a1 = ab.value_or(1.f);
        return make_texture(w, h, [&](int, int y) {
            float const t = static_cast<float>(y) / (h - 1);
            return pixel(glm::mix(ct, cb, t), a0 + (a1 - a0) * t);
        });
    };

    // Court ground, see Petanque/TerrainMap.hpp
    auto terrain = lua.new_usertype<TerrainMap>("TerrainMap", sol::factories(
        [](int cells_x, int cells_y, float size_x, float size_y, sol::optional<int> scale) {
            return TerrainMap::create(cells_x, cells_y, size_x, size_y, scale.value_or(4));
        }));
    terrain["GRAVEL"] = sol::var(static_cast<int>(Gravel));
    terrain["SAND"] = sol::var(static_cast<int>(Sand));
    terrain["DIRT"] = sol::var(static_cast<int>(Dirt));
    terrain["GRASS"] = sol::var(static_cast<int>(Grass));
    terrain["texture"] = sol::readonly_property(&TerrainMap::getTexture);
    terrain["size_x"] = sol::readonly_property(&TerrainMap::getSizeX);
    terrain["size_y"] = sol::readonly_property(&TerrainMap::getSizeY);
    terrain["cells_x"] = sol::readonly_property(&TerrainMap::getCellsX);
    terrain["cells_y"] = sol::readonly_property(&TerrainMap::getCellsY);
    terrain["light_dir"] = &TerrainMap::light_dir;
    terrain["height_shade"] = &TerrainMap::height_shade;
    terrain["disturb_shade"] = &TerrainMap::disturb_shade;
    // setMaterial(id, {roll_friction =, drag =, ...}): missing fields kept
    terrain["setMaterial"] = [](TerrainMap& t, int id, sol::table const& fields) {
        Material m = t.getMaterial(id);
        read_material(m, fields);
        t.setMaterial(id, m);
    };
    terrain["getMaterial"] = [](TerrainMap const& t, int id, sol::this_state s) {
        return material_table(s, t.getMaterial(id));
    };
    // setSwatch(id, texture | path | nil, tile): an image instead of the grain
    terrain["setSwatch"] = [](TerrainMap& t, int id, sol::object const& tex, sol::optional<float> tile) {
        GL::Texture::Shared texture;
        if (tex.is<GL::Texture*>() && tex.as<GL::Texture*>())
            texture = GL::Texture::get(tex.as<GL::Texture*>());
        else if (tex.is<std::string>())
            texture = GL::Texture::create(std::filesystem::path{ tex.as<std::string>() });
        t.setSwatch(id, texture, tile.value_or(1.f));
    };
    // setScuff({ x, y, radius, fray, feather, strength, patchiness, scratches,
    // scratch_scale, angle, color_a, color_b (0xRRGGBB | vec3), seed,
    // core_radius }): the scuffed patch (the texture only), moved if already
    // set. clearScuff(): gone.
    terrain["setScuff"] = [](TerrainMap& t, sol::table const& fields) { t.setScuff(read_scuff(fields)); };
    terrain["clearScuff"] = &TerrainMap::clearScuff;
    terrain["has_scuff"] = sol::readonly_property(&TerrainMap::hasScuff);
    // setScuffTexture(texture | path | nil, [tile = 0]): an image instead of
    // the scuff's grain, tiled every tile meters (0: stretched over the patch)
    terrain["setScuffTexture"] = [](TerrainMap& t, sol::object const& tex, sol::optional<float> tile) {
        GL::Texture::Shared texture;
        if (tex.is<GL::Texture*>() && tex.as<GL::Texture*>())
            texture = GL::Texture::get(tex.as<GL::Texture*>());
        else if (tex.is<std::string>())
            texture = GL::Texture::create(std::filesystem::path{ tex.as<std::string>() });
        t.setScuffTexture(texture, tile.value_or(0.f));
    };
    // paintImage(texture | path, [{ [id] = 0xRRGGBB }], [blur cells = 1]) -> false
    // while the image loads (nothing painted): each pixel the material of the
    // nearest color (default: gravel 0x808080, sand 0xffd800, dirt 0x8b4513,
    // grass 0x00c000, as in petanque/terrain_materials.png)
    terrain["paintImage"] = [](TerrainMap& t, sol::object const& tex, sol::optional<sol::table> colors,
        sol::optional<int> blur) {
        GL::Texture::Shared texture;
        if (tex.is<GL::Texture*>() && tex.as<GL::Texture*>())
            texture = GL::Texture::get(tex.as<GL::Texture*>());
        else if (tex.is<std::string>())
            texture = GL::Texture::create(std::filesystem::path{ tex.as<std::string>() });
        std::array<glm::vec3, MaterialCount> palette{ rgb_of(0x808080), rgb_of(0xffd800),
            rgb_of(0x8b4513), rgb_of(0x00c000) };
        if (colors) {
            for (int m = 0; m < MaterialCount; ++m) {
                sol::optional<int> c = (*colors)[m];
                if (c) palette[m] = rgb_of(*c);
            }
        }
        return t.paintImage(texture, palette, blur.value_or(1));
    };
    terrain["revision"] = sol::readonly_property(&TerrainMap::getRevision);
    terrain["fill"] = &TerrainMap::fill;
    terrain["paintCircle"] = &TerrainMap::paintCircle;
    terrain["paintRect"] = &TerrainMap::paintRect;
    terrain["paintNoise"] = [](TerrainMap& t, int id, float threshold, float scale, sol::optional<int> seed) {
        t.paintNoise(id, threshold, scale, static_cast<uint32_t>(seed.value_or(1)));
    };
    // stampCrater(x, y, radius, depth, rim, [display_only])
    terrain["stampCrater"] = [](TerrainMap& t, float x, float y, float radius, float depth, float rim,
        sol::optional<bool> display_only) {
        t.stampCrater(x, y, radius, depth, rim, display_only.value_or(false));
    };
    terrain["disturb"] = &TerrainMap::disturb;
    terrain["resetHeight"] = &TerrainMap::resetHeight;
    terrain["turn"] = &TerrainMap::turn;
    terrain["relax"] = &TerrainMap::relax;
    terrain["rake"] = &TerrainMap::rake;
    terrain["height"] = &TerrainMap::height;
    // The ground as seen (with the dents shown before they're felt)
    terrain["displayHeight"] = &TerrainMap::displayHeight;
    terrain["elevation"] = &TerrainMap::elevation;
    // gradient(x, y) -> dh/dx, dh/dy (slope, meters per meter)
    terrain["gradient"] = [](TerrainMap const& t, float x, float y) {
        glm::vec2 const g = t.gradient(x, y);
        return std::make_tuple(g.x, g.y);
    };
    // Relief, see TerrainMap::addElevationNoise & co
    // addElevationNoise(amplitude m, scale per m, [seed = 1], [octaves = 4], [roughness = 0.45])
    terrain["addElevationNoise"] = [](TerrainMap& t, float amplitude, float scale, sol::optional<int> seed,
        sol::optional<int> octaves, sol::optional<float> roughness) {
        t.addElevationNoise(amplitude, scale, static_cast<uint32_t>(seed.value_or(1)),
            octaves.value_or(4), roughness.value_or(0.45f));
    };
    terrain["addElevationTilt"] = &TerrainMap::addElevationTilt;
    terrain["flattenElevation"] = &TerrainMap::flattenElevation;
    // addElevationImage(texture | path, amplitude m) -> false while the image loads
    terrain["addElevationImage"] = [](TerrainMap& t, sol::object const& tex, float amplitude) {
        GL::Texture::Shared texture;
        if (tex.is<GL::Texture*>() && tex.as<GL::Texture*>())
            texture = GL::Texture::get(tex.as<GL::Texture*>());
        else if (tex.is<std::string>())
            texture = GL::Texture::create(std::filesystem::path{ tex.as<std::string>() });
        return t.addElevationImage(texture, amplitude);
    };
    terrain["clearElevation"] = &TerrainMap::clearElevation;
    // elevationRange() -> lowest, highest (meters)
    terrain["elevationRange"] = [](TerrainMap const& t) {
        glm::vec2 const r = t.getElevationRange();
        return std::make_tuple(r.x, r.y);
    };
    terrain["dominant"] = &TerrainMap::dominant;
    terrain["disturbance"] = &TerrainMap::disturbance;
    terrain["weights"] = [](TerrainMap const& t, float x, float y) {
        glm::vec4 const w = t.weights(x, y);
        return std::make_tuple(w.x, w.y, w.z, w.w);
    };
    terrain["update"] = &TerrainMap::update;
    // Milliseconds the last update took (recompose + upload)
    terrain["update_ms"] = sol::readonly_property(&TerrainMap::getUpdateMs);

    // Grass blades over the terrain's grass, see Petanque/GrassField.hpp
    auto grass = lua.new_usertype<GrassField>("GrassField", sol::factories(
        [](TerrainMap::Shared terrain) { return GrassField::create(std::move(terrain)); }));
    // setParams({density =, height_min =, ...}): missing fields kept, colors 0xRRGGBB
    grass["setParams"] = [](GrassField& g, sol::table const& t) {
        GrassField::Params& p = g.params;
        p.density = t.get_or("density", p.density);
        p.max_blades = t.get_or("max_blades", p.max_blades);
        p.edge_fade = t.get_or("edge_fade", p.edge_fade);
        p.edge_noise = t.get_or("edge_noise", p.edge_noise);
        p.border_margin = t.get_or("border_margin", p.border_margin);
        p.grass_threshold = t.get_or("grass_threshold", p.grass_threshold);
        p.height_min = t.get_or("height_min", p.height_min);
        p.height_max = t.get_or("height_max", p.height_max);
        p.edge_height = t.get_or("edge_height", p.edge_height);
        p.width = t.get_or("width", p.width);
        p.clump_scale = t.get_or("clump_scale", p.clump_scale);
        p.clump_height = t.get_or("clump_height", p.clump_height);
        p.patch_scale = t.get_or("patch_scale", p.patch_scale);
        p.patch_holes = t.get_or("patch_holes", p.patch_holes);
        p.patch_height = t.get_or("patch_height", p.patch_height);
        p.seed = static_cast<uint32_t>(t.get_or("seed", static_cast<int>(p.seed)));
        p.bend = t.get_or("bend", p.bend);
        p.face_camera = t.get_or("face_camera", p.face_camera);
        p.lay_angle = t.get_or("lay_angle", p.lay_angle);
        p.wind_strength = t.get_or("wind_strength", p.wind_strength);
        p.wind_speed = t.get_or("wind_speed", p.wind_speed);
        p.wind_scale = t.get_or("wind_scale", p.wind_scale);
        if (sol::optional<sol::table> w = t["wind_dir"])
            p.wind_dir = glm::vec2((*w).get_or(1, p.wind_dir.x), (*w).get_or(2, p.wind_dir.y));
        auto const color = [&](char const* key, glm::vec3& c) {
            if (sol::optional<int> v = t[key]) c = rgb_of(*v);
        };
        color("flat_tint", p.flat_tint);
        if (sol::optional<sol::table> cs = t["colors"]) {
            for (int i = 0; i < 3; ++i)
                if (sol::optional<int> v = (*cs)[i + 1]) p.colors[i] = rgb_of(*v);
        }
        p.flat_tint_amount = t.get_or("flat_tint_amount", p.flat_tint_amount);
        p.color_jitter = t.get_or("color_jitter", p.color_jitter);
        p.base_dark = t.get_or("base_dark", p.base_dark);
        p.base_height = t.get_or("base_height", p.base_height);
        p.fade_radius = t.get_or("fade_radius", p.fade_radius);
        p.fade_inner = t.get_or("fade_inner", p.fade_inner);
        p.trail_res = t.get_or("trail_res", p.trail_res);
        p.trail_radius = t.get_or("trail_radius", p.trail_radius);
        p.trail_recover = t.get_or("trail_recover", p.trail_recover);
        p.trail_spread = t.get_or("trail_spread", p.trail_spread);
    };
    grass["attach"] = &GrassField::attach;
    grass["detach"] = &GrassField::detach;
    grass["visible"] = &GrassField::visible;
    grass["world_scale"] = &GrassField::world_scale;
    grass["update"] = &GrassField::update;
    grass["rebuild"] = &GrassField::rebuild;
    grass["stampBall"] = &GrassField::stampBall;
    grass["forgetBall"] = &GrassField::forgetBall;
    grass["clearTrail"] = &GrassField::clearTrail;
    grass["turnTrail"] = &GrassField::turnTrail;
    grass["setBareSpot"] = &GrassField::setBareSpot;
    grass["clearBareSpot"] = &GrassField::clearBareSpot;
    grass["mask"] = &GrassField::mask;
    grass["trailAmount"] = &GrassField::trailAmount;
    grass["blade_count"] = sol::readonly_property(&GrassField::getBladeCount);
    grass["mask_texture"] = sol::readonly_property(&GrassField::getMaskTexture);
    grass["trail_texture"] = sol::readonly_property(&GrassField::getTrailTexture);

    // Ground mesh on the relief & its relief view, see Petanque/TerrainSurface.hpp
    auto surface = lua.new_usertype<TerrainSurface>("TerrainSurface", sol::factories(
        [](TerrainMap::Shared terrain) { return TerrainSurface::create(std::move(terrain)); }));
    surface["attach"] = &TerrainSurface::attach;
    surface["detach"] = &TerrainSurface::detach;
    surface["visible"] = &TerrainSurface::visible;
    surface["world_scale"] = &TerrainSurface::world_scale;
    surface["relief_view"] = &TerrainSurface::relief_view;
    surface["relief_origin"] = &TerrainSurface::relief_origin;
    // setRelief({ colors = { 0xRRGGBB x5 }, ground_mix =, contour =, ... }):
    // missing fields kept
    surface["setRelief"] = [](TerrainSurface& g, sol::table const& t) {
        TerrainSurface::Relief& r = g.relief;
        if (sol::optional<sol::table> colors = t["colors"]) {
            for (size_t i = 0; i < r.colors.size(); ++i) {
                sol::optional<int> c = (*colors)[i + 1];
                if (c) r.colors[i] = rgb_of(*c);
            }
        }
        if (sol::optional<int> c = t["grid_color"]) r.grid_color = rgb_of(*c);
        r.ground_mix = t.get_or("ground_mix", r.ground_mix);
        r.contour = t.get_or("contour", r.contour);
        r.contour_dark = t.get_or("contour_dark", r.contour_dark);
        r.grid = t.get_or("grid", r.grid);
        r.grid_width = t.get_or("grid_width", r.grid_width);
        r.grid_alpha = t.get_or("grid_alpha", r.grid_alpha);
        r.flow_gain = t.get_or("flow_gain", r.flow_gain);
        r.flow_max = t.get_or("flow_max", r.flow_max);
        r.flow_period = t.get_or("flow_period", r.flow_period);
        r.flat_slope = t.get_or("flat_slope", r.flat_slope);
        r.reveal_edge = t.get_or("reveal_edge", r.reveal_edge);
    };

    // Court physics, see Petanque/PetanqueSim.hpp
    auto sim = lua.new_usertype<PetanqueSim>("PetanqueSim", sol::factories(
        [](TerrainMap::Shared terrain) { return PetanqueSim::create(std::move(terrain)); }));
    sim["terrain"] = sol::readonly_property(&PetanqueSim::getTerrain);
    // setParams({gravity =, substep_hz =, ...}): missing fields kept
    sim["setParams"] = [](PetanqueSim& s, sol::table const& t) {
        SimParams& p = s.params;
        p.gravity = t.get_or("gravity", p.gravity);
        p.substep_hz = t.get_or("substep_hz", p.substep_hz);
        p.max_substeps = t.get_or("max_substeps", p.max_substeps);
        p.boule_radius = t.get_or("boule_radius", p.boule_radius);
        p.boule_mass = t.get_or("boule_mass", p.boule_mass);
        p.cochonnet_radius = t.get_or("cochonnet_radius", p.cochonnet_radius);
        p.cochonnet_mass = t.get_or("cochonnet_mass", p.cochonnet_mass);
        p.ball_restitution = t.get_or("ball_restitution", p.ball_restitution);
        p.cochonnet_restitution = t.get_or("cochonnet_restitution", p.cochonnet_restitution);
        p.cochonnet_roll_friction = t.get_or("cochonnet_roll_friction", p.cochonnet_roll_friction);
        p.cochonnet_pinch = t.get_or("cochonnet_pinch", p.cochonnet_pinch);
        p.cochonnet_max_speed = t.get_or("cochonnet_max_speed", p.cochonnet_max_speed);
        p.stop_speed = t.get_or("stop_speed", p.stop_speed);
        p.bounce_min = t.get_or("bounce_min", p.bounce_min);
        p.air_drag = t.get_or("air_drag", p.air_drag);
        p.crater_scale = t.get_or("crater_scale", p.crater_scale);
        p.trail_disturb = t.get_or("trail_disturb", p.trail_disturb);
        p.steer_tau = t.get_or("steer_tau", p.steer_tau);
        p.steer_cutoff = t.get_or("steer_cutoff", p.steer_cutoff);
        p.steer_accel_air = t.get_or("steer_accel_air", p.steer_accel_air);
        p.steer_accel_roll = t.get_or("steer_accel_roll", p.steer_accel_roll);
    };
    sim["getParam"] = [](PetanqueSim const& s, std::string const& name) -> sol::optional<double> {
        SimParams const& p = s.params;
        std::pair<char const*, double> const values[] = {
            { "gravity", p.gravity }, { "substep_hz", p.substep_hz }, { "max_substeps", p.max_substeps },
            { "boule_radius", p.boule_radius }, { "boule_mass", p.boule_mass },
            { "cochonnet_radius", p.cochonnet_radius }, { "cochonnet_mass", p.cochonnet_mass },
            { "ball_restitution", p.ball_restitution }, { "stop_speed", p.stop_speed },
            { "cochonnet_restitution", p.cochonnet_restitution },
            { "cochonnet_roll_friction", p.cochonnet_roll_friction }, { "cochonnet_pinch", p.cochonnet_pinch },
            { "cochonnet_max_speed", p.cochonnet_max_speed },
            { "bounce_min", p.bounce_min }, { "air_drag", p.air_drag }, { "crater_scale", p.crater_scale },
            { "trail_disturb", p.trail_disturb }, { "steer_tau", p.steer_tau },
            { "steer_cutoff", p.steer_cutoff }, { "steer_accel_air", p.steer_accel_air },
            { "steer_accel_roll", p.steer_accel_roll } };
        for (auto const& [key, value] : values)
            if (name == key)
                return value;
        return sol::nullopt;
    };
    // addBall("boule" | "cochonnet", team, owner) -> id, in the hand
    sim["addBall"] = [](PetanqueSim& s, std::string const& kind, sol::optional<int> team, sol::optional<int> owner) {
        return s.addBall(kind_of(kind), team.value_or(-1), owner.value_or(-1));
    };
    sim["removeBall"] = &PetanqueSim::removeBall;
    sim["clearBalls"] = &PetanqueSim::clearBalls;
    sim["setMods"] = [](PetanqueSim& s, int id, sol::object mods) { s.setMods(id, read_mods(mods)); };
    sim["clearMods"] = &PetanqueSim::clearMods;
    sim["place"] = [](PetanqueSim& s, int id, float x, float y, sol::optional<float> z) { s.place(id, x, y, z.value_or(0.f)); };
    sim["pickUp"] = &PetanqueSim::pickUp;
    // throw(id, ox, oy, oz, angle, speed, loft, [spin])
    sim["throw"] = [](PetanqueSim& s, int id, float ox, float oy, float oz, float angle, float speed,
        float loft, sol::optional<float> spin) {
        s.throwBall(id, glm::vec3(ox, oy, oz), angle, speed, loft, spin.value_or(0.f));
    };
    sim["steer"] = &PetanqueSim::steer;
    sim["steerAuthority"] = &PetanqueSim::steerAuthority;
    // getBall(id) -> x, y, z, vx, vy, vz, phase ("hand", "flight", "rolling", "rest", "dead"), nil if none
    sim["getBall"] = [](PetanqueSim const& s, int id) -> sol::optional<std::tuple<float, float, float, float, float, float, std::string>> {
        Ball const* b = s.getBall(id);
        if (!b)
            return sol::nullopt;
        return std::make_tuple(b->p.x, b->p.y, b->p.z, b->v.x, b->v.y, b->v.z, std::string(phaseName(b->phase)));
    };
    sim["phase"] = [](PetanqueSim const& s, int id) -> std::string {
        Ball const* b = s.getBall(id);
        return b ? phaseName(b->phase) : "none";
    };
    sim["radius"] = [](PetanqueSim const& s, int id) { Ball const* b = s.getBall(id); return b ? b->r : 0.f; };
    sim["distance"] = &PetanqueSim::distance;
    sim["isSettled"] = &PetanqueSim::isSettled;
    sim["step"] = &PetanqueSim::step;
    // pollEvents() -> { {type =, id =, other =, x =, y =, z =, speed =}, ... }
    sim["pollEvents"] = [](PetanqueSim& s, sol::this_state ts) {
        sol::state_view lua(ts);
        sol::table events = lua.create_table();
        int i = 1;
        for (Petanque::Event const& e : s.pollEvents()) {
            sol::table t = lua.create_table();
            t["type"] = e.type;
            t["id"] = e.id;
            t["other"] = e.other;
            t["x"] = e.p.x;
            t["y"] = e.p.y;
            t["z"] = e.p.z;
            t["speed"] = e.speed;
            events[i++] = t;
        }
        return events;
    };
    // predict(ox, oy, oz, angle, speed, loft, spin, mods | nil, "flight" | "full", ["boule" | "cochonnet"])
    // -> points {x1, y1, z1, ...}, land_x, land_y, stop_x, stop_y, out, landed
    sim["predict"] = [](PetanqueSim const& s, float ox, float oy, float oz, float angle, float speed,
        float loft, float spin, sol::object mods, sol::object mode, sol::object kind, sol::this_state ts) {
        Prediction const p = s.predict(glm::vec3(ox, oy, oz), angle, speed, loft, spin,
            read_mods(mods), kind_of(kind.is<std::string>() ? kind.as<std::string>() : "boule"),
            mode.is<std::string>() && mode.as<std::string>() == "full");
        sol::state_view lua(ts);
        sol::table points = lua.create_table(static_cast<int>(p.points.size() * 3), 0);
        int i = 1;
        for (glm::vec3 const& q : p.points) {
            points[i++] = q.x;
            points[i++] = q.y;
            points[i++] = q.z;
        }
        return std::make_tuple(points, p.land.x, p.land.y, p.stop.x, p.stop.y, p.out, p.landed);
    };
    // ghostThrow(id, ox, oy, oz, angle, speed, loft, spin, mods | nil, "flight" | "full")
    // -> points {x1, y1, z1, ...}, land_x, land_y, stop_x, stop_y, out, landed, contact
    // (the throw run ahead among the balls, the sim left untouched, see PetanqueSim::ghostThrow)
    sim["ghostThrow"] = [](PetanqueSim& s, int id, float ox, float oy, float oz, float angle, float speed,
        float loft, float spin, sol::object mods, sol::object mode, sol::this_state ts) {
        Prediction const p = s.ghostThrow(id, glm::vec3(ox, oy, oz), angle, speed, loft, spin,
            read_mods(mods), mode.is<std::string>() && mode.as<std::string>() == "full");
        sol::state_view lua(ts);
        sol::table points = lua.create_table(static_cast<int>(p.points.size() * 3), 0);
        int i = 1;
        for (glm::vec3 const& q : p.points) {
            points[i++] = q.x;
            points[i++] = q.y;
            points[i++] = q.z;
        }
        return std::make_tuple(points, p.land.x, p.land.y, p.stop.x, p.stop.y, p.out, p.landed, p.contact);
    };
    // solveSpeed(ox, oy, oz, angle, loft, target_dist, mods | nil, "flight" | "full", [kind]) -> speed
    sim["solveSpeed"] = [](PetanqueSim const& s, float ox, float oy, float oz, float angle, float loft,
        float target, sol::object mods, sol::object mode, sol::object kind) {
        return s.solveSpeed(glm::vec3(ox, oy, oz), angle, loft, target, read_mods(mods),
            kind_of(kind.is<std::string>() ? kind.as<std::string>() : "boule"),
            mode.is<std::string>() && mode.as<std::string>() == "full");
    };
    // renderSide(texture, w, h, ox, oy, angle, points | nil, trail | nil, range_m, height_m)
    sim["renderSide"] = [](PetanqueSim const& s, GL::Texture* texture, int w, int h, float ox, float oy,
        float angle, sol::object points, sol::object trail, float range, float height) {
        if (texture)
            s.renderSide(GL::Texture::get(texture), w, h, glm::vec2(ox, oy), angle,
                read_points(points), read_points(trail), range, height);
    };
    sim["seed"] = [](PetanqueSim& s, double seed) { s.seed(static_cast<uint32_t>(static_cast<int64_t>(seed))); };
}
