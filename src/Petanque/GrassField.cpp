#include "Petanque/GrassField.hpp"

#include <algorithm>
#include <cfloat>
#include <cmath>
#include <fstream>

namespace Petanque {

    namespace {
        uint32_t hash32(uint32_t x)
        {
            x ^= x >> 16; x *= 0x7feb352dU;
            x ^= x >> 15; x *= 0x846ca68bU;
            x ^= x >> 16;
            return x;
        }
        // 0-1, per grid point & channel
        float hash01(int x, int y, uint32_t seed, uint32_t channel)
        {
            return static_cast<float>(hash32(static_cast<uint32_t>(x) * 73856093U
                ^ static_cast<uint32_t>(y) * 19349663U ^ (seed * 83492791U + channel * 2654435761U)) & 0xffffffU)
                / 16777215.f;
        }
        float valueNoise(float x, float y, uint32_t seed)
        {
            int const xi = static_cast<int>(std::floor(x)), yi = static_cast<int>(std::floor(y));
            float const fx = x - xi, fy = y - yi;
            float const ux = fx * fx * (3.f - 2.f * fx), uy = fy * fy * (3.f - 2.f * fy);
            float const a = hash01(xi, yi, seed, 0), b = hash01(xi + 1, yi, seed, 0);
            float const c = hash01(xi, yi + 1, seed, 0), d = hash01(xi + 1, yi + 1, seed, 0);
            float const ab = a + (b - a) * ux, cd = c + (d - c) * ux;
            return ab + (cd - ab) * uy;
        }
        float smoothstep(float a, float b, float x)
        {
            float const t = std::clamp((x - a) / (b - a), 0.f, 1.f);
            return t * t * (3.f - 2.f * t);
        }
        uint8_t to8(float v) { return static_cast<uint8_t>(std::clamp(v, 0.f, 1.f) * 255.f + 0.5f); }
        std::string read_file(std::filesystem::path const& path)
        {
            std::ifstream ifs(path, std::ios::binary);
            return std::string(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
        }
        // Blade: a strip of segments, 2 vertices per level (the tip rounded
        // by the fragment shader)
        constexpr int blade_segments = 5;
        constexpr int blade_vertices = 2 * (blade_segments + 1);
        constexpr int max_balls = 16;
    }

    GrassField::GrassField(TerrainMap::Shared terrain)
        : _terrain(std::move(terrain))
    {
        _mask_texture = SSS::GL::Texture::create();
        _trail_texture = SSS::GL::Texture::create();
    }

    GrassField::Shared GrassField::create(TerrainMap::Shared terrain)
    {
        if (!terrain)
            return nullptr;
        return Shared(new GrassField(std::move(terrain)));
    }

    GrassField::~GrassField()
    {
        if (_vbo != 0)
            glDeleteBuffers(1, &_vbo);
        if (_vao != 0)
            glDeleteVertexArrays(1, &_vao);
    }

    void GrassField::attach(SceneRenderer& renderer)
    {
        renderer.addDrawable(shared_from_this());
    }

    void GrassField::detach(SceneRenderer& renderer)
    {
        renderer.removeDrawable(shared_from_this());
    }

    // --- Spawn mask & blades ---------------------------------------------

    void GrassField::_buildMask()
    {
        TerrainMap const& t = *_terrain;
        int const cx = t.getCellsX(), cy = t.getCellsY();
        float const cw = t.getSizeX() / cx, ch = t.getSizeY() / cy, cd = std::hypot(cw, ch);
        // Signed distance (meters, between cell centers) to the patch's edge:
        // inside, to the nearest cell off the grass; outside, negative, to
        // the nearest grass cell. Cells beyond the court don't count: the
        // planks aren't an edge.
        std::vector<char> grass(static_cast<size_t>(cx) * cy);
        for (int j = 0; j < cy; ++j) {
            float const y = t.getSizeY() * 0.5f - (j + 0.5f) * ch;
            for (int i = 0; i < cx; ++i) {
                float const x = (i + 0.5f) * cw;
                grass[static_cast<size_t>(j) * cx + i] = t.weights(x, y)[Grass] >= params.grass_threshold;
            }
        }
        // Two pass chamfer distance (3x3) to the cells where seed is true
        auto const chamfer = [&](bool seed_value) {
            std::vector<float> dist(grass.size());
            for (size_t k = 0; k < dist.size(); ++k)
                dist[k] = (grass[k] != 0) == seed_value ? 0.f : FLT_MAX;
            auto const at = [&](int i, int j) -> float& { return dist[static_cast<size_t>(j) * cx + i]; };
            for (int j = 0; j < cy; ++j) {
                for (int i = 0; i < cx; ++i) {
                    float& d = at(i, j);
                    if (i > 0) d = std::min(d, at(i - 1, j) + cw);
                    if (j > 0) {
                        d = std::min(d, at(i, j - 1) + ch);
                        if (i > 0) d = std::min(d, at(i - 1, j - 1) + cd);
                        if (i < cx - 1) d = std::min(d, at(i + 1, j - 1) + cd);
                    }
                }
            }
            for (int j = cy - 1; j >= 0; --j) {
                for (int i = cx - 1; i >= 0; --i) {
                    float& d = at(i, j);
                    if (i < cx - 1) d = std::min(d, at(i + 1, j) + cw);
                    if (j < cy - 1) {
                        d = std::min(d, at(i, j + 1) + ch);
                        if (i < cx - 1) d = std::min(d, at(i + 1, j + 1) + cd);
                        if (i > 0) d = std::min(d, at(i - 1, j + 1) + cd);
                    }
                }
            }
            return dist;
        };
        std::vector<float> const to_off = chamfer(false);   // inside: to the nearest cell off the grass
        std::vector<float> const to_on = chamfer(true);     // outside: to the nearest grass cell
        // The edge is halfway between a grass cell & the one off it
        float const half = 0.5f * std::min(cw, ch);
        std::vector<float> dist(grass.size());
        for (size_t k = 0; k < dist.size(); ++k)
            dist[k] = grass[k] ? std::min(to_off[k] - half, 1000.f) : -std::min(to_on[k] - half, 1000.f);
        _mask = std::move(dist);

        // Look of the mask: grey, white at 1
        std::vector<SSS::RGBA32> pixels(_mask.size());
        float const fade = std::max(params.edge_fade, 1e-3f);
        for (size_t k = 0; k < _mask.size(); ++k) {
            uint8_t const v = to8(smoothstep(0.f, fade, _mask[k]));
            pixels[k] = SSS::RGBA32(0);
            pixels[k].r = pixels[k].g = pixels[k].b = v;
            pixels[k].a = 255;
        }
        _mask_texture->editRawPixels(pixels.data(), cx, cy);
    }

    // Distance into the patch at a point (bilinear between the cells' centers)
    float GrassField::mask(float x, float y) const
    {
        if (_mask.empty())
            return 0.f;
        TerrainMap const& t = *_terrain;
        int const cx = t.getCellsX(), cy = t.getCellsY();
        float const fx = std::clamp(x / t.getSizeX() * cx - 0.5f, 0.f, cx - 1.f);
        float const fy = std::clamp((t.getSizeY() * 0.5f - y) / t.getSizeY() * cy - 0.5f, 0.f, cy - 1.f);
        int const i0 = static_cast<int>(fx), j0 = static_cast<int>(fy);
        int const i1 = std::min(i0 + 1, cx - 1), j1 = std::min(j0 + 1, cy - 1);
        float const ax = fx - i0, ay = fy - j0;
        auto const m = [&](int i, int j) { return _mask[static_cast<size_t>(j) * cx + i]; };
        float const d0 = m(i0, j0) + (m(i1, j0) - m(i0, j0)) * ax;
        float const d1 = m(i0, j1) + (m(i1, j1) - m(i0, j1)) * ax;
        float const d = d0 + (d1 - d0) * ay;
        return smoothstep(0.f, std::max(params.edge_fade, 1e-3f), d);
    }

    void GrassField::_spawn()
    {
        _blades.clear();
        _blades_dirty = true;
        Params const& p = params;
        if (p.density <= 0.f || p.max_blades <= 0)
            return;
        TerrainMap const& t = *_terrain;
        float const L = t.getSizeX(), W = t.getSizeY();
        float const spacing = 1.f / std::sqrt(p.density);
        int const nx = static_cast<int>(std::ceil(L / spacing)), ny = static_cast<int>(std::ceil(W / spacing));
        float const margin = std::max(p.border_margin, 0.f);
        float const fade = std::max(p.edge_fade, 1e-3f);
        uint32_t const seed = p.seed;
        auto const distance_at = [&](float x, float y) {
            int const cx = t.getCellsX(), cy = t.getCellsY();
            float const fx = std::clamp(x / L * cx - 0.5f, 0.f, cx - 1.f);
            float const fy = std::clamp((W * 0.5f - y) / W * cy - 0.5f, 0.f, cy - 1.f);
            int const i0 = static_cast<int>(fx), j0 = static_cast<int>(fy);
            int const i1 = std::min(i0 + 1, cx - 1), j1 = std::min(j0 + 1, cy - 1);
            float const ax = fx - i0, ay = fy - j0;
            auto const m = [&](int i, int j) { return _mask[static_cast<size_t>(j) * cx + i]; };
            float const d0 = m(i0, j0) + (m(i1, j0) - m(i0, j0)) * ax;
            float const d1 = m(i0, j1) + (m(i1, j1) - m(i0, j1)) * ax;
            return d0 + (d1 - d0) * ay;
        };
        // Jittered grid: one candidate per spacing^2, kept with the mask's chance
        for (int j = 0; j < ny; ++j) {
            for (int i = 0; i < nx; ++i) {
                float const x = (i + hash01(i, j, seed, 1)) * spacing;
                float const y = -W * 0.5f + (j + hash01(i, j, seed, 2)) * spacing;
                if (x < margin || x > L - margin || y < -W * 0.5f + margin || y > W * 0.5f - margin)
                    continue;
                float const d = distance_at(x, y);
                if (d <= -p.edge_noise)
                    continue;
                // Wobbly edge: tufts reaching out, bays reaching in
                float const wobble = (valueNoise(x * 9.f, y * 9.f, seed + 17) * 0.7f
                    + valueNoise(x * 23.f, y * 23.f, seed + 29) * 0.3f) * 2.f - 1.f;
                float const m = smoothstep(0.f, fade, d + wobble * p.edge_noise);
                // Uneven patches: thinner & shorter where the broad noise is low
                float const patch = valueNoise(x * p.patch_scale, y * p.patch_scale, seed + 67) * 0.65f
                    + valueNoise(x * p.patch_scale * 2.3f, y * p.patch_scale * 2.3f, seed + 71) * 0.35f;
                float const thick = 1.f + (smoothstep(0.25f, 0.7f, patch) - 1.f) * std::clamp(p.patch_holes, 0.f, 1.f);
                // The bare spot (the throwing circle), its edge wobbling too
                if (_bare.z > 0.f) {
                    float const dx = x - _bare.x, dy = y - _bare.y;
                    if (std::sqrt(dx * dx + dy * dy) + wobble * p.edge_noise < _bare.z)
                        continue;
                }
                if (m <= 0.f || hash01(i, j, seed, 3) >= m * thick)
                    continue;
                // Clumps: taller & shorter patches, each of its own color mostly
                float const clump = valueNoise(x * p.clump_scale, y * p.clump_scale, seed + 41);
                float const height = (p.height_min + (p.height_max - p.height_min) * hash01(i, j, seed, 4))
                    * (p.edge_height + (1.f - p.edge_height) * m)
                    * (1.f + p.clump_height * (clump * 2.f - 1.f))
                    * (1.f + p.patch_height * (patch * 2.f - 1.f));
                float const hue = valueNoise(x * p.clump_scale * 0.7f, y * p.clump_scale * 0.7f, seed + 53);
                float const color = std::floor(std::clamp(hue * 0.75f + hash01(i, j, seed, 9) * 0.5f - 0.125f, 0.f, 0.999f) * 3.f);
                Blade b;
                b.a = glm::vec4(x, y, height, hash01(i, j, seed, 5));
                b.b = glm::vec4(hash01(i, j, seed, 6) * 6.2831853f,
                    p.width * (0.75f + 0.5f * hash01(i, j, seed, 7)),
                    p.bend * (0.25f + 0.75f * hash01(i, j, seed, 8)),
                    // Color index, its fraction the blade's color jitter
                    color + 0.98f * hash01(i, j, seed, 10));
                _blades.push_back(b);
                if (static_cast<int>(_blades.size()) >= p.max_blades)
                    return;
            }
        }
    }

    void GrassField::setBareSpot(float x, float y, float radius)
    {
        glm::vec3 const bare(x, y, std::max(radius, 0.f));
        if (bare == _bare)
            return;
        _bare = bare;
        _respawn = true;
    }

    void GrassField::clearBareSpot()
    {
        setBareSpot(0.f, 0.f, 0.f);
    }

    void GrassField::rebuild()
    {
        _buildMask();
        _spawn();
        _revision = _terrain->getRevision();
        _built = true;
    }

    // --- Trail -----------------------------------------------------------

    void GrassField::_allocTrail()
    {
        float const res = std::clamp(params.trail_res, 4.f, 256.f);
        int const w = std::max(static_cast<int>(std::ceil(_terrain->getSizeX() * res)), 2);
        int const h = std::max(static_cast<int>(std::ceil(_terrain->getSizeY() * res)), 2);
        if (w == _trail_w && h == _trail_h && !_trail.empty())
            return;
        _trail_w = w;
        _trail_h = h;
        _trail.assign(static_cast<size_t>(w) * h, glm::vec3(0.f));
        _trail_pixels.assign(_trail.size(), SSS::RGBA32(0));
        _trail_any = false;
        _trail_dirty = true;
    }

    void GrassField::_stamp(glm::vec2 a, glm::vec2 b, float radius)
    {
        _allocTrail();
        float const r = radius * std::max(params.trail_radius, 0.01f);
        if (r <= 0.f)
            return;
        float const L = _terrain->getSizeX(), W = _terrain->getSizeY();
        float const tw = L / _trail_w, th = W / _trail_h;
        glm::vec2 const motion = b - a;
        float const len = glm::length(motion);
        bool const moving = len > 1e-4f;
        glm::vec2 const fwd = moving ? motion / len : glm::vec2(0.f);
        // Texels around the capsule (rows from the far side)
        glm::vec2 const lo = glm::min(a, b) - r, hi = glm::max(a, b) + r;
        int const x0 = std::clamp(static_cast<int>(std::floor(lo.x / tw)), 0, _trail_w - 1);
        int const x1 = std::clamp(static_cast<int>(std::ceil(hi.x / tw)), 0, _trail_w - 1);
        int const y0 = std::clamp(static_cast<int>(std::floor((W * 0.5f - hi.y) / th)), 0, _trail_h - 1);
        int const y1 = std::clamp(static_cast<int>(std::ceil((W * 0.5f - lo.y) / th)), 0, _trail_h - 1);
        float const spread = params.trail_spread;
        for (int ty = y0; ty <= y1; ++ty) {
            float const y = W * 0.5f - (ty + 0.5f) * th;
            for (int tx = x0; tx <= x1; ++tx) {
                glm::vec2 const pos((tx + 0.5f) * tw, y);
                // Nearest point of the path
                float const s = moving ? std::clamp(glm::dot(pos - a, fwd), 0.f, len) : 0.f;
                glm::vec2 const offset = pos - (a + fwd * s);
                float const d = glm::length(offset);
                float const strength = 1.f - smoothstep(r * 0.65f, r, d);
                if (strength <= 0.f)
                    continue;
                glm::vec2 const out = d > 1e-5f ? offset / d : glm::vec2(0.f);
                glm::vec2 dir = moving ? fwd + out * spread * (d / r) : out;
                float const dl = glm::length(dir);
                if (dl < 1e-5f)
                    continue;
                dir /= dl;
                glm::vec3& cell = _trail[static_cast<size_t>(ty) * _trail_w + tx];
                // The new push wins where it's stronger than what's there
                glm::vec2 mixed = glm::vec2(cell) * cell.z * (1.f - strength) + dir * strength;
                float const ml = glm::length(mixed);
                mixed = ml > 1e-5f ? mixed / ml : dir;
                float const amount = std::max(cell.z, strength);
                if (std::abs(amount - cell.z) > 0.002f || glm::length(mixed - glm::vec2(cell)) > 0.01f) {
                    cell = glm::vec3(mixed, amount);
                    _trail_dirty = true;
                }
            }
        }
        _trail_any = true;
    }

    void GrassField::stampBall(int id, float x, float y, float radius, bool grounded)
    {
        if (!grounded) {
            _last_pos.erase(id);
            _balls.erase(id);
            return;
        }
        _balls[id] = glm::vec3(x, y, radius);
        glm::vec2 const pos(x, y);
        auto const it = _last_pos.find(id);
        glm::vec2 const from = it != _last_pos.end() ? it->second : pos;
        // A jump (teleport, placed elsewhere): no path between
        _stamp(glm::length(pos - from) > 0.5f ? pos : from, pos, radius);
        _last_pos[id] = pos;
    }

    void GrassField::forgetBall(int id)
    {
        _last_pos.erase(id);
        _balls.erase(id);
    }

    void GrassField::clearTrail()
    {
        std::fill(_trail.begin(), _trail.end(), glm::vec3(0.f));
        _trail_any = false;
        _trail_dirty = true;
        _last_pos.clear();
    }

    void GrassField::turnTrail()
    {
        // Texel (i, j) -> (w-1-i, h-1-j), directions reversed
        std::reverse(_trail.begin(), _trail.end());
        for (glm::vec3& c : _trail)
            c = glm::vec3(-c.x, -c.y, c.z);
        float const L = _terrain->getSizeX();
        for (auto& [id, pos] : _last_pos)
            pos = glm::vec2(L - pos.x, -pos.y);
        for (auto& [id, ball] : _balls)
            ball = glm::vec3(L - ball.x, -ball.y, ball.z);
        _trail_dirty = true;
    }

    float GrassField::trailAmount(float x, float y) const
    {
        if (_trail.empty())
            return 0.f;
        float const L = _terrain->getSizeX(), W = _terrain->getSizeY();
        int const tx = std::clamp(static_cast<int>(x / L * _trail_w), 0, _trail_w - 1);
        int const ty = std::clamp(static_cast<int>((W * 0.5f - y) / W * _trail_h), 0, _trail_h - 1);
        return _trail[static_cast<size_t>(ty) * _trail_w + tx].z;
    }

    void GrassField::update(float dt)
    {
        if (!_built || _terrain->getRevision() != _revision)
            rebuild();
        else if (_respawn)
            _spawn();
        _respawn = false;
        _allocTrail();
        // Blades rise back, 10 times per second (each recovery re-uploads)
        _recover_t += std::max(dt, 0.f);
        if (_trail_any && params.trail_recover > 0.f && _recover_t >= 0.1f) {
            float const step = params.trail_recover * _recover_t;
            bool any = false;
            for (glm::vec3& c : _trail) {
                if (c.z > 0.f) {
                    c.z = std::max(c.z - step, 0.f);
                    any = any || c.z > 0.f;
                }
            }
            _trail_any = any;
            _trail_dirty = true;
        }
        if (_recover_t >= 0.1f)
            _recover_t = 0.f;
        if (_trail_dirty) {
            for (size_t k = 0; k < _trail.size(); ++k) {
                glm::vec3 const& c = _trail[k];
                SSS::RGBA32& px = _trail_pixels[k];
                px.r = to8(c.x * 0.5f + 0.5f);
                px.g = to8(c.y * 0.5f + 0.5f);
                px.b = to8(c.z);
                px.a = 255;
            }
            _trail_texture->editRawPixels(_trail_pixels.data(), _trail_w, _trail_h);
            _trail_dirty = false;
        }
    }

    // --- Drawing ---------------------------------------------------------

    bool GrassField::_updateShaders()
    {
        auto const now = std::chrono::steady_clock::now();
        if (_shaders && now - _last_check < std::chrono::milliseconds(500))
            return true;
        _last_check = now;
        std::filesystem::path const vert = SceneRenderer::shaders_folder + "petanque_grass.vert";
        std::filesystem::path const frag = SceneRenderer::shaders_folder + "petanque_grass.frag";
        std::error_code ec_v, ec_f;
        auto const vt = std::filesystem::last_write_time(vert, ec_v);
        auto const ft = std::filesystem::last_write_time(frag, ec_f);
        if (ec_v || ec_f)
            return _shaders != nullptr;
        if (vt != _vert_time || ft != _frag_time) {
            _vert_time = vt;
            _frag_time = ft;
            auto shaders = SSS::GL::Shaders::create();
            shaders->loadFromStrings(read_file(vert), read_file(frag));
            // Failed programs have no uniform: keep the previous one
            if (shaders->getUniformLocation("u_VP") == -1) {
                LOG_ERR("GrassField: petanque_grass shaders failed to load");
            }
            else {
                _shaders = std::move(shaders);
            }
        }
        return _shaders != nullptr;
    }

    void GrassField::drawScene(glm::mat4 const& vp, glm::mat4 const& view, glm::ivec4 const& viewport)
    {
        if (!visible || !_built || !_updateShaders())
            return;
        if (_vao == 0) {
            glGenVertexArrays(1, &_vao);
            glGenBuffers(1, &_vbo);
            glBindVertexArray(_vao);
            glBindBuffer(GL_ARRAY_BUFFER, _vbo);
            for (GLuint loc = 0; loc < 2; ++loc) {
                glEnableVertexAttribArray(loc);
                glVertexAttribPointer(loc, 4, GL_FLOAT, GL_FALSE, sizeof(Blade),
                    reinterpret_cast<void const*>(static_cast<uintptr_t>(loc * sizeof(glm::vec4))));
                glVertexAttribDivisor(loc, 1);
            }
            glBindVertexArray(0);
            glBindBuffer(GL_ARRAY_BUFFER, 0);
            _blades_dirty = true;
        }
        if (_blades_dirty) {
            glBindBuffer(GL_ARRAY_BUFFER, _vbo);
            size_t const bytes = _blades.size() * sizeof(Blade);
            if (bytes > _vbo_capacity) {
                glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(bytes), _blades.data(), GL_STATIC_DRAW);
                _vbo_capacity = bytes;
            }
            else if (bytes > 0) {
                glBufferSubData(GL_ARRAY_BUFFER, 0, static_cast<GLsizeiptr>(bytes), _blades.data());
            }
            glBindBuffer(GL_ARRAY_BUFFER, 0);
            _blades_dirty = false;
        }
        if (_blades.empty())
            return;

        Params const& p = params;
        SSS::GL::Shaders& s = *_shaders;
        s.use();
        float const L = _terrain->getSizeX(), W = _terrain->getSizeY(), S = world_scale;
        float const time = std::chrono::duration<float>(std::chrono::steady_clock::now() - _start).count();
        // Camera in court meters
        glm::vec3 const cam = glm::vec3(glm::inverse(view)[3]);
        glm::vec3 const cam_court(cam.x / S + L * 0.5f, -cam.z / S, cam.y / S);
        glm::vec2 const wind = glm::length(p.wind_dir) > 1e-5f ? glm::normalize(p.wind_dir) : glm::vec2(1.f, 0.f);
        glUniformMatrix4fv(s.getUniformLocation("u_VP"), 1, GL_FALSE, &vp[0][0]);
        glUniform4f(s.getUniformLocation("u_Court"), L, W, S, time);
        glUniform3fv(s.getUniformLocation("u_Camera"), 1, &cam_court.x);
        glUniform4f(s.getUniformLocation("u_Wind"), wind.x, wind.y, p.wind_strength, p.wind_speed);
        glUniform4f(s.getUniformLocation("u_Shape"), p.face_camera, p.lay_angle, p.wind_scale, 0.f);
        glUniform3fv(s.getUniformLocation("u_Colors"), 3, &p.colors[0].x);
        glUniform4f(s.getUniformLocation("u_Look"), p.color_jitter, p.base_dark, std::max(p.base_height, 0.01f), 0.f);
        glUniform4f(s.getUniformLocation("u_FlatTint"), p.flat_tint.x, p.flat_tint.y, p.flat_tint.z, p.flat_tint_amount);
        glUniform1i(s.getUniformLocation("u_Segments"), blade_segments);
        // Balls on the ground: the blades under them fade out
        std::array<glm::vec4, max_balls> balls{};
        int ball_count = 0;
        for (auto const& [id, ball] : _balls) {
            if (ball_count >= max_balls)
                break;
            balls[ball_count++] = glm::vec4(ball, 0.f);
        }
        glUniform4fv(s.getUniformLocation("u_Balls"), max_balls, &balls[0].x);
        glUniform1i(s.getUniformLocation("u_BallCount"), ball_count);
        glUniform2f(s.getUniformLocation("u_Fade"), p.fade_inner, std::max(p.fade_radius, p.fade_inner + 0.01f));
        glUniform1i(s.getUniformLocation("u_Trail"), 1);
        glActiveTexture(GL_TEXTURE1);
        _trail_texture->bind();
        // Ground heights: the blades on the relief
        GLuint const heights = _terrain->getHeightTexture();
        glUniform1i(s.getUniformLocation("u_Height"), 2);
        glUniform1i(s.getUniformLocation("u_HasHeight"), heights != 0 ? 1 : 0);
        glActiveTexture(GL_TEXTURE2);
        glBindTexture(GL_TEXTURE_2D, heights);

        GLboolean const cull = glIsEnabled(GL_CULL_FACE);
        if (cull)
            glDisable(GL_CULL_FACE);
        glDisable(GL_BLEND);
        glBindVertexArray(_vao);
        glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, blade_vertices, static_cast<GLsizei>(_blades.size()));
        glBindVertexArray(0);
        if (cull)
            glEnable(GL_CULL_FACE);
        glActiveTexture(GL_TEXTURE2);
        glBindTexture(GL_TEXTURE_2D, 0);
        glActiveTexture(GL_TEXTURE0);
        (void)viewport;
    }
}
