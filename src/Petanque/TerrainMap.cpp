#include "Petanque/TerrainMap.hpp"

#include <algorithm>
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
        // Defaults: sand stops fast & barely bounces, gravel deflects, dirt
        // rolls far, grass in between
        _materials[Gravel] = make("gravier", 0.09f, 0.2f, 0.25f, 0.35f, 0.10f, 0.0008f, 0.05f, 0.8f,
            { 0.66f, 0.62f, 0.56f }, { 0.38f, 0.35f, 0.31f }, 1.f);
        _materials[Sand] = make("sable", 0.16f, 1.6f, 0.05f, 0.85f, 0.01f, 0.004f, 0.08f, 0.5f,
            { 0.91f, 0.81f, 0.60f }, { 0.80f, 0.68f, 0.46f }, 0.25f);
        _materials[Dirt] = make("terre", 0.06f, 0.1f, 0.30f, 0.25f, 0.006f, 0.0015f, 0.04f, 1.f,
            { 0.58f, 0.43f, 0.30f }, { 0.44f, 0.31f, 0.21f }, 0.45f);
        _materials[Grass] = make("herbe", 0.11f, 0.5f, 0.15f, 0.50f, 0.03f, 0.0005f, 0.02f, 0.9f,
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
        float const h0 = _cell(b.i0, b.j0).height + (_cell(b.i1, b.j0).height - _cell(b.i0, b.j0).height) * b.fx;
        float const h1 = _cell(b.i0, b.j1).height + (_cell(b.i1, b.j1).height - _cell(b.i0, b.j1).height) * b.fx;
        return h0 + (h1 - h0) * b.fy;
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
        }
        _markAllDirty();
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
        _markAllDirty();
    }

    void TerrainMap::stampCrater(float x, float y, float radius, float depth, float rim)
    {
        if (radius <= 0.f || depth == 0.f)
            return;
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

    void TerrainMap::resetHeight()
    {
        for (Cell& c : _cells) {
            c.height = 0.f;
            c.disturb = 0.f;
        }
        _markAllDirty();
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
        bool loaded = false;
        for (Swatch& s : _swatches) {
            if (!s.texture || !s.pixels.empty())
                continue;
            int w = 0, h = 0;
            s.texture->getCurrentDimensions(w, h);
            if (w <= 0 || h <= 0 || s.texture->getFrames().empty())
                continue;
            auto const& pixels = s.texture->getRawPixels(0);
            if (pixels.size() < static_cast<size_t>(w) * h)
                continue;
            s.w = w;
            s.h = h;
            s.pixels.assign(pixels.begin(), pixels.begin() + static_cast<size_t>(w) * h);
            loaded = true;
        }
        return loaded;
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
                // Slope shading (lit side brighter) & disturbance darkening
                glm::vec2 const grad = gradient(x, y);
                glm::vec3 const n = glm::normalize(glm::vec3(-grad.x, -grad.y, 1.f));
                float const lambert = glm::dot(n, light) / std::max(light.z, 0.05f);
                float shade = 1.f + height_shade * (lambert - 1.f);
                shade *= 1.f - disturb_shade * std::min(disturbance(x, y), 1.f);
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
        _update_ms = std::chrono::duration<float, std::milli>(std::chrono::steady_clock::now() - start).count();
    }
}
