#include "Petanque/TerrainMap.hpp"

#include <algorithm>
#include <cfloat>
#include <chrono>
#include <cmath>

namespace Petanque {

    namespace {
        uint32_t hash32(uint32_t x)
        {
            x ^= x >> 16; x *= 0x7feb352dU;
            x ^= x >> 15; x *= 0x846ca68bU;
            x ^= x >> 16;
            return x;
        }
        float hash01(int x, int y, uint32_t seed)
        {
            return static_cast<float>(hash32(static_cast<uint32_t>(x) * 73856093U
                ^ static_cast<uint32_t>(y) * 19349663U ^ seed * 83492791U) & 0xffffffU) / 16777215.f;
        }
        // Smooth value noise, 0-1
        float valueNoise(float x, float y, uint32_t seed)
        {
            int const xi = static_cast<int>(std::floor(x)), yi = static_cast<int>(std::floor(y));
            float const fx = x - xi, fy = y - yi;
            float const ux = fx * fx * (3.f - 2.f * fx), uy = fy * fy * (3.f - 2.f * fy);
            float const a = hash01(xi, yi, seed), b = hash01(xi + 1, yi, seed);
            float const c = hash01(xi, yi + 1, seed), d = hash01(xi + 1, yi + 1, seed);
            return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uy;
        }
        float fbm(float x, float y, uint32_t seed)
        {
            return 0.55f * valueNoise(x, y, seed) + 0.3f * valueNoise(x * 2.1f, y * 2.1f, seed + 1)
                + 0.15f * valueNoise(x * 4.3f, y * 4.3f, seed + 2);
        }
        uint8_t to8(float v) { return static_cast<uint8_t>(std::clamp(v, 0.f, 1.f) * 255.f + 0.5f); }
        // Smooth value noise, -1 to 1, C2 (quintic): its slopes are smooth too
        float reliefNoise(float x, float y, uint32_t seed)
        {
            int const xi = static_cast<int>(std::floor(x)), yi = static_cast<int>(std::floor(y));
            float const fx = x - xi, fy = y - yi;
            float const ux = fx * fx * fx * (fx * (fx * 6.f - 15.f) + 10.f);
            float const uy = fy * fy * fy * (fy * (fy * 6.f - 15.f) + 10.f);
            float const a = hash01(xi, yi, seed), b = hash01(xi + 1, yi, seed);
            float const c = hash01(xi, yi + 1, seed), d = hash01(xi + 1, yi + 1, seed);
            float const ab = a + (b - a) * ux, cd = c + (d - c) * ux;
            return (ab + (cd - ab) * uy) * 2.f - 1.f;
        }

        Material make(char const* name, float roll, float drag, float rest, float absorb,
            float defl, float soft, float gain, float grip, glm::vec3 a, glm::vec3 b, float grain)
        {
            Material m;
            m.name = name;
            m.roll_friction = roll; m.drag = drag; m.restitution = rest; m.absorb = absorb;
            m.deflection = defl; m.softness = soft; m.disturb_gain = gain; m.grip = grip;
            m.color_a = a; m.color_b = b; m.grain = grain;
            return m;
        }
    }

    TerrainMap::TerrainMap(int cells_x, int cells_y, float size_x, float size_y, int display_scale)
        : _cells_x(std::max(cells_x, 2)), _cells_y(std::max(cells_y, 2)),
        _size_x(std::max(size_x, 0.1f)), _size_y(std::max(size_y, 0.1f)),
        _scale(std::clamp(display_scale, 1, 8))
    {
        // Defaults: dirt is the base (grips, no sliding), sand swallows a
        // landing ball & slows a rolling one (it can still be crossed), gravel
        // deflects, grass alone slides (hard to land on, the ball keeps its
        // speed & follows slopes)
        _materials[Gravel] = make("gravier", 0.09f, 0.2f, 0.25f, 0.35f, 0.10f, 0.0008f, 0.05f, 0.8f,
            { 0.66f, 0.62f, 0.56f }, { 0.38f, 0.35f, 0.31f }, 1.f);
        _materials[Sand] = make("sable", 0.10f, 1.2f, 0.05f, 0.50f, 0.01f, 0.004f, 0.08f, 0.5f,
            { 0.91f, 0.81f, 0.60f }, { 0.80f, 0.68f, 0.46f }, 0.25f);
        _materials[Dirt] = make("terre", 0.10f, 0.3f, 0.30f, 0.35f, 0.006f, 0.001f, 0.04f, 1.f,
            { 0.58f, 0.43f, 0.30f }, { 0.44f, 0.31f, 0.21f }, 0.45f);
        _materials[Grass] = make("herbe", 0.05f, 0.08f, 0.35f, 0.12f, 0.007f, 0.0005f, 0.02f, 0.7f,
            { 0.40f, 0.58f, 0.27f }, { 0.23f, 0.40f, 0.16f }, 0.7f);

        _cells.resize(static_cast<size_t>(_cells_x) * _cells_y);
        _tex_w = _cells_x * _scale;
        _tex_h = _cells_y * _scale;
        _pixels.resize(static_cast<size_t>(_tex_w) * _tex_h);
        _noise_fine.resize(_pixels.size());
        _noise_smooth.resize(_pixels.size());
        float const texels_per_m = _tex_w / _size_x;
        for (int ty = 0; ty < _tex_h; ++ty) {
            for (int tx = 0; tx < _tex_w; ++tx) {
                size_t const k = static_cast<size_t>(ty) * _tex_w + tx;
                _noise_fine[k] = to8(hash01(tx, ty, 7));
                // Blotches of ~12 cm
                _noise_smooth[k] = to8(fbm(tx / texels_per_m * 8.f, ty / texels_per_m * 8.f, 11));
            }
        }
        _texture = SSS::GL::Texture::create();
        fill(Dirt);
    }

    TerrainMap::Shared TerrainMap::create(int cells_x, int cells_y, float size_x, float size_y, int display_scale)
    {
        return Shared(new TerrainMap(cells_x, cells_y, size_x, size_y, display_scale));
    }

    TerrainMap::~TerrainMap()
    {
        if (_height_texture != 0)
            glDeleteTextures(1, &_height_texture);
    }

    Material const& TerrainMap::getMaterial(int id) const
    {
        return _materials.at(static_cast<size_t>(std::clamp(id, 0, MaterialCount - 1)));
    }

    void TerrainMap::setMaterial(int id, Material const& material)
    {
        if (id < 0 || id >= MaterialCount)
            return;
        _materials[id] = material;
        _markAllDirty();
    }

    glm::vec2 TerrainMap::_toCell(float x, float y) const
    {
        return { x / _size_x * _cells_x, (_size_y * 0.5f - y) / _size_y * _cells_y };
    }

    TerrainMap::Bilinear TerrainMap::_bilinear(float x, float y) const
    {
        glm::vec2 const c = _toCell(x, y) - 0.5f;
        float const cx = std::clamp(c.x, 0.f, static_cast<float>(_cells_x - 1));
        float const cy = std::clamp(c.y, 0.f, static_cast<float>(_cells_y - 1));
        Bilinear b;
        b.i0 = static_cast<int>(cx);
        b.j0 = static_cast<int>(cy);
        b.i1 = std::min(b.i0 + 1, _cells_x - 1);
        b.j1 = std::min(b.j0 + 1, _cells_y - 1);
        b.fx = cx - b.i0;
        b.fy = cy - b.j0;
        return b;
    }

    float TerrainMap::height(float x, float y) const
    {
        Bilinear const b = _bilinear(x, y);
        float const h0 = _cell(b.i0, b.j0).total() + (_cell(b.i1, b.j0).total() - _cell(b.i0, b.j0).total()) * b.fx;
        float const h1 = _cell(b.i0, b.j1).total() + (_cell(b.i1, b.j1).total() - _cell(b.i0, b.j1).total()) * b.fx;
        return h0 + (h1 - h0) * b.fy;
    }

    float TerrainMap::displayHeight(float x, float y) const
    {
        Bilinear const b = _bilinear(x, y);
        float const h0 = _cell(b.i0, b.j0).shown() + (_cell(b.i1, b.j0).shown() - _cell(b.i0, b.j0).shown()) * b.fx;
        float const h1 = _cell(b.i0, b.j1).shown() + (_cell(b.i1, b.j1).shown() - _cell(b.i0, b.j1).shown()) * b.fx;
        return h0 + (h1 - h0) * b.fy;
    }

    glm::vec2 TerrainMap::_displayGradient(float x, float y) const
    {
        float const ex = _size_x / _cells_x, ey = _size_y / _cells_y;
        return { (displayHeight(x + ex, y) - displayHeight(x - ex, y)) / (2.f * ex),
                 (displayHeight(x, y + ey) - displayHeight(x, y - ey)) / (2.f * ey) };
    }

    float TerrainMap::_displayDisturbance(float x, float y) const
    {
        Bilinear const b = _bilinear(x, y);
        auto const d = [&](int i, int j) { Cell const& c = _cell(i, j); return c.disturb + c.fresh_disturb; };
        float const d0 = d(b.i0, b.j0) + (d(b.i1, b.j0) - d(b.i0, b.j0)) * b.fx;
        float const d1 = d(b.i0, b.j1) + (d(b.i1, b.j1) - d(b.i0, b.j1)) * b.fx;
        return d0 + (d1 - d0) * b.fy;
    }

    float TerrainMap::elevation(float x, float y) const
    {
        Bilinear const b = _bilinear(x, y);
        float const e0 = _cell(b.i0, b.j0).elevation + (_cell(b.i1, b.j0).elevation - _cell(b.i0, b.j0).elevation) * b.fx;
        float const e1 = _cell(b.i0, b.j1).elevation + (_cell(b.i1, b.j1).elevation - _cell(b.i0, b.j1).elevation) * b.fx;
        return e0 + (e1 - e0) * b.fy;
    }

    float TerrainMap::disturbance(float x, float y) const
    {
        Bilinear const b = _bilinear(x, y);
        float const d0 = _cell(b.i0, b.j0).disturb + (_cell(b.i1, b.j0).disturb - _cell(b.i0, b.j0).disturb) * b.fx;
        float const d1 = _cell(b.i0, b.j1).disturb + (_cell(b.i1, b.j1).disturb - _cell(b.i0, b.j1).disturb) * b.fx;
        return d0 + (d1 - d0) * b.fy;
    }

    glm::vec2 TerrainMap::gradient(float x, float y) const
    {
        float const ex = _size_x / _cells_x, ey = _size_y / _cells_y;
        return { (height(x + ex, y) - height(x - ex, y)) / (2.f * ex),
                 (height(x, y + ey) - height(x, y - ey)) / (2.f * ey) };
    }

    glm::vec4 TerrainMap::weights(float x, float y) const
    {
        Bilinear const b = _bilinear(x, y);
        glm::vec4 w(0.f);
        float const k[4] = { (1 - b.fx) * (1 - b.fy), b.fx * (1 - b.fy), (1 - b.fx) * b.fy, b.fx * b.fy };
        Cell const* cells[4] = { &_cell(b.i0, b.j0), &_cell(b.i1, b.j0), &_cell(b.i0, b.j1), &_cell(b.i1, b.j1) };
        for (int c = 0; c < 4; ++c)
            for (int m = 0; m < MaterialCount; ++m)
                w[m] += k[c] * cells[c]->w[m];
        float const sum = w.x + w.y + w.z + w.w;
        return sum > 0.f ? w / sum : glm::vec4(0.f, 0.f, 1.f, 0.f);
    }

    int TerrainMap::dominant(float x, float y) const
    {
        glm::vec4 const w = weights(x, y);
        int best = 0;
        for (int m = 1; m < MaterialCount; ++m)
            if (w[m] > w[best])
                best = m;
        return best;
    }

    GroundSample TerrainMap::sample(float x, float y) const
    {
        GroundSample s;
        glm::vec4 const w = weights(x, y);
        Material& p = s.props;
        p.roll_friction = p.drag = p.restitution = p.absorb = 0.f;
        p.deflection = p.softness = p.disturb_gain = p.grip = 0.f;
        for (int m = 0; m < MaterialCount; ++m) {
            Material const& mat = _materials[m];
            p.roll_friction += w[m] * mat.roll_friction;
            p.drag += w[m] * mat.drag;
            p.restitution += w[m] * mat.restitution;
            p.absorb += w[m] * mat.absorb;
            p.deflection += w[m] * mat.deflection;
            p.softness += w[m] * mat.softness;
            p.disturb_gain += w[m] * mat.disturb_gain;
            p.grip += w[m] * mat.grip;
        }
        p.name = _materials[dominant(x, y)].name;
        s.height = height(x, y);
        s.gradient = gradient(x, y);
        s.disturb = disturbance(x, y);
        return s;
    }

    void TerrainMap::fill(int id)
    {
        id = std::clamp(id, 0, MaterialCount - 1);
        for (Cell& c : _cells) {
            c.w.fill(0);
            c.w[id] = 255;
            c.height = 0.f;
            c.disturb = 0.f;
            c.elevation = 0.f;
        }
        ++_revision;
        _elevationChanged();
    }

    void TerrainMap::paintCircle(int id, float x, float y, float radius, float strength, float feather)
    {
        if (id < 0 || id >= MaterialCount || radius <= 0.f)
            return;
        strength = std::clamp(strength, 0.f, 1.f);
        feather = std::clamp(feather, 0.001f, 1.f);
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        for (int j = 0; j < _cells_y; ++j) {
            float const cy = _size_y * 0.5f - (j + 0.5f) * ch;
            if (std::abs(cy - y) > radius)
                continue;
            for (int i = 0; i < _cells_x; ++i) {
                float const cx = (i + 0.5f) * cw;
                float const d = std::hypot(cx - x, cy - y) / radius;
                if (d >= 1.f)
                    continue;
                float const edge = std::clamp((1.f - d) / feather, 0.f, 1.f);
                float const t = strength * edge * edge * (3.f - 2.f * edge);
                Cell& c = _cell(i, j);
                int sum = 0;
                for (int m = 0; m < MaterialCount; ++m) {
                    float const target = m == id ? 255.f : 0.f;
                    c.w[m] = static_cast<uint8_t>(std::lround(c.w[m] + (target - c.w[m]) * t));
                    sum += c.w[m];
                }
                // Keep the sum at 255 (rounding)
                c.w[id] = static_cast<uint8_t>(std::clamp(c.w[id] + 255 - sum, 0, 255));
            }
        }
        ++_revision;
        _markDirty(x - radius, y - radius, x + radius, y + radius);
    }

    void TerrainMap::paintRect(int id, float x0, float y0, float x1, float y1, float strength, float feather)
    {
        if (id < 0 || id >= MaterialCount)
            return;
        if (x0 > x1) std::swap(x0, x1);
        if (y0 > y1) std::swap(y0, y1);
        strength = std::clamp(strength, 0.f, 1.f);
        feather = std::max(feather, 1e-3f);
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        for (int j = 0; j < _cells_y; ++j) {
            float const cy = _size_y * 0.5f - (j + 0.5f) * ch;
            if (cy < y0 || cy > y1)
                continue;
            for (int i = 0; i < _cells_x; ++i) {
                float const cx = (i + 0.5f) * cw;
                if (cx < x0 || cx > x1)
                    continue;
                float const inside = std::min({ cx - x0, x1 - cx, cy - y0, y1 - cy });
                float const edge = std::clamp(inside / feather, 0.f, 1.f);
                float const t = strength * edge * edge * (3.f - 2.f * edge);
                Cell& c = _cell(i, j);
                int sum = 0;
                for (int m = 0; m < MaterialCount; ++m) {
                    float const target = m == id ? 255.f : 0.f;
                    c.w[m] = static_cast<uint8_t>(std::lround(c.w[m] + (target - c.w[m]) * t));
                    sum += c.w[m];
                }
                c.w[id] = static_cast<uint8_t>(std::clamp(c.w[id] + 255 - sum, 0, 255));
            }
        }
        ++_revision;
        _markDirty(x0, y0, x1, y1);
    }

    void TerrainMap::paintNoise(int id, float threshold, float scale, uint32_t seed)
    {
        if (id < 0 || id >= MaterialCount)
            return;
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        for (int j = 0; j < _cells_y; ++j) {
            for (int i = 0; i < _cells_x; ++i) {
                float const cx = (i + 0.5f) * cw, cy = (j + 0.5f) * ch;
                float const n = fbm(cx * scale, cy * scale, seed);
                // Soft edge over 0.06 of noise
                float const t = std::clamp((n - threshold) / 0.06f, 0.f, 1.f);
                if (t <= 0.f)
                    continue;
                Cell& c = _cell(i, j);
                int sum = 0;
                for (int m = 0; m < MaterialCount; ++m) {
                    float const target = m == id ? 255.f : 0.f;
                    c.w[m] = static_cast<uint8_t>(std::lround(c.w[m] + (target - c.w[m]) * t));
                    sum += c.w[m];
                }
                c.w[id] = static_cast<uint8_t>(std::clamp(c.w[id] + 255 - sum, 0, 255));
            }
        }
        ++_revision;
        _markAllDirty();
    }

    bool TerrainMap::paintImage(SSS::GL::Texture::Shared const& image,
        std::array<glm::vec3, MaterialCount> const& colors, int blur)
    {
        if (!image || image->getFrames().empty())
            return false;
        int w = 0, h = 0;
        image->getCurrentDimensions(w, h);
        auto const& pixels = image->getRawPixels(0);
        if (w <= 0 || h <= 0 || pixels.size() < static_cast<size_t>(w) * h)
            return false;
        // Nearest material of each cell's pixel (nearest pixel)
        std::vector<int> ids(_cells.size());
        for (int j = 0; j < _cells_y; ++j) {
            int const py = std::min(static_cast<int>((j + 0.5f) / _cells_y * h), h - 1);
            for (int i = 0; i < _cells_x; ++i) {
                int const px = std::min(static_cast<int>((i + 0.5f) / _cells_x * w), w - 1);
                SSS::RGBA32 const p = pixels[static_cast<size_t>(py) * w + px];
                glm::vec3 const c = glm::vec3(p.r, p.g, p.b) / 255.f;
                int best = 0;
                float best_d = FLT_MAX;
                for (int m = 0; m < MaterialCount; ++m) {
                    glm::vec3 const d = c - colors[m];
                    float const dd = glm::dot(d, d);
                    if (dd < best_d) { best_d = dd; best = m; }
                }
                ids[static_cast<size_t>(j) * _cells_x + i] = best;
            }
        }
        // Weights: share of each material in the (2 blur + 1)^2 cells around
        // (clamped to the court)
        blur = std::clamp(blur, 0, 16);
        for (int j = 0; j < _cells_y; ++j) {
            for (int i = 0; i < _cells_x; ++i) {
                std::array<int, MaterialCount> count{};
                int total = 0;
                for (int dj = -blur; dj <= blur; ++dj) {
                    int const jj = std::clamp(j + dj, 0, _cells_y - 1);
                    for (int di = -blur; di <= blur; ++di) {
                        int const ii = std::clamp(i + di, 0, _cells_x - 1);
                        ++count[ids[static_cast<size_t>(jj) * _cells_x + ii]];
                        ++total;
                    }
                }
                Cell& c = _cell(i, j);
                int sum = 0, top = 0;
                for (int m = 0; m < MaterialCount; ++m) {
                    c.w[m] = static_cast<uint8_t>(count[m] * 255 / total);
                    sum += c.w[m];
                    if (count[m] > count[top]) top = m;
                }
                c.w[top] = static_cast<uint8_t>(std::clamp(c.w[top] + 255 - sum, 0, 255));
            }
        }
        ++_revision;
        _markAllDirty();
        return true;
    }

    void TerrainMap::stampCrater(float x, float y, float radius, float depth, float rim, bool display_only)
    {
        if (radius <= 0.f || depth == 0.f)
            return;
        // (display only: added, so that the same stamp with -depth takes it back)
        float const sign = depth > 0.f ? 1.f : -1.f;
        float const reach = radius * 1.6f;
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        for (int j = 0; j < _cells_y; ++j) {
            float const cy = _size_y * 0.5f - (j + 0.5f) * ch;
            if (std::abs(cy - y) > reach)
                continue;
            for (int i = 0; i < _cells_x; ++i) {
                float const cx = (i + 0.5f) * cw;
                float const d = std::hypot(cx - x, cy - y) / radius;
                if (d >= 1.6f)
                    continue;
                // Gaussian dent, a ring of raised ground around it
                float const dent = -depth * std::exp(-d * d * 2.5f);
                float const ring = depth * rim * std::exp(-(d - 1.15f) * (d - 1.15f) * 14.f);
                Cell& c = _cell(i, j);
                if (display_only) {
                    c.fresh += dent + ring;
                    c.fresh_disturb += sign * 0.6f * std::exp(-d * d);
                    // (back to exactly nothing once taken back)
                    if (std::abs(c.fresh) < 1e-7f) c.fresh = 0.f;
                    if (std::abs(c.fresh_disturb) < 1e-6f) c.fresh_disturb = 0.f;
                    continue;
                }
                c.height += dent + ring;
                c.disturb = std::min(c.disturb + 0.6f * std::exp(-d * d), 2.f);
            }
        }
        _markDirty(x - reach, y - reach, x + reach, y + reach);
    }

    void TerrainMap::disturb(float x, float y, float radius, float amount)
    {
        if (radius <= 0.f || amount == 0.f)
            return;
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        for (int j = 0; j < _cells_y; ++j) {
            float const cy = _size_y * 0.5f - (j + 0.5f) * ch;
            if (std::abs(cy - y) > radius)
                continue;
            for (int i = 0; i < _cells_x; ++i) {
                float const cx = (i + 0.5f) * cw;
                float const d = std::hypot(cx - x, cy - y) / radius;
                if (d >= 1.f)
                    continue;
                Cell& c = _cell(i, j);
                c.disturb = std::clamp(c.disturb + amount * (1.f - d), 0.f, 2.f);
            }
        }
        _markDirty(x - radius, y - radius, x + radius, y + radius);
    }

    void TerrainMap::turn()
    {
        // Cell (i, j) -> (cells_x-1-i, cells_y-1-j): index k -> count-1-k
        std::reverse(_cells.begin(), _cells.end());
        ++_revision;
        _elevationChanged();
    }

    void TerrainMap::resetHeight()
    {
        for (Cell& c : _cells) {
            c.height = 0.f;
            c.disturb = 0.f;
            c.fresh = 0.f;
            c.fresh_disturb = 0.f;
        }
        _markAllDirty();
    }

    void TerrainMap::rake(float x0, float x1, float radius, float keep)
    {
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        int const ia = std::clamp(static_cast<int>(std::floor(std::min(x0, x1) / cw)), 0, _cells_x);
        int const ib = std::clamp(static_cast<int>(std::ceil(std::max(x0, x1) / cw)), 0, _cells_x);
        if (ia >= ib)
            return;
        int const rx = std::max(0, static_cast<int>(std::lround(radius / cw)));
        int const ry = std::max(0, static_cast<int>(std::lround(radius / ch)));
        int const w = ib - ia;
        keep = std::clamp(keep, 0.f, 1.f);
        // Box blur of the marks & disturbance (the elevation untouched):
        // along x (reading the neighbors outside the band), then along y
        std::vector<glm::vec2> tmp(static_cast<size_t>(w) * _cells_y), out(tmp.size());
        for (int j = 0; j < _cells_y; ++j)
            for (int i = ia; i < ib; ++i) {
                glm::vec2 sum(0.f);
                int n = 0;
                for (int k = std::max(i - rx, 0); k <= std::min(i + rx, _cells_x - 1); ++k, ++n)
                    sum += glm::vec2(_cell(k, j).height, _cell(k, j).disturb);
                tmp[static_cast<size_t>(j) * w + (i - ia)] = sum / static_cast<float>(n);
            }
        for (int j = 0; j < _cells_y; ++j)
            for (int i = 0; i < w; ++i) {
                glm::vec2 sum(0.f);
                int n = 0;
                for (int k = std::max(j - ry, 0); k <= std::min(j + ry, _cells_y - 1); ++k, ++n)
                    sum += tmp[static_cast<size_t>(k) * w + i];
                out[static_cast<size_t>(j) * w + i] = sum / static_cast<float>(n);
            }
        for (int j = 0; j < _cells_y; ++j)
            for (int i = ia; i < ib; ++i) {
                Cell& c = _cell(i, j);
                glm::vec2 const v = out[static_cast<size_t>(j) * w + (i - ia)] * keep;
                c.height = v.x;
                c.disturb = std::clamp(v.y, 0.f, 2.f);
            }
        _markDirty(ia * cw, -_size_y, ib * cw, _size_y);
    }

    void TerrainMap::relax(float rate, float dt)
    {
        if (rate <= 0.f || dt <= 0.f)
            return;
        float const k = std::exp(-rate * dt);
        bool changed = false;
        for (Cell& c : _cells) {
            if (c.disturb != 0.f || c.height != 0.f) {
                c.disturb *= k;
                c.height *= k;
                if (std::abs(c.disturb) < 1e-3f) c.disturb = 0.f;
                if (std::abs(c.height) < 1e-5f) c.height = 0.f;
                changed = true;
            }
        }
        if (changed)
            _markAllDirty();
    }

    void TerrainMap::addElevationNoise(float amplitude, float scale, uint32_t seed, int octaves, float roughness)
    {
        if (amplitude == 0.f || scale <= 0.f)
            return;
        octaves = std::clamp(octaves, 1, 8);
        roughness = std::clamp(roughness, 0.f, 1.f);
        // Octaves turned from each other (no grid-aligned ridges), weights
        // normalized: the sum stays within -1 to 1
        float norm = 0.f, w = 1.f;
        for (int o = 0; o < octaves; ++o, w *= roughness)
            norm += w;
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        std::vector<float> added(_cells.size());
        double sum = 0.;
        for (int j = 0; j < _cells_y; ++j) {
            float const y = _size_y * 0.5f - (j + 0.5f) * ch;
            for (int i = 0; i < _cells_x; ++i) {
                float const x = (i + 0.5f) * cw;
                float n = 0.f, f = scale, a = 1.f;
                for (int o = 0; o < octaves; ++o) {
                    float const ang = 0.9f * o;
                    float const ca = std::cos(ang), sa = std::sin(ang);
                    n += a * reliefNoise((ca * x - sa * y) * f + 17.3f * o, (sa * x + ca * y) * f, seed + 101U * o);
                    f *= 2.f;
                    a *= roughness;
                }
                // Value noise rarely nears its extremes: stretched so the
                // peaks reach about the amplitude, saturating smoothly (a
                // hard clamp would leave flat tops with sharp creases)
                float const v = std::tanh(n / norm * 1.8f) * amplitude;
                added[static_cast<size_t>(j) * _cells_x + i] = v;
                sum += v;
            }
        }
        // The court's average elevation unchanged
        float const mean = static_cast<float>(sum / static_cast<double>(added.size()));
        for (size_t k = 0; k < _cells.size(); ++k)
            _cells[k].elevation += added[k] - mean;
        _elevationChanged();
    }

    void TerrainMap::addElevationTilt(float rise_x, float rise_y)
    {
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        for (int j = 0; j < _cells_y; ++j) {
            float const y = _size_y * 0.5f - (j + 0.5f) * ch;
            for (int i = 0; i < _cells_x; ++i) {
                float const x = (i + 0.5f) * cw;
                _cell(i, j).elevation += rise_x * (x - _size_x * 0.5f) + rise_y * y;
            }
        }
        _elevationChanged();
    }

    void TerrainMap::flattenElevation(float x, float y, float radius, float feather)
    {
        radius = std::max(radius, 0.f);
        feather = std::max(feather, 1e-3f);
        float const level = elevation(x, y);
        float const reach = radius + feather;
        float const cw = _size_x / _cells_x, ch = _size_y / _cells_y;
        for (int j = 0; j < _cells_y; ++j) {
            float const cy = _size_y * 0.5f - (j + 0.5f) * ch;
            if (std::abs(cy - y) > reach)
                continue;
            for (int i = 0; i < _cells_x; ++i) {
                float const cx = (i + 0.5f) * cw;
                float const d = std::hypot(cx - x, cy - y);
                if (d >= reach)
                    continue;
                float const e = std::clamp((reach - d) / feather, 0.f, 1.f);
                float const t = e * e * (3.f - 2.f * e);
                Cell& c = _cell(i, j);
                c.elevation += (level - c.elevation) * t;
            }
        }
        _elevationChanged();
    }

    bool TerrainMap::addElevationImage(SSS::GL::Texture::Shared const& image, float amplitude)
    {
        if (!image || image->getFrames().empty())
            return false;
        int w = 0, h = 0;
        image->getCurrentDimensions(w, h);
        auto const& pixels = image->getRawPixels(0);
        if (w <= 0 || h <= 0 || pixels.size() < static_cast<size_t>(w) * h)
            return false;
        auto const grey = [&](int px, int py) {
            SSS::RGBA32 const p = pixels[static_cast<size_t>(std::clamp(py, 0, h - 1)) * w + std::clamp(px, 0, w - 1)];
            return (0.299f * p.r + 0.587f * p.g + 0.114f * p.b) / 255.f;
        };
        for (int j = 0; j < _cells_y; ++j) {
            // Pixel coordinates (centers at integers) of the cell's center
            float const py = (j + 0.5f) / _cells_y * h - 0.5f;
            int const y0 = static_cast<int>(std::floor(py));
            float const fy = py - y0;
            for (int i = 0; i < _cells_x; ++i) {
                float const px = (i + 0.5f) / _cells_x * w - 0.5f;
                int const x0 = static_cast<int>(std::floor(px));
                float const fx = px - x0;
                float const g0 = grey(x0, y0) + (grey(x0 + 1, y0) - grey(x0, y0)) * fx;
                float const g1 = grey(x0, y0 + 1) + (grey(x0 + 1, y0 + 1) - grey(x0, y0 + 1)) * fx;
                float const g = g0 + (g1 - g0) * fy;
                _cell(i, j).elevation += (g * 2.f - 1.f) * amplitude;
            }
        }
        _elevationChanged();
        return true;
    }

    void TerrainMap::clearElevation()
    {
        for (Cell& c : _cells)
            c.elevation = 0.f;
        _elevationChanged();
    }

    void TerrainMap::_elevationChanged()
    {
        glm::vec2 range(FLT_MAX, -FLT_MAX);
        for (Cell const& c : _cells) {
            range.x = std::min(range.x, c.elevation);
            range.y = std::max(range.y, c.elevation);
        }
        _elevation_range = _cells.empty() ? glm::vec2(0.f) : range;
        _markAllDirty();
    }

    void TerrainMap::setSwatch(int id, SSS::GL::Texture::Shared texture, float tile)
    {
        if (id < 0 || id >= MaterialCount)
            return;
        _swatches[id] = Swatch{};
        _swatches[id].texture = std::move(texture);
        _swatches[id].tile = std::max(tile, 0.01f);
        _markAllDirty();
    }

    bool TerrainMap::_loadSwatches()
    {
        // true if it just loaded
        auto const load = [](Swatch& s) {
            if (!s.texture || !s.pixels.empty())
                return false;
            int w = 0, h = 0;
            s.texture->getCurrentDimensions(w, h);
            if (w <= 0 || h <= 0 || s.texture->getFrames().empty())
                return false;
            auto const& pixels = s.texture->getRawPixels(0);
            if (pixels.size() < static_cast<size_t>(w) * h)
                return false;
            s.w = w;
            s.h = h;
            s.pixels.assign(pixels.begin(), pixels.begin() + static_cast<size_t>(w) * h);
            return true;
        };
        bool loaded = false;
        for (Swatch& s : _swatches)
            loaded = load(s) || loaded;
        loaded = load(_scuff_swatch) || loaded;
        return loaded;
    }

    float TerrainMap::_scuffReach() const noexcept
    {
        return std::max(std::max(_scuff.radius, 0.01f) * (1.f + std::max(_scuff.fray, 0.f)), _scuff.core_radius);
    }

    void TerrainMap::_markScuffDirty()
    {
        if (!_has_scuff)
            return;
        float const r = _scuffReach();
        _markDirty(_scuff.center.x - r, _scuff.center.y - r, _scuff.center.x + r, _scuff.center.y + r);
    }

    void TerrainMap::setScuff(Scuff const& scuff)
    {
        // The old patch's ground redrawn without it, the new one with it
        _markScuffDirty();
        _scuff = scuff;
        _scuff.radius = std::max(_scuff.radius, 0.01f);
        _scuff.fray = std::clamp(_scuff.fray, 0.f, 0.9f);
        _scuff.feather = std::clamp(_scuff.feather, 0.01f, 1.f);
        _scuff.core_radius = std::max(_scuff.core_radius, 0.f);
        _has_scuff = true;
        _markScuffDirty();
    }

    void TerrainMap::clearScuff()
    {
        if (!_has_scuff)
            return;
        _markScuffDirty();
        _has_scuff = false;
    }

    void TerrainMap::setScuffTexture(SSS::GL::Texture::Shared texture, float tile)
    {
        _scuff_swatch = Swatch{};
        _scuff_swatch.texture = std::move(texture);
        _scuff_swatch.tile = tile;
        _markScuffDirty();
    }

    namespace {
        float smoothstep(float a, float b, float v)
        {
            float const t = std::clamp((v - a) / (b - a), 0.f, 1.f);
            return t * t * (3.f - 2.f * t);
        }
    }

    float TerrainMap::_scuffBody(float dx, float dy, float& edge, float& d) const
    {
        Scuff const& s = _scuff;
        // In radii from the center (the noises scale with the patch)
        float const u = dx / s.radius, v = dy / s.radius;
        uint32_t const seed = s.seed * 2654435761U;
        // Frayed edge: the radius wanders in & out around the patch
        edge = 1.f + s.fray * (2.f * fbm(u * 1.6f + 17.f, v * 1.6f + 5.f, seed) - 1.f);
        d = std::sqrt(dx * dx + dy * dy) / s.radius;
        return 1.f - smoothstep(edge * (1.f - s.feather), edge, d);
    }

    glm::vec3 TerrainMap::_applyScuff(float x, float y, float fine, float smooth, glm::vec3 const& color) const
    {
        Scuff const& s = _scuff;
        float const dx = x - s.center.x, dy = y - s.center.y;
        float const reach = _scuffReach();
        float const d2 = dx * dx + dy * dy;
        if (d2 >= reach * reach)
            return color;
        // Within core_radius (the circle's inside): scuffed all over
        float const disc = 1.f - smoothstep(s.core_radius * 0.85f, s.core_radius, std::sqrt(d2));
        float edge, d;
        float const body = std::max(_scuffBody(dx, dy, edge, d), disc);
        if (body <= 0.f)
            return color;
        float const u = dx / s.radius, v = dy / s.radius;
        uint32_t const seed = s.seed * 2654435761U;
        // Holes & blotches: bare where the noise is high, untouched where low
        float const blotch = fbm(u * 3.2f + 3.f, v * 3.2f + 11.f, seed + 7);
        float const holes = 1.f - s.patchiness * (1.f - smoothstep(0.32f, 0.62f, blotch));
        // Streaks dragged by the feet: a noise stretched along the angle,
        // its crests thin lines, reaching a bit past the edge
        float const ca = std::cos(s.angle), sa = std::sin(s.angle);
        float const along = ca * dx + sa * dy, across = -sa * dx + ca * dy;
        float const n = valueNoise(along * 2.4f + 31.f, across * s.scratch_scale + 7.f, seed + 13);
        float const wide = 1.f - smoothstep(edge * 0.6f, edge * 1.12f, d);
        float const streak = s.scratches * smoothstep(0.66f, 0.84f, n) * wide;
        float alpha = std::clamp(s.strength * body * holes, 0.f, 1.f);
        // Look: the texture, else a grain between the two colors
        glm::vec3 c;
        Swatch const& t = _scuff_swatch;
        if (!t.pixels.empty()) {
            float tu, tv;
            if (t.tile > 0.f) {
                tu = x / t.tile;
                tv = -y / t.tile;
            }
            else {
                // Stretched over the patch, turned with it
                tu = along / (2.f * reach) + 0.5f;
                tv = 0.5f - across / (2.f * reach);
            }
            int const sx = static_cast<int>(std::floor(tu * t.w)), sy = static_cast<int>(std::floor(tv * t.h));
            SSS::RGBA32 const p = t.pixels[static_cast<size_t>(((sy % t.h) + t.h) % t.h) * t.w + ((sx % t.w) + t.w) % t.w];
            c = glm::vec3(p.r, p.g, p.b) / 255.f;
            alpha *= p.a / 255.f;
        }
        else {
            float const speck = std::clamp((fine - 0.5f) * 1.8f + 0.5f, 0.f, 1.f);
            c = s.color_a + (s.color_b - s.color_a) * (0.5f * smooth + 0.5f * speck);
        }
        // The streaks: grooves, darker, over the patch & the ground around it
        glm::vec3 const groove = c * 0.72f;
        glm::vec3 out = color + (c - color) * alpha;
        return out + (groove - out) * std::clamp(streak, 0.f, 1.f);
    }

    void TerrainMap::_markDirty(float x0, float y0, float x1, float y1)
    {
        // Court meters to texels (y down), a texel of margin for the shading
        auto const tx = [&](float x) { return static_cast<int>(std::floor(x / _size_x * _tex_w)); };
        auto const ty = [&](float y) { return static_cast<int>(std::floor((_size_y * 0.5f - y) / _size_y * _tex_h)); };
        int const ax = std::clamp(tx(x0) - 2 * _scale, 0, _tex_w), bx = std::clamp(tx(x1) + 2 * _scale, 0, _tex_w);
        int const ay = std::clamp(ty(y1) - 2 * _scale, 0, _tex_h), by = std::clamp(ty(y0) + 2 * _scale, 0, _tex_h);
        if (ax >= bx || ay >= by)
            return;
        _heights_dirty = true;
        if (_dirty_x0 >= _dirty_x1) {
            _dirty_x0 = ax; _dirty_y0 = ay; _dirty_x1 = bx; _dirty_y1 = by;
        }
        else {
            _dirty_x0 = std::min(_dirty_x0, ax); _dirty_y0 = std::min(_dirty_y0, ay);
            _dirty_x1 = std::max(_dirty_x1, bx); _dirty_y1 = std::max(_dirty_y1, by);
        }
    }

    void TerrainMap::_markAllDirty()
    {
        _dirty_x0 = 0; _dirty_y0 = 0; _dirty_x1 = _tex_w; _dirty_y1 = _tex_h;
        _heights_dirty = true;
    }

    TerrainMap::Snapshot TerrainMap::snapshot() const
    {
        Snapshot s;
        s.cells = _cells;
        s.revision = _revision;
        s.dirty_x0 = _dirty_x0; s.dirty_y0 = _dirty_y0;
        s.dirty_x1 = _dirty_x1; s.dirty_y1 = _dirty_y1;
        s.heights_dirty = _heights_dirty;
        return s;
    }

    void TerrainMap::restore(Snapshot const& s)
    {
        if (s.cells.size() != _cells.size())
            return;
        _cells = s.cells;
        _revision = s.revision;
        _dirty_x0 = s.dirty_x0; _dirty_y0 = s.dirty_y0;
        _dirty_x1 = s.dirty_x1; _dirty_y1 = s.dirty_y1;
        _heights_dirty = s.heights_dirty;
    }

    void TerrainMap::_uploadHeights()
    {
        _heights.resize(_cells.size());
        for (size_t k = 0; k < _cells.size(); ++k)
            _heights[k] = glm::vec2(_cells[k].shown(), _cells[k].elevation);
        GLint previous = 0;
        glGetIntegerv(GL_TEXTURE_BINDING_2D, &previous);
        GLint alignment = 4;
        glGetIntegerv(GL_UNPACK_ALIGNMENT, &alignment);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 8);
        if (_height_texture == 0) {
            glGenTextures(1, &_height_texture);
            glBindTexture(GL_TEXTURE_2D, _height_texture);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RG32F, _cells_x, _cells_y, 0, GL_RG, GL_FLOAT, _heights.data());
        }
        else {
            glBindTexture(GL_TEXTURE_2D, _height_texture);
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, _cells_x, _cells_y, GL_RG, GL_FLOAT, _heights.data());
        }
        glPixelStorei(GL_UNPACK_ALIGNMENT, alignment);
        glBindTexture(GL_TEXTURE_2D, static_cast<GLuint>(previous));
        _heights_dirty = false;
    }

    void TerrainMap::_compose(int x0, int y0, int x1, int y1)
    {
        glm::vec3 const light = glm::normalize(light_dir);
        float const m_per_tx = _size_x / _tex_w, m_per_ty = _size_y / _tex_h;
        for (int ty = y0; ty < y1; ++ty) {
            float const y = _size_y * 0.5f - (ty + 0.5f) * m_per_ty;
            for (int tx = x0; tx < x1; ++tx) {
                float const x = (tx + 0.5f) * m_per_tx;
                size_t const k = static_cast<size_t>(ty) * _tex_w + tx;
                glm::vec4 const w = weights(x, y);
                float const fine = _noise_fine[k] / 255.f, smooth = _noise_smooth[k] / 255.f;
                glm::vec3 color(0.f);
                for (int m = 0; m < MaterialCount; ++m) {
                    if (w[m] <= 0.f)
                        continue;
                    Material const& mat = _materials[m];
                    glm::vec3 c;
                    Swatch const& s = _swatches[m];
                    if (!s.pixels.empty()) {
                        int const sx = static_cast<int>(std::floor(x / s.tile * s.w)) % s.w;
                        int const sy = static_cast<int>(std::floor(-y / s.tile * s.h)) % s.h;
                        SSS::RGBA32 const p = s.pixels[static_cast<size_t>((sy + s.h) % s.h) * s.w + (sx + s.w) % s.w];
                        c = glm::vec3(p.r, p.g, p.b) / 255.f;
                    }
                    else {
                        // Speckles: the fine noise pushed to its extremes
                        float const speck = std::clamp((fine - 0.5f) * 2.2f + 0.5f, 0.f, 1.f);
                        float const t = smooth + (speck - smooth) * mat.grain;
                        c = mat.color_a + (mat.color_b - mat.color_a) * t;
                    }
                    color += w[m] * c;
                }
                if (_has_scuff)
                    color = _applyScuff(x, y, fine, smooth, color);
                // Slope shading (lit side brighter) & disturbance darkening
                glm::vec2 const grad = _displayGradient(x, y);
                glm::vec3 const n = glm::normalize(glm::vec3(-grad.x, -grad.y, 1.f));
                float const lambert = glm::dot(n, light) / std::max(light.z, 0.05f);
                float shade = 1.f + height_shade * (lambert - 1.f);
                shade *= 1.f - disturb_shade * std::min(_displayDisturbance(x, y), 1.f);
                color *= std::clamp(shade, 0.35f, 1.6f);
                _pixels[k] = SSS::RGBA32(0);
                _pixels[k].r = to8(color.r);
                _pixels[k].g = to8(color.g);
                _pixels[k].b = to8(color.b);
                _pixels[k].a = 255;
            }
        }
    }

    void TerrainMap::update()
    {
        auto const start = std::chrono::steady_clock::now();
        if (_loadSwatches())
            _markAllDirty();
        if (_dirty_x0 < _dirty_x1 && _dirty_y0 < _dirty_y1) {
            _compose(_dirty_x0, _dirty_y0, _dirty_x1, _dirty_y1);
            _dirty_x0 = _dirty_x1 = 0;
            _upload = true;
        }
        if (_upload) {
            _texture->editRawPixels(_pixels.data(), _tex_w, _tex_h);
            _upload = false;
        }
        if (_heights_dirty)
            _uploadHeights();
        _update_ms = std::chrono::duration<float, std::milli>(std::chrono::steady_clock::now() - start).count();
    }
}
