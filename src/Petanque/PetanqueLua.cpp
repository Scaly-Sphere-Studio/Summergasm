// Lua bindings of the pétanque minigame's classes (TerrainMap, PetanqueSim),
// see the README and lua/petanque.lua
#include "Petanque/PetanqueLua.hpp"
#include "Petanque/PetanqueSim.hpp"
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
    terrain["fill"] = &TerrainMap::fill;
    terrain["paintCircle"] = &TerrainMap::paintCircle;
    terrain["paintRect"] = &TerrainMap::paintRect;
    terrain["paintNoise"] = [](TerrainMap& t, int id, float threshold, float scale, sol::optional<int> seed) {
        t.paintNoise(id, threshold, scale, static_cast<uint32_t>(seed.value_or(1)));
    };
    terrain["stampCrater"] = &TerrainMap::stampCrater;
    terrain["disturb"] = &TerrainMap::disturb;
    terrain["resetHeight"] = &TerrainMap::resetHeight;
    terrain["relax"] = &TerrainMap::relax;
    terrain["height"] = &TerrainMap::height;
    terrain["dominant"] = &TerrainMap::dominant;
    terrain["disturbance"] = &TerrainMap::disturbance;
    terrain["weights"] = [](TerrainMap const& t, float x, float y) {
        glm::vec4 const w = t.weights(x, y);
        return std::make_tuple(w.x, w.y, w.z, w.w);
    };
    terrain["update"] = &TerrainMap::update;
    // Milliseconds the last update took (recompose + upload)
    terrain["update_ms"] = sol::readonly_property(&TerrainMap::getUpdateMs);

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
