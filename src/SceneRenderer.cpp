#include "SceneRenderer.hpp"
#include "Dialog.hpp"
#include "MapOverlay.hpp"
#include "CameraLens.hpp"
#include <fstream>
#include <cstdio>
#include <format>
#include <unordered_map>

SceneRenderer::Shared SceneRenderer::create(SSS::GL::Camera::Shared camera)
{
    Shared renderer(new SceneRenderer());
    renderer->camera = std::move(camera);
    return renderer;
}

void SceneRenderer::removePlane(std::shared_ptr<SSS::GL::PlaneBase> plane)
{
    if (!plane)
        return;
    _plane_lighting.erase(plane.get());
    SSS::GL::PlaneRenderer::removePlane(std::move(plane));
}

void SceneRenderer::addMesh(FoldingMap::Shared mesh)
{
    if (mesh && std::find(_meshes.cbegin(), _meshes.cend(), mesh) == _meshes.cend())
        _meshes.push_back(std::move(mesh));
}

void SceneRenderer::removeMesh(FoldingMap::Shared const& mesh)
{
    std::erase(_meshes, mesh);
}

void SceneRenderer::addDrawable(std::shared_ptr<SceneDrawable> drawable)
{
    if (drawable && std::find(_drawables.cbegin(), _drawables.cend(), drawable) == _drawables.cend())
        _drawables.push_back(std::move(drawable));
}

void SceneRenderer::removeDrawable(std::shared_ptr<SceneDrawable> const& drawable)
{
    std::erase(_drawables, drawable);
}

void SceneRenderer::addScrollLayer(std::vector<SSS::GL::Plane::Shared> const& planes)
{
    ScrollLayer layer;
    layer.planes.reserve(planes.size());
    for (auto const& plane : planes) {
        if (!plane)
            continue;
        addPlane(plane);
        layer.planes.emplace_back(plane);
    }
    if (!layer.planes.empty())
        _scroll_layers.emplace_back(std::move(layer));
}

void SceneRenderer::clearScrollLayers()
{
    _scroll_layers.clear();
}

void SceneRenderer::_setupLayer(ScrollLayer& layer)
{
    // Wait for every texture to be loaded
    for (auto const& plane : layer.planes) {
        auto const tex = plane->getTexture();
        if (!tex)
            return;
        int w, h;
        tex->getCurrentDimensions(w, h);
        if (w == 0 || h == 0)
            return;
    }

    // Line the tiles up along x, the first one centered on x = 0
    layer.width = 0.f;
    float offset = 0.f;
    for (auto const& plane : layer.planes) {
        int w, h;
        plane->getTexture()->getCurrentDimensions(w, h);
        float const p_width = plane->getScaling().x *
            (static_cast<float>(w) / static_cast<float>(h));
        if (offset == 0.f) {
            offset = p_width / 2.f;
            layer.width -= offset;
        }
        plane->translate(glm::vec3(layer.width + p_width / 2.f, 0.f, 0.f));
        layer.width += p_width;
    }
    layer.width += offset;

    layer.is_setup = true;
}

void SceneRenderer::_moveLayers()
{
    auto const now = std::chrono::steady_clock::now();
    std::chrono::duration<float> const diff = now - _last_update;
    _last_update = now;
    if (!_play)
        return;

    float const coeff = -scroll_speed * diff.count();
    for (auto& layer : _scroll_layers) {
        if (!layer.is_setup)
            continue;
        float const half_width = layer.width / 2.f;
        for (auto const& plane : layer.planes) {
            plane->translate(glm::vec3(coeff, 0.f, 0.f));
            float const x = plane->getTranslation().x;
            if (coeff < 0.f && x < -half_width)
                plane->translate(glm::vec3(layer.width, 0.f, 0.f));
            else if (coeff > 0.f && x > half_width)
                plane->translate(glm::vec3(-layer.width, 0.f, 0.f));
        }
    }
}

void SceneRenderer::_sortPlanes()
{
    if (!depth_sort || !camera || _planes.size() < 2)
        return;

    // View-space z of each plane's center: the lower, the farther
    glm::mat4 const view = camera->getView();
    std::vector<std::pair<float, std::shared_ptr<SSS::GL::PlaneBase>>> keyed;
    keyed.reserve(_planes.size());
    for (auto const& plane : _planes)
        keyed.emplace_back((view * plane->getModelMat4()[3]).z, plane);

    auto const farther = [](auto const& a, auto const& b) { return a.first < b.first; };
    if (std::is_sorted(keyed.cbegin(), keyed.cend(), farther))
        return;
    // Stable: planes at the same depth keep their insertion order
    std::stable_sort(keyed.begin(), keyed.end(), farther);
    for (size_t i = 0; i < keyed.size(); ++i)
        _planes[i] = std::move(keyed[i].second);
    _update_vbos = true;
}

void SceneRenderer::addLight(PointLight::Shared light)
{
    if (light && std::find(lights.cbegin(), lights.cend(), light) == lights.cend())
        lights.emplace_back(std::move(light));
}

void SceneRenderer::removeLight(PointLight::Shared const& light)
{
    std::erase(lights, light);
}

glm::vec2 SceneRenderer::getCurrentFocus() const
{
    std::chrono::duration<float> const elapsed = std::chrono::steady_clock::now() - _focus_start;
    if (focus_transition <= 0.f || elapsed.count() >= focus_transition)
        return glm::vec2(_focus_near, _focus_far);
    float const t = std::max(elapsed.count() / focus_transition, 0.f);
    float const near_dist = glm::mix(_focus_from.x, _focus_near, t);
    float far_dist;
    if (_focus_from.y == FLT_MAX || _focus_far == FLT_MAX) {
        // Lerps on 1 / far: from or to infinity without a jump at the end
        float const inv = glm::mix(1.f / std::max(_focus_from.y, 1e-3f),
            1.f / std::max(_focus_far, 1e-3f), t);
        far_dist = inv > 0.f ? std::min(1.f / inv, FLT_MAX) : FLT_MAX;
    }
    else
        far_dist = glm::mix(_focus_from.y, _focus_far, t);
    return glm::vec2(near_dist, std::max(far_dist, near_dist));
}

void SceneRenderer::_setFocus(float near_dist, float far_dist)
{
    // Lerp from the band shown, unless nothing was shown yet
    _focus_from = _rendered ? getCurrentFocus() : glm::vec2(near_dist, far_dist);
    _focus_start = std::chrono::steady_clock::now();
    _focus_near = near_dist;
    _focus_far = far_dist;
}

float SceneRenderer::getDialogBlur() const
{
    float const target = _dialog_blur_on ? 1.f : 0.f;
    std::chrono::duration<float> const elapsed = std::chrono::steady_clock::now() - _dialog_blur_start;
    if (focus_transition <= 0.f || elapsed.count() >= focus_transition)
        return target;
    return glm::mix(_dialog_blur_from, target, std::max(elapsed.count() / focus_transition, 0.f));
}

void SceneRenderer::_updateDialogBlur()
{
    bool const on = dialog_blur && (Dialog::anyVisible() || MapOverlay::isOpen());
    if (on == _dialog_blur_on)
        return;
    // Fades from the amount shown, unless nothing was shown yet
    _dialog_blur_from = _rendered ? getDialogBlur() : (on ? 1.f : 0.f);
    _dialog_blur_start = std::chrono::steady_clock::now();
    _dialog_blur_on = on;
}

void SceneRenderer::setFocus(float distance, float band_width)
{
    float const half_width = std::max(band_width, 0.f) / 2.f;
    float const near_dist = std::clamp(distance - half_width, 0.f, FLT_MAX);
    _setFocus(near_dist, std::clamp(distance + half_width, near_dist, FLT_MAX));
}

void SceneRenderer::moveFocus(float delta)
{
    setFocus(getFocusDistance() + delta, getFocusBandWidth());
}

void SceneRenderer::setFocusNear(float distance)
{
    float const near_dist = std::clamp(distance, 0.f, FLT_MAX);
    _setFocus(near_dist, std::max(_focus_far, near_dist));
}

void SceneRenderer::setFocusFar(float distance)
{
    float const far_dist = std::clamp(distance, 0.f, FLT_MAX);
    _setFocus(std::min(_focus_near, far_dist), far_dist);
}

void SceneRenderer::setNormalMap(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    SSS::GL::Texture::Shared normal_map)
{
    if (plane)
        _plane_lighting[plane.get()].normal_map = std::move(normal_map);
}

SSS::GL::Texture::Shared SceneRenderer::getNormalMap(
    std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? nullptr : it->second.normal_map;
}

void SceneRenderer::setLightingFactor(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    float factor)
{
    if (plane)
        _plane_lighting[plane.get()].factor = std::clamp(factor, 0.f, 1.f);
}

float SceneRenderer::getLightingFactor(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? 1.f : it->second.factor;
}

void SceneRenderer::setCastShadow(std::shared_ptr<SSS::GL::PlaneBase> const& plane, bool cast)
{
    if (plane)
        _plane_lighting[plane.get()].cast_shadow = cast;
}

bool SceneRenderer::getCastShadow(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? true : it->second.cast_shadow;
}

void SceneRenderer::setShadowTransmission(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    float transmission)
{
    if (plane)
        _plane_lighting[plane.get()].shadow_transmission = std::clamp(transmission, 0.f, 1.f);
}

float SceneRenderer::getShadowTransmission(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? 0.f : it->second.shadow_transmission;
}

void SceneRenderer::setEmissiveMap(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    SSS::GL::Texture::Shared emissive_map)
{
    if (plane)
        _plane_lighting[plane.get()].emissive_map = std::move(emissive_map);
}

SSS::GL::Texture::Shared SceneRenderer::getEmissiveMap(
    std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? nullptr : it->second.emissive_map;
}

void SceneRenderer::setEmissiveColor(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    glm::vec3 const& color)
{
    if (plane)
        _plane_lighting[plane.get()].emissive_color = color;
}

glm::vec3 SceneRenderer::getEmissiveColor(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? glm::vec3(1.f) : it->second.emissive_color;
}

void SceneRenderer::setEmissiveIntensity(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    float intensity)
{
    if (plane)
        _plane_lighting[plane.get()].emissive_intensity = std::max(intensity, 0.f);
}

float SceneRenderer::getEmissiveIntensity(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? 1.f : it->second.emissive_intensity;
}

int SceneRenderer::addGradient(SSS::Math::Gradient<glm::vec4> gradient)
{
    if (static_cast<int>(_gradients.size()) >= max_gradients)
        return -1;
    _gradients.push_back(std::move(gradient));
    _gradients_dirty = true;
    return static_cast<int>(_gradients.size()) - 1;
}

void SceneRenderer::setGradientStops(int index, SSS::Math::Gradient<glm::vec4> gradient)
{
    if (index < 0 || index >= static_cast<int>(_gradients.size()))
        return;
    _gradients[index] = std::move(gradient);
    _gradients_dirty = true;
}

void SceneRenderer::clearGradients()
{
    _gradients.clear();
    _gradients_dirty = true;
}

void SceneRenderer::setGradient(std::shared_ptr<SSS::GL::PlaneBase> const& plane, int index)
{
    if (plane)
        _plane_lighting[plane.get()].gradient = std::clamp(index, -1, max_gradients - 1);
}

int SceneRenderer::getGradient(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? -1 : it->second.gradient;
}

// One row per gradient, 256 samples each, unused rows transparent
void SceneRenderer::_updateGradientAtlas()
{
    if (!_gradients_dirty && _gradient_atlas)
        return;
    constexpr int size = max_gradients;
    std::vector<uint32_t> pixels(size * size, 0);
    for (size_t row = 0; row < _gradients.size(); ++row) {
        for (int x = 0; x < size; ++x) {
            glm::vec4 const color = glm::clamp(
                _gradients[row].evaluate(static_cast<float>(x) / (size - 1)), 0.f, 1.f);
            glm::uvec4 const c(glm::round(color * 255.f));
            // RGBA bytes, in memory order
            pixels[row * size + x] = c.r | (c.g << 8) | (c.b << 16) | (c.a << 24);
        }
    }
    if (!_gradient_atlas)
        _gradient_atlas = SSS::GL::Texture::create();
    _gradient_atlas->editRawPixels(pixels.data(), size, size);
    _gradients_dirty = false;
}

void SceneRenderer::setCausticsMap(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    SSS::GL::Texture::Shared caustics_map)
{
    if (!plane)
        return;
    if (caustics_map)
        caustics_map->setRepeat(true);
    _plane_lighting[plane.get()].caustics_map = std::move(caustics_map);
}

SSS::GL::Texture::Shared SceneRenderer::getCausticsMap(
    std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? nullptr : it->second.caustics_map;
}

void SceneRenderer::setCausticsColor(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    glm::vec3 const& color)
{
    if (plane)
        _plane_lighting[plane.get()].caustics_color = color;
}

glm::vec3 SceneRenderer::getCausticsColor(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? glm::vec3(1.f) : it->second.caustics_color;
}

void SceneRenderer::setCausticsIntensity(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    float intensity)
{
    if (plane)
        _plane_lighting[plane.get()].caustics_intensity = std::max(intensity, 0.f);
}

float SceneRenderer::getCausticsIntensity(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? 1.f : it->second.caustics_intensity;
}

void SceneRenderer::setCausticsTile(std::shared_ptr<SSS::GL::PlaneBase> const& plane, float tile)
{
    if (plane)
        _plane_lighting[plane.get()].caustics_tile = std::max(tile, 0.001f);
}

float SceneRenderer::getCausticsTile(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? 100.f : it->second.caustics_tile;
}

void SceneRenderer::setCausticsWaterline(std::shared_ptr<SSS::GL::PlaneBase> const& plane,
    float water_y, float fade)
{
    if (!plane)
        return;
    auto& lighting = _plane_lighting[plane.get()];
    lighting.caustics_water_y = water_y;
    lighting.caustics_fade = std::max(fade, 0.001f);
}

glm::vec2 SceneRenderer::getCausticsWaterline(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    return it == _plane_lighting.cend() ? glm::vec2(0.f, 100.f)
        : glm::vec2(it->second.caustics_water_y, it->second.caustics_fade);
}

namespace {
    // Sphere & rolling of the planes, shared by every renderer (see setSphere)
    struct PlaneRoll {
        // To tell a dead plane from a new one at the same address
        std::weak_ptr<SSS::GL::PlaneBase> plane;
        bool sphere{ false };
        glm::vec2 dir{ 0.f };
        float speed{ 0.f };
        glm::vec2 offset{ 0.f };
        float tilt{ 0.f };
        float curve{ 1.f };
        std::chrono::steady_clock::time_point last{ std::chrono::steady_clock::now() };

        // Offset advanced to now
        glm::vec2 advance()
        {
            auto const now = std::chrono::steady_clock::now();
            float const dt = std::min(std::chrono::duration<float>(now - last).count(), 0.25f);
            last = now;
            offset += dir * speed * dt;
            offset -= glm::floor(offset);
            return offset;
        }
    };
    std::unordered_map<SSS::GL::PlaneBase const*, PlaneRoll>& plane_rolls()
    {
        static std::unordered_map<SSS::GL::PlaneBase const*, PlaneRoll> map;
        return map;
    }
    // The plane's entry, nullptr if it has none (or a dead plane's)
    PlaneRoll* find_roll(SSS::GL::PlaneBase const* plane)
    {
        auto& map = plane_rolls();
        auto const it = map.find(plane);
        if (it == map.end())
            return nullptr;
        if (it->second.plane.lock().get() != plane) {
            map.erase(it);
            return nullptr;
        }
        return &it->second;
    }
    PlaneRoll& get_roll(std::shared_ptr<SSS::GL::PlaneBase> const& plane)
    {
        if (PlaneRoll* roll = find_roll(plane.get()))
            return *roll;
        PlaneRoll& roll = plane_rolls()[plane.get()];
        roll = PlaneRoll{};
        roll.plane = plane;
        return roll;
    }
}

void SceneRenderer::setSphere(std::shared_ptr<SSS::GL::PlaneBase> const& plane, bool sphere)
{
    if (plane)
        get_roll(plane).sphere = sphere;
}

bool SceneRenderer::getSphere(std::shared_ptr<SSS::GL::PlaneBase> const& plane)
{
    PlaneRoll const* roll = plane ? find_roll(plane.get()) : nullptr;
    return roll && roll->sphere;
}

void SceneRenderer::setRoll(std::shared_ptr<SSS::GL::PlaneBase> const& plane, glm::vec2 dir, float speed)
{
    if (!plane)
        return;
    PlaneRoll& roll = get_roll(plane);
    // Up to now at the previous motion, then the new one
    roll.advance();
    float const len = glm::length(dir);
    roll.dir = len > 1e-6f ? dir / len : glm::vec2(0.f);
    roll.speed = std::isfinite(speed) ? speed : 0.f;
}

glm::vec2 SceneRenderer::getRollOffset(std::shared_ptr<SSS::GL::PlaneBase> const& plane)
{
    PlaneRoll* roll = plane ? find_roll(plane.get()) : nullptr;
    return roll ? roll->advance() : glm::vec2(0.f);
}

void SceneRenderer::setRollTilt(std::shared_ptr<SSS::GL::PlaneBase> const& plane, float angle)
{
    if (plane)
        get_roll(plane).tilt = std::isfinite(angle) ? angle : 0.f;
}

void SceneRenderer::setSphereCurve(std::shared_ptr<SSS::GL::PlaneBase> const& plane, float curve)
{
    if (plane)
        get_roll(plane).curve = std::isfinite(curve) ? std::clamp(curve, 0.f, 1.f) : 1.f;
}

float SceneRenderer::getSphereCurve(std::shared_ptr<SSS::GL::PlaneBase> const& plane)
{
    PlaneRoll const* roll = plane ? find_roll(plane.get()) : nullptr;
    return roll ? roll->curve : 1.f;
}

void SceneRenderer::resetRoll(std::shared_ptr<SSS::GL::PlaneBase> const& plane)
{
    if (!plane)
        return;
    PlaneRoll& roll = get_roll(plane);
    roll.dir = glm::vec2(0.f);
    roll.speed = 0.f;
    roll.offset = glm::vec2(0.f);
    roll.last = std::chrono::steady_clock::now();
}

bool SceneRenderer::_isScrollTile(SSS::GL::PlaneBase const* plane) const
{
    for (auto const& layer : _scroll_layers) {
        for (auto const& tile : layer.planes) {
            if (tile.get() == plane)
                return true;
        }
    }
    return false;
}

void SceneRenderer::setBlurClamp(std::shared_ptr<SSS::GL::PlaneBase> const& plane, bool clamp)
{
    if (plane)
        _plane_lighting[plane.get()].blur_clamp = clamp;
}

bool SceneRenderer::getBlurClamp(std::shared_ptr<SSS::GL::PlaneBase> const& plane) const
{
    auto const it = _plane_lighting.find(plane.get());
    if (it != _plane_lighting.cend() && it->second.blur_clamp)
        return *it->second.blur_clamp;
    return _isScrollTile(plane.get());
}

static std::string read_file(std::filesystem::path const& path)
{
    std::ifstream ifs(path, std::ios::binary);
    return std::string(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
}

// Loads the shaders, and reloads them when their files are edited (checked
// twice per second). Shaders failing to compile are logged by SSS::GL and the
// previous ones are kept.
// SSS::GL::Shaders logs compile errors but swallows link errors: compiles &
// links again to return the driver's messages
std::string SceneRenderer::HotShaders::_diagnose(std::string const& vert, std::string const& frag)
{
    std::string out;
    GLuint const program = glCreateProgram();
    auto const compile = [&](GLenum type, std::string const& source, char const* label) {
        GLuint const id = glCreateShader(type);
        char const* c_str = source.c_str();
        glShaderSource(id, 1, &c_str, nullptr);
        glCompileShader(id);
        GLint ok = GL_FALSE, length = 0;
        glGetShaderiv(id, GL_COMPILE_STATUS, &ok);
        glGetShaderiv(id, GL_INFO_LOG_LENGTH, &length);
        if (!ok && length > 1) {
            std::string msg(static_cast<size_t>(length), '\0');
            glGetShaderInfoLog(id, length, nullptr, msg.data());
            out += std::string("\n") + label + " compile: " + msg.c_str();
        }
        glAttachShader(program, id);
        return id;
    };
    GLuint const v = compile(GL_VERTEX_SHADER, vert, "vertex");
    GLuint const f = compile(GL_FRAGMENT_SHADER, frag, "fragment");
    glLinkProgram(program);
    GLint ok = GL_FALSE, length = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &ok);
    glGetProgramiv(program, GL_INFO_LOG_LENGTH, &length);
    if (!ok && length > 1) {
        std::string msg(static_cast<size_t>(length), '\0');
        glGetProgramInfoLog(program, length, nullptr, msg.data());
        out += std::string("\nlink: ") + msg.c_str();
    }
    glDetachShader(program, v);
    glDetachShader(program, f);
    glDeleteShader(v);
    glDeleteShader(f);
    glDeleteProgram(program);
    return out.empty() ? "no message from the driver" : out;
}

namespace {
    // One program per pair of files, shared by every renderer: compiled once
    // (at launch, see SceneRenderer::warmUpShaders), not per renderer at its
    // first draw. Kept until the end (never freed: its GL objects go with the
    // context, not while the statics are destroyed).
    struct SharedProgram {
        SSS::GL::Shaders::Shared shaders;
        std::filesystem::file_time_type vert_time, frag_time;
    };
    std::map<std::string, SharedProgram>& sharedPrograms()
    {
        static auto* const programs = new std::map<std::string, SharedProgram>;
        return *programs;
    }
}

bool SceneRenderer::HotShaders::update()
{
    auto const now = std::chrono::steady_clock::now();
    if (now - last_check < std::chrono::milliseconds(500))
        return shaders != nullptr;
    last_check = now;

    std::filesystem::path const vert = shaders_folder + name + ".vert";
    std::filesystem::path const frag = shaders_folder + (frag_name.empty() ? name : frag_name) + ".frag";
    std::error_code ec_v, ec_f;
    auto const new_vert_time = std::filesystem::last_write_time(vert, ec_v);
    auto const new_frag_time = std::filesystem::last_write_time(frag, ec_f);
    // Missing files (or mid-save): keep the current state
    if (ec_v || ec_f)
        return shaders != nullptr;

    SharedProgram& program = sharedPrograms()[vert.string() + '|' + frag.string()];
    // Unchanged files: keep the current state (even a failed one)
    if (new_vert_time != program.vert_time || new_frag_time != program.frag_time) {
        program.vert_time = new_vert_time;
        program.frag_time = new_frag_time;

        auto new_shaders = SSS::GL::Shaders::create();
        new_shaders->loadFromStrings(read_file(vert), read_file(frag));
        // Failed programs stay at id 0, which has no uniform: the previous ones are kept
        if (new_shaders->getUniformLocation("u_VP") == -1) {
            LOG_ERR("SceneRenderer: " + name + " shaders failed to load: " + _diagnose(read_file(vert), read_file(frag)));
        }
        else {
            program.shaders = std::move(new_shaders);
        }
    }
    shaders = program.shaders;
    return shaders != nullptr;
}

// sRGB color to linear, times intensity
static glm::vec3 to_linear(glm::vec3 const& color, float intensity = 1.f)
{
    return glm::pow(glm::max(color, glm::vec3(0.f)), glm::vec3(2.2f)) * intensity;
}

SceneRenderer::~SceneRenderer()
{
    if (_ssbos[0] != 0)
        glDeleteBuffers(static_cast<GLsizei>(_ssbos.size()), _ssbos.data());
    if (_shadow_fbo != 0)
        glDeleteFramebuffers(1, &_shadow_fbo);
    if (_shadow_depth != 0)
        glDeleteTextures(1, &_shadow_depth);
    if (_shadow_color != 0)
        glDeleteTextures(1, &_shadow_color);
    if (_shadow_white != 0)
        glDeleteTextures(1, &_shadow_white);
    if (_shadow_depth_sampler != 0)
        glDeleteSamplers(1, &_shadow_depth_sampler);
    if (_halo_fbo != 0)
        glDeleteFramebuffers(1, &_halo_fbo);
    if (_halo_depth != 0)
        glDeleteTextures(1, &_halo_depth);
    if (_halo_color != 0)
        glDeleteTextures(1, &_halo_color);
    if (_halo_vao != 0)
        glDeleteVertexArrays(1, &_halo_vao);
}

bool SceneRenderer::_isDrawn(std::shared_ptr<SSS::GL::PlaneBase> const& plane)
{
    return !plane->isHidden() && plane->sdf_mode == SSS::GL::PlaneBase::SDFMode::None;
}

void SceneRenderer::_followPlanes()
{
    for (auto const& light : lights) {
        if (!light)
            continue;
        if (auto const plane = light->follow.lock())
            light->position = plane->getTranslation() + light->follow_offset;
    }
}

bool SceneRenderer::_computeShadowReceivers(std::vector<glm::vec3>& points,
    std::vector<uint32_t>& sizes, std::vector<glm::vec3>& normals) const
{
    points.clear();
    sizes.clear();
    normals.clear();
    glm::vec3 normal(0.f);
    if (!camera)
        return false;

    // The camera's view (enlarged by shadow_fit_margin) as 6 half-spaces:
    // dot(plane, (p, 1)) >= 0 inside, from the rows of its view projection
    glm::mat4 const vp = lensVP(*camera);
    auto const row = [&](int i) { return glm::vec4(vp[0][i], vp[1][i], vp[2][i], vp[3][i]); };
    float const xy = 1.f + std::max(shadow_fit_margin, 0.f);
    std::array<glm::vec4, 6> const clip_planes{
        xy * row(3) - row(0), xy * row(3) + row(0),
        xy * row(3) - row(1), xy * row(3) + row(1),
        row(3) + row(2), row(3) - row(2) };

    // Each lit polygon clipped by the view (Sutherland-Hodgman): what's
    // left is what the camera sees of it
    std::vector<glm::vec3> polygon, clipped;
    auto const add_polygon = [&]() {
        for (auto const& plane : clip_planes) {
            clipped.clear();
            for (size_t i = 0; i < polygon.size(); ++i) {
                glm::vec3 const& a = polygon[i];
                glm::vec3 const& b = polygon[(i + 1) % polygon.size()];
                float const da = glm::dot(plane, glm::vec4(a, 1.f));
                float const db = glm::dot(plane, glm::vec4(b, 1.f));
                if (da >= 0.f)
                    clipped.push_back(a);
                if ((da >= 0.f) != (db >= 0.f))
                    clipped.push_back(a + (b - a) * (da / (da - db)));
            }
            polygon.swap(clipped);
            if (polygon.empty())
                return;
        }
        points.insert(points.end(), polygon.cbegin(), polygon.cend());
        sizes.push_back(static_cast<uint32_t>(polygon.size()));
        normals.push_back(normal);
    };

    // Planes receiving light (PlaneRenderer's vertices: a unit quad)
    for (auto const& plane : _planes) {
        if (!_isDrawn(plane))
            continue;
        auto const it = _plane_lighting.find(plane.get());
        if (it != _plane_lighting.cend() && it->second.factor <= 0.f)
            continue;
        glm::mat4 const model = plane->getModelMat4();
        // Its facing, to skip it for lights behind it; none (always kept)
        // with a normal map, which can turn texels toward them
        normal = glm::vec3(0.f);
        if (it == _plane_lighting.cend() || !it->second.normal_map) {
            glm::vec3 const n = glm::transpose(glm::inverse(glm::mat3(model))) * glm::vec3(0.f, 0.f, 1.f);
            if (glm::length(n) > 1e-6f)
                normal = glm::normalize(n);
        }
        polygon.clear();
        for (glm::vec2 const c : { glm::vec2(-.5f, -.5f), glm::vec2(.5f, -.5f), glm::vec2(.5f, .5f), glm::vec2(-.5f, .5f) })
            polygon.push_back(glm::vec3(model * glm::vec4(c, 0.f, 1.f)));
        add_polygon();
    }
    // Meshes: the faces of their bounding box
    static constexpr std::array<std::array<int, 4>, 6> faces{ {
        { 0, 1, 3, 2 }, { 4, 5, 7, 6 }, { 0, 1, 5, 4 }, { 2, 3, 7, 6 }, { 0, 2, 6, 4 }, { 1, 3, 7, 5 } } };
    normal = glm::vec3(0.f);
    for (auto const& draw : _mesh_draws) {
        glm::mat4 const model = draw.mesh->getModelMat4();
        glm::vec3 const lo = draw.mesh->getBoundsMin();
        glm::vec3 const hi = draw.mesh->getBoundsMax();
        for (auto const& face : faces) {
            polygon.clear();
            for (int const i : face) {
                glm::vec3 const corner((i & 1) ? hi.x : lo.x, (i & 2) ? hi.y : lo.y, (i & 4) ? hi.z : lo.z);
                polygon.push_back(glm::vec3(model * glm::vec4(corner, 1.f)));
            }
            add_polygon();
        }
    }
    return !points.empty();
}

// Perspective view from the light, never wider than shadow_fov. When some of
// the visible receivers are in front of the light, the frustum is aimed at
// them and fitted to them: the shadow map's texels are spent on what's
// visible, and no visible shadow is cut by the frustum's edges. Otherwise,
// it's the whole cone toward shadow_direction.
glm::mat4 SceneRenderer::_shadowViewProjection(PointLight const& light,
    std::vector<glm::vec3> const& receivers, std::vector<uint32_t> const& sizes,
    std::vector<glm::vec3> const& normals, glm::vec4& frustum, float& edge_fade) const
{
    // Shadows fade out over this part of the shadow map's sides (in uv),
    // instead of stopping hard at the edge of the light's cone
    edge_fade = 0.15f;
    auto const look = [&](glm::vec3 dir) {
        if (glm::length(dir) < 1e-4f)
            dir = glm::vec3(0.f, 0.f, -1.f);
        dir = glm::normalize(dir);
        glm::vec3 const up = std::abs(dir.y) > 0.99f ? glm::vec3(0.f, 0.f, 1.f) : glm::vec3(0.f, 1.f, 0.f);
        return glm::lookAt(light.position, light.position + dir, up);
    };

    float const max_tan = std::tan(glm::radians(std::clamp(light.shadow_fov, 1.f, 170.f)) / 2.f);
    float z_near = std::max(1.f, light.radius * 0.001f);
    float z_far = light.radius;
    glm::vec2 tan_min(-max_tan), tan_max(max_tan);
    glm::mat4 view = look(light.shadow_direction);

    // Receivers the light can reach: not facing away from it (past the
    // terminator's wrap) at every point
    float const wrap = std::max(light.terminator_width, 0.f);
    std::vector<char> kept(sizes.size(), 0);
    {
        size_t first = 0;
        for (size_t k = 0; k < sizes.size(); ++k) {
            glm::vec3 const& n = normals[k];
            bool reached = n == glm::vec3(0.f);
            for (uint32_t i = 0; !reached && i < sizes[k]; ++i) {
                glm::vec3 const to_light = light.position - receivers[first + i];
                float const length = glm::length(to_light);
                reached = length < 1e-4f || glm::dot(n, to_light) / length > -wrap;
            }
            kept[k] = reached ? 1 : 0;
            first += sizes[k];
        }
    }

    if (std::find(kept.cbegin(), kept.cend(), 1) != kept.cend()) {
        // Aimed at the receivers (within its radius, if any): average
        // direction of their points
        glm::vec3 aim(0.f);
        for (bool const in_radius : { true, false }) {
            size_t first = 0;
            for (size_t k = 0; k < sizes.size(); ++k) {
                for (uint32_t i = 0; kept[k] && i < sizes[k]; ++i) {
                    glm::vec3 const d = receivers[first + i] - light.position;
                    float const length = glm::length(d);
                    if (length > 1e-4f && (!in_radius || length < light.radius))
                        aim += d / length;
                }
                first += sizes[k];
            }
            if (glm::length(aim) > 1e-4f)
                break;
        }
        glm::mat4 const aimed_view = look(aim);
        glm::vec2 fit_min(FLT_MAX), fit_max(-FLT_MAX);
        float depth_min = FLT_MAX, depth_max = 0.f;
        // Each receiver polygon clipped by the near plane: a polygon partly
        // behind the light (one beside it) widens the frustum up to
        // shadow_fov on that side
        auto const add = [&](glm::vec3 const& p) {
            float const depth = -p.z;
            glm::vec2 const t = glm::vec2(p) / depth;
            fit_min = glm::min(fit_min, t);
            fit_max = glm::max(fit_max, t);
            depth_min = std::min(depth_min, depth);
            depth_max = std::max(depth_max, depth);
        };
        bool fits = false;
        if (glm::length(aim) > 1e-4f) {
            size_t first = 0;
            for (size_t k = 0; k < sizes.size(); ++k) {
                uint32_t const size = sizes[k];
                for (uint32_t i = 0; kept[k] && i < size; ++i) {
                    glm::vec3 const a(aimed_view * glm::vec4(receivers[first + i], 1.f));
                    glm::vec3 const b(aimed_view * glm::vec4(receivers[first + (i + 1) % size], 1.f));
                    float const da = -a.z - z_near;
                    float const db = -b.z - z_near;
                    if (da >= 0.f) {
                        add(a);
                        fits = true;
                    }
                    if ((da >= 0.f) != (db >= 0.f)) {
                        glm::vec3 p = a + (b - a) * (da / (da - db));
                        p.z = -z_near;
                        add(p);
                    }
                }
                first += size;
            }
        }
        if (fits) {
            view = aimed_view;
            tan_min = glm::max(fit_min, glm::vec2(-max_tan));
            tan_max = glm::min(fit_max, glm::vec2(max_tan));
            // The whole view is covered: no shadow is cut by the edges,
            // unless shadow_fov narrowed the frustum
            if (glm::all(glm::greaterThan(fit_min, glm::vec2(-max_tan)))
                && glm::all(glm::lessThan(fit_max, glm::vec2(max_tan))))
                edge_fade = 0.f;
            // Tighter depth range: better depth precision
            z_near = std::max(z_near, depth_min * 0.5f);
            z_far = std::min(z_far, depth_max * 1.05f);
        }
    }
    bool const degenerate = tan_max.x <= tan_min.x || tan_max.y <= tan_min.y || z_far <= z_near;
    // DEBUG (pottery ceiling): logs each change of the shadow frustum's mode
    {
        static std::unordered_map<PointLight const*, int> modes;
        int const mode = degenerate ? 2 : (view == look(light.shadow_direction) ? 1 : 0);
        auto const [it, inserted] = modes.try_emplace(&light, -1);
        if (it->second != mode) {
            it->second = mode;
            char buffer[512];
            std::snprintf(buffer, sizeof(buffer),
                "SHADOW DEBUG: mode %s, light (%.1f, %.1f, %.1f), receiver points %d, tan x [%.3f, %.3f] y [%.3f, %.3f], z [%.1f, %.1f], fade %.2f",
                mode == 0 ? "fitted" : mode == 1 ? "CONE (fit failed)" : "DEGENERATE",
                light.position.x, light.position.y, light.position.z, static_cast<int>(receivers.size()),
                tan_min.x, tan_max.x, tan_min.y, tan_max.y, z_near, z_far, edge_fade);
            LOG_MSG(std::string(buffer));
        }
    }
    if (degenerate) {
        frustum = glm::vec4(1.f, 2.f, 0.f, 0.f);
        return glm::perspective(glm::radians(1.f), 1.f, 1.f, 2.f) * view;
    }
    // A world width w at depth d spans w / (d * (tan_max - tan_min)) in uv
    glm::vec2 const light_uv = std::max(light.size, 0.f) / (tan_max - tan_min);
    frustum = glm::vec4(z_near, z_far, light_uv);
    return glm::frustum(tan_min.x * z_near, tan_max.x * z_near,
        tan_min.y * z_near, tan_max.y * z_near, z_near, z_far) * view;
}

// Lights are culled per screen tile (tile_size pixels): each light's bounding
// sphere is projected on screen, and its index is added to every tile its
// rectangle overlaps. Fragments only evaluate the lights of their tile.
// The first max_shadow_lights shadow casting lights get a shadow map layer.
void SceneRenderer::_cullLights(glm::ivec4 const& viewport)
{
    _tiles_x = std::max(1, (viewport.z + tile_size - 1) / tile_size);
    int const tiles_y = std::max(1, (viewport.w + tile_size - 1) / tile_size);
    _tile_lights.resize(static_cast<size_t>(_tiles_x) * tiles_y);
    for (auto& tile : _tile_lights)
        tile.clear();
    _gpu_lights.clear();

    glm::mat4 const view = camera ? camera->getView() : glm::mat4(1);
    glm::mat4 const proj = camera ? lensProjection(*camera) : glm::mat4(1);
    float const z_near = camera ? camera->getZNear() : 0.f;
    int shadow_layers = 0;
    if (shadows)
        _computeShadowReceivers(_receiver_points, _receiver_sizes, _receiver_normals);
    else {
        _receiver_points.clear();
        _receiver_sizes.clear();
        _receiver_normals.clear();
    }

    for (auto const& light : lights) {
        if (!light || !light->enabled || light->radius <= 0.f)
            continue;

        // Screen rectangle of the light, in NDC (full screen without camera)
        glm::vec2 ndc_min(-1.f), ndc_max(1.f);
        if (camera) {
            glm::vec3 const c(view * glm::vec4(light->position, 1.f));
            float const r = light->radius;
            // The camera looks down -z: visible points have z < -z_near
            if (c.z - r >= -z_near)
                continue;
            // Else the sphere crosses the near plane: full screen
            if (c.z + r < -z_near) {
                ndc_min = glm::vec2(FLT_MAX);
                ndc_max = glm::vec2(-FLT_MAX);
                for (int i = 0; i < 8; ++i) {
                    glm::vec3 const corner = c + r * glm::vec3(
                        (i & 1) ? 1.f : -1.f, (i & 2) ? 1.f : -1.f, (i & 4) ? 1.f : -1.f);
                    glm::vec4 const clip = proj * glm::vec4(corner, 1.f);
                    glm::vec2 const ndc = glm::vec2(clip) / clip.w;
                    ndc_min = glm::min(ndc_min, ndc);
                    ndc_max = glm::max(ndc_max, ndc);
                }
                if (ndc_max.x < -1.f || ndc_max.y < -1.f || ndc_min.x > 1.f || ndc_min.y > 1.f)
                    continue;
                ndc_min = glm::clamp(ndc_min, -1.f, 1.f);
                ndc_max = glm::clamp(ndc_max, -1.f, 1.f);
            }
        }

        GPULight gpu_light{
            glm::vec4(light->position, light->radius),
            glm::vec4(to_linear(light->color, light->intensity), light->falloff),
            glm::vec4(to_linear(light->terminator_color, light->intensity),
                std::max(light->terminator_width, 0.f)),
            glm::vec4(to_linear(light->shadow_color, light->intensity), 0.f),
            glm::mat4(1.f),
            glm::vec4(-1.f, 0.f, 0.f, 0.f),
            glm::vec4(0.f)
        };
        if (shadows && light->cast_shadows && shadow_layers < max_shadow_lights) {
            gpu_light.shadow_vp = _shadowViewProjection(*light, _receiver_points, _receiver_sizes, _receiver_normals,
                gpu_light.shadow_frustum, gpu_light.shadow.w);
            gpu_light.shadow_params = glm::vec4(static_cast<float>(shadow_layers++),
                std::max(light->shadow_bias, 0.f), std::max(light->shadow_softness, 0.f),
                std::max(light->shadow_ambient, 0.f));
        }
        auto const index = static_cast<uint32_t>(_gpu_lights.size());
        _gpu_lights.push_back(gpu_light);

        // NDC to tiles (origin at the bottom left, as gl_FragCoord)
        auto const to_tile = [](float ndc, int size, int tiles) {
            int const tile = static_cast<int>((ndc * 0.5f + 0.5f) * size) / tile_size;
            return std::clamp(tile, 0, tiles - 1);
        };
        int const x0 = to_tile(ndc_min.x, viewport.z, _tiles_x);
        int const x1 = to_tile(ndc_max.x, viewport.z, _tiles_x);
        int const y0 = to_tile(ndc_min.y, viewport.w, tiles_y);
        int const y1 = to_tile(ndc_max.y, viewport.w, tiles_y);
        for (int y = y0; y <= y1; ++y) {
            for (int x = x0; x <= x1; ++x)
                _tile_lights[static_cast<size_t>(y) * _tiles_x + x].push_back(index);
        }
    }

    // Flatten: each tile is a range (offset, count) of _light_indices
    _tile_ranges.resize(_tile_lights.size());
    _light_indices.clear();
    for (size_t i = 0; i < _tile_lights.size(); ++i) {
        _tile_ranges[i] = glm::uvec2(_light_indices.size(), _tile_lights[i].size());
        _light_indices.insert(_light_indices.end(), _tile_lights[i].cbegin(), _tile_lights[i].cend());
    }
}

// Groups the drawn planes (in VBO order) into instanced draws. Planes sharing
// a texture share its texture unit: a new draw only starts when a plane needs
// more units than available, so many planes with few textures = one draw.
void SceneRenderer::_buildBatches()
{
    using SSS::GL::Texture;

    uint32_t const max_units = std::max(2u,
        SSS::GL::Window::maxGLSLTextureUnits() - reserved_texture_units);
    _gpu_instances.clear();
    _translucent_casters = false;
    _batches.clear();
    _batches.emplace_back();
    std::unordered_set<SSS::GL::PlaneBase const*> scroll_tiles;
    for (auto const& layer : _scroll_layers) {
        for (auto const& tile : layer.planes)
            scroll_tiles.insert(tile.get());
    }

    auto const is_missing = [](Batch const& batch, Texture const* texture) {
        return texture && std::find(batch.textures.cbegin(), batch.textures.cend(), texture)
            == batch.textures.cend();
    };
    auto const unit_of = [](Batch& batch, Texture* texture) {
        auto const it = std::find(batch.textures.cbegin(), batch.textures.cend(), texture);
        if (it != batch.textures.cend())
            return static_cast<GLint>(it - batch.textures.cbegin());
        batch.textures.push_back(texture);
        return static_cast<GLint>(batch.textures.size() - 1);
    };

    for (auto const& plane : _planes) {
        if (!_isDrawn(plane))
            continue;
        GPUInstance instance{};
        instance.texture_unit = -1;
        instance.normal_unit = -1;
        instance.emissive_unit = -1;
        instance.caustics_unit = -1;
        instance.gradient = -1;
        instance.lighting = 1.f;
        instance.cast_shadow = 1;
        std::optional<bool> blur_clamp;

        // Only once loaded
        auto const loaded = [](Texture::Shared const& texture) -> Texture* {
            int w = 0, h = 0;
            if (texture)
                texture->getCurrentDimensions(w, h);
            return w != 0 && h != 0 ? texture.get() : nullptr;
        };
        Texture* normal_map = nullptr;
        Texture* emissive_map = nullptr;
        Texture* caustics_map = nullptr;
        auto const it = _plane_lighting.find(plane.get());
        if (it != _plane_lighting.cend()) {
            instance.lighting = it->second.factor;
            instance.cast_shadow = it->second.cast_shadow ? 1 : 0;
            instance.shadow_transmission = it->second.shadow_transmission;
            _translucent_casters = _translucent_casters
                || (it->second.cast_shadow && it->second.shadow_transmission > 0.f);
            normal_map = loaded(it->second.normal_map);
            emissive_map = loaded(it->second.emissive_map);
            instance.emissive = glm::vec4(to_linear(it->second.emissive_color,
                it->second.emissive_intensity), 0.f);
            blur_clamp = it->second.blur_clamp;
            if (it->second.gradient < static_cast<int>(_gradients.size()))
                instance.gradient = it->second.gradient;
            caustics_map = loaded(it->second.caustics_map);
            if (caustics_map) {
                instance.caustics = glm::vec4(to_linear(it->second.caustics_color,
                    it->second.caustics_intensity), 0.f);
                // Square tiles of caustics_tile world units, whatever the
                // plane's size or mirroring: its world size along x & y
                glm::mat4 const& model = plane->getModelMat4();
                glm::vec2 const size(glm::length(glm::vec3(model[0])), glm::length(glm::vec3(model[1])));
                instance.caustics_params = glm::vec4(
                    size / it->second.caustics_tile,
                    it->second.caustics_water_y, it->second.caustics_fade);
            }
        }
        instance.blur_clamp = blur_clamp.value_or(scroll_tiles.contains(plane.get())) ? 1 : 0;
        if (PlaneRoll* roll = find_roll(plane.get()); roll && roll->sphere)
            // z: 1 + the curve (> 0.5: a sphere, see lit_plane.frag)
            instance.roll = glm::vec4(roll->advance(), 1.f + roll->curve, roll->tilt);

        // Planes without texture keep their instance (discarded by the shaders)
        if (auto const texture = plane->getTexture()) {
            Batch* batch = &_batches.back();
            // Distinct textures missing from the batch (maps can be shared)
            std::array<Texture*, 4> const used{ texture.get(), normal_map, emissive_map, caustics_map };
            size_t needed = 0;
            for (size_t i = 0; i < used.size(); ++i) {
                if (is_missing(*batch, used[i])
                    && std::find(used.cbegin(), used.cbegin() + i, used[i]) == used.cbegin() + i)
                    ++needed;
            }
            if (batch->textures.size() + needed > max_units) {
                _batches.push_back({ static_cast<uint32_t>(_gpu_instances.size()), 0, {} });
                batch = &_batches.back();
            }
            instance.texture_unit = unit_of(*batch, texture.get());
            if (normal_map)
                instance.normal_unit = unit_of(*batch, normal_map);
            if (emissive_map)
                instance.emissive_unit = unit_of(*batch, emissive_map);
            if (caustics_map)
                instance.caustics_unit = unit_of(*batch, caustics_map);
            instance.uv_mode = static_cast<GLint>(texture->getUVMode());
            instance.grayscale = texture->getGrayscale() ? 1 : 0;
            instance.uv_offset = texture->getUVOffset();
        }
        _gpu_instances.push_back(instance);
        ++_batches.back().count;
    }

    // Meshes: their own draws, after the planes' instances. Front texture on
    // unit 0, back texture on unit 1 (the front one without back texture).
    _mesh_draws.clear();
    for (auto const& mesh : _meshes) {
        if (mesh->hidden)
            continue;
        mesh->update();
        Texture* const front = [&]() -> Texture* {
            int w = 0, h = 0;
            if (mesh->front)
                mesh->front->getCurrentDimensions(w, h);
            return w != 0 && h != 0 ? mesh->front.get() : nullptr;
        }();
        Texture* back = front;
        if (mesh->back) {
            int w = 0, h = 0;
            mesh->back->getCurrentDimensions(w, h);
            back = w != 0 && h != 0 ? mesh->back.get() : nullptr;
        }
        auto const face_instance = [&](Texture* texture, GLint unit) {
            GPUInstance instance{};
            instance.texture_unit = texture ? unit : -1;
            instance.normal_unit = -1;
            instance.emissive_unit = -1;
            instance.caustics_unit = -1;
            instance.gradient = -1;
            instance.lighting = 1.f;
            instance.cast_shadow = mesh->cast_shadow ? 1 : 0;
            instance.blur_clamp = 1;
            if (texture) {
                instance.uv_mode = static_cast<GLint>(texture->getUVMode());
                instance.grayscale = texture->getGrayscale() ? 1 : 0;
                instance.uv_offset = texture->getUVOffset();
            }
            _gpu_instances.push_back(instance);
            return static_cast<GLint>(_gpu_instances.size() - 1);
        };
        MeshDraw draw{ mesh.get(), -1, -1 };
        draw.front_instance = face_instance(front, 0);
        draw.back_instance = face_instance(back, back == front ? 0 : 1);
        // Front layers on units 2 to 4, once loaded
        for (size_t i = 0; i < mesh->layers.size(); ++i) {
            int w = 0, h = 0;
            if (mesh->layers[i])
                mesh->layers[i]->getCurrentDimensions(w, h);
            if (w != 0 && h != 0)
                _gpu_instances[draw.front_instance].layer_units[i] = static_cast<GLint>(2 + i);
        }
        // Shade on unit 8 & mask on unit 9, once loaded
        if (mesh->shade) {
            int w = 0, h = 0;
            mesh->shade->getCurrentDimensions(w, h);
            if (w != 0 && h != 0)
                _gpu_instances[draw.front_instance].shade_unit = 8;
        }
        if (mesh->mask) {
            int w = 0, h = 0;
            mesh->mask->getCurrentDimensions(w, h);
            if (w != 0 && h != 0)
                _gpu_instances[draw.front_instance].mask_unit = 9;
        }
        // Their overlays on units 5 to 7, once baked, on a rect
        for (size_t i = 0; i < mesh->overlays.size(); ++i) {
            glm::vec4 const rect = mesh->overlay_rects[i];
            int w = 0, h = 0;
            if (mesh->overlays[i] && rect.z > rect.x && rect.w > rect.y)
                mesh->overlays[i]->getCurrentDimensions(w, h);
            if (w == 0 || h == 0)
                continue;
            _gpu_instances[draw.front_instance].overlay_units[i] = static_cast<GLint>(5 + i);
            _gpu_instances[draw.front_instance].overlay_rects[i] = rect;
        }
        _mesh_draws.push_back(draw);
    }
}

void SceneRenderer::_drawMeshes(SSS::GL::Shaders& shader, bool shadow) const
{
    if (_mesh_draws.empty())
        return;
    GLint const loc_model = shader.getUniformLocation("u_Model");
    GLint const loc_base_instance = shader.getUniformLocation("u_BaseInstance");
    GLint const loc_back = shader.getUniformLocation("u_Back");
    GLint const loc_pinch = shader.getUniformLocation("u_Pinch");
    GLboolean const cull = glIsEnabled(GL_CULL_FACE);
    GLint cull_mode = GL_BACK;
    glGetIntegerv(GL_CULL_FACE_MODE, &cull_mode);

    for (auto const& draw : _mesh_draws) {
        FoldingMap& mesh = *draw.mesh;
        glm::mat4 const model = mesh.getModelMat4();
        glUniformMatrix4fv(loc_model, 1, GL_FALSE, &model[0][0]);
        glUniform4fv(loc_pinch, 1, &mesh.pinch.x);
        if (mesh.front) {
            glActiveTexture(GL_TEXTURE0);
            mesh.front->bind();
        }
        if (mesh.back) {
            glActiveTexture(GL_TEXTURE1);
            mesh.back->bind();
        }
        if (!shadow) {
            if (mesh.shade) {
                glActiveTexture(GL_TEXTURE8);
                mesh.shade->bind();
            }
            if (mesh.mask) {
                glActiveTexture(GL_TEXTURE9);
                mesh.mask->bind();
            }
            for (size_t i = 0; i < mesh.layers.size(); ++i) {
                if (!mesh.layers[i])
                    continue;
                glActiveTexture(GL_TEXTURE2 + static_cast<GLenum>(i));
                mesh.layers[i]->bind();
            }
            for (size_t i = 0; i < mesh.overlays.size(); ++i) {
                if (!mesh.overlays[i])
                    continue;
                glActiveTexture(GL_TEXTURE5 + static_cast<GLenum>(i));
                mesh.overlays[i]->bind();
            }
        }
        if (shadow) {
            glDisable(GL_CULL_FACE);
            glUniform1i(loc_base_instance, draw.front_instance);
            mesh.draw();
            continue;
        }
        glEnable(GL_CULL_FACE);
        glCullFace(GL_BACK);
        glUniform1i(loc_back, 0);
        glUniform1i(loc_base_instance, draw.front_instance);
        mesh.draw();
        glCullFace(GL_FRONT);
        glUniform1i(loc_back, 1);
        glUniform1i(loc_base_instance, draw.back_instance);
        mesh.draw();
    }

    if (cull)
        glEnable(GL_CULL_FACE);
    else
        glDisable(GL_CULL_FACE);
    glCullFace(static_cast<GLenum>(cull_mode));
}

static void upload_ssbo(GLuint ssbo, GLuint binding, GLsizeiptr size, void const* data)
{
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, ssbo);
    // Orphan the previous storage; never empty, as 0-sized buffers can't be bound
    glBufferData(GL_SHADER_STORAGE_BUFFER, std::max<GLsizeiptr>(size, 16), nullptr, GL_DYNAMIC_DRAW);
    if (size > 0)
        glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, size, data);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, binding, ssbo);
}

template <typename T>
static void upload_ssbo(GLuint ssbo, GLuint binding, std::vector<T> const& vec)
{
    upload_ssbo(ssbo, binding, static_cast<GLsizeiptr>(vec.size() * sizeof(T)), vec.data());
}

// Same instance VBOs as PlaneRenderer::render(), in _buildBatches() order.
// The VAO must be bound.
void SceneRenderer::_updateVBOs()
{
    using SSS::GL::PlaneBase;

    auto const edit_vbo = [&](auto get_member, SSS::GL::Basic::VBO& vbo) {
        using T = std::decay_t<decltype(((*_planes.front()).*get_member)())>;
        std::vector<T> vec;
        vec.reserve(_planes.size());
        for (auto const& plane : _planes) {
            if (_isDrawn(plane))
                vec.push_back(((*plane).*get_member)());
        }
        vbo.edit(vec, GL_DYNAMIC_DRAW);
        vbo.needs_edit = false;
    };
    if (!_planes.empty()) {
        if (_update_vbos || _model_vbo.needs_edit)
            edit_vbo(&PlaneBase::getModelMat4, _model_vbo);
        if (_update_vbos || _alpha_vbo.needs_edit)
            edit_vbo(&PlaneBase::getAlpha, _alpha_vbo);
        if (_update_vbos || _tex_offset_vbo.needs_edit)
            edit_vbo(&PlaneBase::getTexOffset, _tex_offset_vbo);
    }
    _update_vbos = false;
}

void SceneRenderer::_setTextureUnits(SSS::GL::Shaders& shader)
{
    static std::vector<GLint> unit_ids;
    GLint const units = static_cast<GLint>(
        SSS::GL::Window::maxGLSLTextureUnits() - reserved_texture_units);
    while (static_cast<GLint>(unit_ids.size()) < units)
        unit_ids.push_back(static_cast<GLint>(unit_ids.size()));
    glUniform1iv(shader.getUniformLocation("u_Textures"), units, unit_ids.data());
}

void SceneRenderer::_drawBatches(SSS::GL::Shaders& shader) const
{
    GLint const loc_base_instance = shader.getUniformLocation("u_BaseInstance");
    for (auto const& batch : _batches) {
        if (batch.count == 0)
            continue;
        for (size_t unit = 0; unit < batch.textures.size(); ++unit) {
            glActiveTexture(GL_TEXTURE0 + static_cast<GLenum>(unit));
            batch.textures[unit]->bind();
        }
        glUniform1i(loc_base_instance, static_cast<GLint>(batch.first));
        glDrawElementsInstancedBaseInstance(GL_TRIANGLES, 6, GL_UNSIGNED_INT, nullptr,
            batch.count, batch.first);
    }
}

static void set_shadow_map_params(bool depth_compare)
{
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    if (depth_compare) {
        // Compared by sampler2DArrayShadow, bilinear: 2x2 PCF per sample
        glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE);
        glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL);
    }
}

// 24-bit BMP, rows bottom-up (as read from GL)
static void write_bmp(std::string const& path, int w, int h, std::vector<uint8_t> const& rgb)
{
    int const row = (w * 3 + 3) & ~3;
    uint32_t const data_size = static_cast<uint32_t>(row * h);
    uint8_t header[54]{};
    auto const put32 = [&](int at, uint32_t v) { for (int i = 0; i < 4; ++i) header[at + i] = static_cast<uint8_t>(v >> (8 * i)); };
    header[0] = 'B';
    header[1] = 'M';
    put32(2, 54 + data_size);
    put32(10, 54);
    put32(14, 40);
    put32(18, static_cast<uint32_t>(w));
    put32(22, static_cast<uint32_t>(h));
    header[26] = 1;
    header[28] = 24;
    put32(34, data_size);
    std::ofstream file(path, std::ios::binary);
    file.write(reinterpret_cast<char const*>(header), sizeof(header));
    std::vector<uint8_t> line(static_cast<size_t>(row), 0);
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            size_t const i = (static_cast<size_t>(y) * w + x) * 3;
            line[x * 3 + 0] = rgb[i + 2];
            line[x * 3 + 1] = rgb[i + 1];
            line[x * 3 + 2] = rgb[i + 0];
        }
        file.write(reinterpret_cast<char const*>(line.data()), row);
    }
}

void SceneRenderer::dumpShadowMaps(std::string const& prefix)
{
    if (_shadow_fbo == 0 || _shadow_size <= 0) {
        LOG_MSG("SHADOW DEBUG: no shadow map to dump");
        return;
    }
    int const size = _shadow_size;
    // Downsampled to at most 1024 pixels, keeping each block's nearest depth
    int const step = std::max(1, size / 1024);
    int const out = size / step;
    std::vector<float> texels(static_cast<size_t>(size) * size * 4);

    for (auto const& light : _gpu_lights) {
        auto const layer = static_cast<GLint>(light.shadow_params.x);
        if (layer < 0)
            continue;
        glm::mat4 const& vp = light.shadow_vp;
        LOG_MSG(std::format("SHADOW DEBUG: dump layer {}: light ({:.1f}, {:.1f}, {:.1f}) radius {:.0f}, "
            "z [{:.2f}, {:.1f}], light uv ({:.4f}, {:.4f}), edge fade {:.2f}, bias {:.2f}, softness {:.2f}",
            layer, light.position_radius.x, light.position_radius.y, light.position_radius.z, light.position_radius.w,
            light.shadow_frustum.x, light.shadow_frustum.y, light.shadow_frustum.z, light.shadow_frustum.w,
            light.shadow.w, light.shadow_params.y, light.shadow_params.z));
        // Where the visible receivers land in the map
        glm::vec3 uv_min(FLT_MAX), uv_max(-FLT_MAX);
        int behind = 0;
        for (auto const& p : _receiver_points) {
            glm::vec4 const clip = vp * glm::vec4(p, 1.f);
            if (clip.w <= 0.f) {
                ++behind;
                continue;
            }
            glm::vec3 const uvz = glm::vec3(clip) / clip.w * 0.5f + 0.5f;
            uv_min = glm::min(uv_min, uvz);
            uv_max = glm::max(uv_max, uvz);
        }
        LOG_MSG(std::format("SHADOW DEBUG: {} receiver points ({} polygons), {} behind the light, "
            "uv x [{:.3f}, {:.3f}] y [{:.3f}, {:.3f}] depth [{:.6f}, {:.6f}]",
            _receiver_points.size(), _receiver_sizes.size(), behind,
            uv_min.x, uv_max.x, uv_min.y, uv_max.y, uv_min.z, uv_max.z));

        // Opaque depth: white = nothing, casters dark (stretched over their range)
        glPixelStorei(GL_PACK_ALIGNMENT, 4);
        glGetTextureSubImage(_shadow_depth, 0, 0, 0, layer, size, size, 1, GL_DEPTH_COMPONENT, GL_FLOAT,
            static_cast<GLsizei>(texels.size() * sizeof(float)), texels.data());
        float d_min = 1.f, d_max = 0.f;
        size_t written = 0;
        for (int i = 0; i < size * size; ++i) {
            if (texels[i] < 1.f) {
                d_min = std::min(d_min, texels[i]);
                d_max = std::max(d_max, texels[i]);
                ++written;
            }
        }
        LOG_MSG(std::format("SHADOW DEBUG: depth layer: {} of {} texels written ({:.1f}%), depth [{:.6f}, {:.6f}]",
            written, size * size, 100.0 * written / (static_cast<double>(size) * size), d_min, d_max));
        std::vector<uint8_t> rgb(static_cast<size_t>(out) * out * 3);
        for (int y = 0; y < out; ++y) {
            for (int x = 0; x < out; ++x) {
                float d = 1.f;
                for (int by = 0; by < step; ++by)
                    for (int bx = 0; bx < step; ++bx)
                        d = std::min(d, texels[static_cast<size_t>(y * step + by) * size + x * step + bx]);
                uint8_t const v = d >= 1.f ? 255 : static_cast<uint8_t>(
                    220.f * (d_max > d_min ? (d - d_min) / (d_max - d_min) : 0.f));
                size_t const i = (static_cast<size_t>(y) * out + x) * 3;
                rgb[i] = rgb[i + 1] = rgb[i + 2] = v;
            }
        }
        std::string const name = prefix + "_layer" + std::to_string(layer);
        write_bmp(name + "_depth.bmp", out, out, rgb);

        // Translucent casters: transmittance (rgb), and their distance (alpha)
        if (_translucent_casters && layer < _shadow_color_layers) {
            glGetTextureSubImage(_shadow_color, 0, 0, 0, layer, size, size, 1, GL_RGBA, GL_FLOAT,
                static_cast<GLsizei>(texels.size() * sizeof(float)), texels.data());
            std::vector<uint8_t> dist(rgb.size());
            for (int y = 0; y < out; ++y) {
                for (int x = 0; x < out; ++x) {
                    float const* t = &texels[(static_cast<size_t>(y * step) * size + x * step) * 4];
                    size_t const i = (static_cast<size_t>(y) * out + x) * 3;
                    for (int c = 0; c < 3; ++c)
                        rgb[i + c] = static_cast<uint8_t>(std::clamp(t[c], 0.f, 1.f) * 255.f);
                    dist[i] = dist[i + 1] = dist[i + 2] = static_cast<uint8_t>(std::clamp(t[3], 0.f, 1.f) * 255.f);
                }
            }
            write_bmp(name + "_transmittance.bmp", out, out, rgb);
            write_bmp(name + "_translucent_distance.bmp", out, out, dist);
        }
        LOG_MSG("SHADOW DEBUG: written " + name + "_*.bmp (in the working directory)");
    }
    if (GLenum const error = glGetError(); error != GL_NO_ERROR)
        LOG_MSG(std::format("SHADOW DEBUG: GL error 0x{:X} while dumping", error));
}

// Layers are only (re)allocated when more are needed or the size changed,
// and the transmittance only when there are translucent casters.
void SceneRenderer::_allocateShadowMaps(int layers)
{
    if (_shadow_fbo == 0) {
        glGenFramebuffers(1, &_shadow_fbo);
        glGenTextures(1, &_shadow_depth);
        glGenTextures(1, &_shadow_color);
        // Receivers' transmittance without translucent casters: no tint
        glGenTextures(1, &_shadow_white);
        glBindTexture(GL_TEXTURE_2D_ARRAY, _shadow_white);
        static constexpr GLfloat white[4] = { 1.f, 1.f, 1.f, 1.f };
        glTexImage3D(GL_TEXTURE_2D_ARRAY, 0, GL_RGBA16F, 1, 1, 1, 0, GL_RGBA, GL_FLOAT, white);
        set_shadow_map_params(false);
        // Same depth layers, read as depths instead of compared
        glGenSamplers(1, &_shadow_depth_sampler);
        glSamplerParameteri(_shadow_depth_sampler, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glSamplerParameteri(_shadow_depth_sampler, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glSamplerParameteri(_shadow_depth_sampler, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glSamplerParameteri(_shadow_depth_sampler, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glSamplerParameteri(_shadow_depth_sampler, GL_TEXTURE_COMPARE_MODE, GL_NONE);
    }

    int const size =std::clamp(shadow_map_size, 64, 8192);
    if (size != _shadow_size) {
        _shadow_size = size;
        _shadow_layers = 0;
        _shadow_color_layers = 0;
    }
    if (layers > _shadow_layers) {
        _shadow_layers = layers;
        glBindTexture(GL_TEXTURE_2D_ARRAY, _shadow_depth);
        glTexImage3D(GL_TEXTURE_2D_ARRAY, 0, GL_DEPTH_COMPONENT24, size, size, layers,
            0, GL_DEPTH_COMPONENT, GL_FLOAT, nullptr);
        set_shadow_map_params(true);
    }
    if (_translucent_casters && layers > _shadow_color_layers) {
        _shadow_color_layers = layers;
        glBindTexture(GL_TEXTURE_2D_ARRAY, _shadow_color);
        glTexImage3D(GL_TEXTURE_2D_ARRAY, 0, GL_RGBA16F, size, size, layers,
            0, GL_RGBA, GL_HALF_FLOAT, nullptr);
        set_shadow_map_params(false);
    }
    glBindTexture(GL_TEXTURE_2D_ARRAY, 0);
}

// Per shadow casting light, every casting plane is drawn from the light:
// 0. opaque texels write the depth layer,
// 1. only with translucent casters: their texels in front of the opaque ones
//    multiply the transmittance layer, and keep the nearest distance in its
//    alpha (GL_MIN).
// The VAO must be bound, the SSBOs uploaded and the batches built.
void SceneRenderer::_renderShadowMaps()
{
    int layers = 0;
    for (auto const& light : _gpu_lights)
        layers += light.shadow_params.x >= 0.f ? 1 : 0;
    if (layers == 0 || !_shadow_shaders.update())
        return;
    _allocateShadowMaps(layers);

    // Saved state, restored below
    GLint prev_fbo = 0;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &prev_fbo);
    glm::ivec4 prev_viewport;
    glGetIntegerv(GL_VIEWPORT, &prev_viewport.x);

    // Meshes' opaque depth, with their own vertex shader
    SSS::GL::Shaders* const mesh_shader = !_mesh_draws.empty() && _shadow_mesh_shaders.update()
        ? _shadow_mesh_shaders.shaders.get() : nullptr;
    if (mesh_shader) {
        mesh_shader->use();
        _setTextureUnits(*mesh_shader);
        glUniform1i(mesh_shader->getUniformLocation("u_Pass"), 0);
    }

    auto& shader = *_shadow_shaders.shaders;
    shader.use();
    _setTextureUnits(shader);
    GLint const loc_vp = shader.getUniformLocation("u_VP");
    GLint const loc_pass = shader.getUniformLocation("u_Pass");
    GLint const loc_light = shader.getUniformLocation("u_LightPosRadius");

    // DEBUG (pottery ceiling): GL state the pass inherits, logged when it
    // changes, then set as the pass needs it (depth writes need the test)
    GLboolean const prev_depth_test = glIsEnabled(GL_DEPTH_TEST);
    GLboolean const prev_cull = glIsEnabled(GL_CULL_FACE);
    GLboolean const prev_scissor = glIsEnabled(GL_SCISSOR_TEST);
    GLint depth_func = GL_LESS;
    glGetIntegerv(GL_DEPTH_FUNC, &depth_func);
    {
        GLboolean depth_mask = GL_FALSE;
        glGetBooleanv(GL_DEPTH_WRITEMASK, &depth_mask);
        std::string const state = std::format("depth test {}, depth func 0x{:X}, depth mask {}, cull {}, scissor {}",
            prev_depth_test != 0, depth_func, depth_mask != 0, prev_cull != 0, prev_scissor != 0);
        static std::string last_state;
        if (state != last_state) {
            last_state = state;
            LOG_MSG("SHADOW DEBUG: shadow pass GL state: " + state);
        }
    }
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LESS);
    glDisable(GL_CULL_FACE);
    glDisable(GL_SCISSOR_TEST);

    glBindFramebuffer(GL_FRAMEBUFFER, _shadow_fbo);
    glViewport(0, 0, _shadow_size, _shadow_size);
    if (!_translucent_casters) {
        glFramebufferTexture(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, 0, 0);
        glDrawBuffer(GL_NONE);
    }
    else
        glDrawBuffer(GL_COLOR_ATTACHMENT0);
    static constexpr GLfloat white[4] = { 1.f, 1.f, 1.f, 1.f };
    static constexpr GLfloat far_depth = 1.f;

    for (auto const& light : _gpu_lights) {
        auto const layer = static_cast<GLint>(light.shadow_params.x);
        if (layer < 0)
            continue;
        glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, _shadow_depth, 0, layer);
        glUniformMatrix4fv(loc_vp, 1, GL_FALSE, &light.shadow_vp[0][0]);
        glUniform4fv(loc_light, 1, &light.position_radius.x);

        // Opaque depth (the clear obeys the depth mask)
        glDepthMask(GL_TRUE);
        glClearBufferfv(GL_DEPTH, 0, &far_depth);
        glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE);
        glDisable(GL_BLEND);
        glUniform1i(loc_pass, 0);
        _drawBatches(shader);
        if (mesh_shader) {
            mesh_shader->use();
            glUniformMatrix4fv(mesh_shader->getUniformLocation("u_VP"), 1, GL_FALSE, &light.shadow_vp[0][0]);
            glUniform4fv(mesh_shader->getUniformLocation("u_LightPosRadius"), 1, &light.position_radius.x);
            _drawMeshes(*mesh_shader, true);
            shader.use();
            _vao.bind();
        }
        if (!_translucent_casters)
            continue;

        // Translucent transmittance, behind nothing opaque
        glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, _shadow_color, 0, layer);
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        glClearBufferfv(GL_COLOR, 0, white);
        glDepthMask(GL_FALSE);
        glEnable(GL_BLEND);
        glBlendEquationSeparate(GL_FUNC_ADD, GL_MIN);
        glBlendFuncSeparate(GL_ZERO, GL_SRC_COLOR, GL_ONE, GL_ONE);
        glUniform1i(loc_pass, 1);
        _drawBatches(shader);
    }

    // Window's default state (see SSS::GL::Window), and what was changed
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    glDepthMask(GL_TRUE);
    glDepthFunc(static_cast<GLenum>(depth_func));
    if (!prev_depth_test)
        glDisable(GL_DEPTH_TEST);
    if (prev_cull)
        glEnable(GL_CULL_FACE);
    if (prev_scissor)
        glEnable(GL_SCISSOR_TEST);
    glEnable(GL_BLEND);
    glBlendEquation(GL_FUNC_ADD);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(prev_fbo));
    glViewport(prev_viewport.x, prev_viewport.y, prev_viewport.z, prev_viewport.w);
}

// The occlusion map of a halo is a perspective view from the camera's eye
// (perspective: its position; orthographic: the light's spot on the camera's
// plane) toward the light, whose square frame holds the cone tangent to the
// light's disc. Its far plane stops at the disc: planes at the light (e.g. a
// particle the light follows) don't hide it.
void SceneRenderer::_prepareHalos()
{
    _halos.clear();
    _occluded_halos = 0;
    if (!camera)
        return;
    glm::mat4 const view = camera->getView();
    glm::mat4 const inv_view = glm::inverse(view);
    bool const perspective = camera->getProjectionType() == SSS::GL::Camera::Projection::Perspective;
    float const z_near = std::max(camera->getZNear(), 1e-3f);
    glm::vec3 const cam_up = glm::normalize(glm::vec3(inv_view[1]));
    glm::vec3 const cam_back = glm::normalize(glm::vec3(inv_view[2]));

    for (auto const& light : lights) {
        if (_halos.size() >= static_cast<size_t>(max_halos))
            break;
        if (!light || !light->enabled || !light->halo || light->halo_size <= 0.f
            || light->intensity * light->halo_intensity <= 0.f)
            continue;
        // The camera looks down -z
        glm::vec3 const c(view * glm::vec4(light->position, 1.f));
        if (c.z >= (perspective ? -z_near : -1e-3f))
            continue;
        // In the scene: hidden texel by texel by the depth test, no map
        if (!light->halo_on_top) {
            _halos.push_back({ light.get(), glm::mat4(1.f), glm::vec4(light->position, 0.f), -1 });
            continue;
        }
        glm::vec3 const eye = perspective ? glm::vec3(inv_view[3])
            : glm::vec3(inv_view * glm::vec4(c.x, c.y, 0.f, 1.f));
        glm::vec3 const to_light = light->position - eye;
        float const dist = glm::length(to_light);
        if (dist <= 1e-3f)
            continue;
        float const radius = std::min(light->size > 0.f ? light->size : light->halo_size / 20.f, dist * 0.5f);
        float const z_far = dist - radius;
        float const near_plane = std::clamp(perspective ? z_near : z_far * 1e-3f, z_far * 1e-4f, z_far * 0.5f);
        glm::vec3 const up = std::abs(glm::dot(to_light / dist, cam_up)) < 0.99f ? cam_up : cam_back;
        glm::mat4 const occlusion_view = glm::lookAt(eye, light->position, up);
        glm::mat4 const occlusion_proj = glm::perspective(2.f * std::asin(radius / dist), 1.f, near_plane, z_far);
        _halos.push_back({ light.get(), occlusion_proj * occlusion_view, glm::vec4(light->position, dist),
            _occluded_halos++ });
    }
}

// Same passes as _renderShadowMaps, from the camera toward each halo light,
// every plane casting: 0. opaque depth, 1. translucent transmittance (always:
// the map is tiny). The VAO must be bound, the SSBOs uploaded and the batches
// built.
void SceneRenderer::_renderHaloOcclusion()
{
    if (_occluded_halos == 0 || !_shadow_shaders.update())
        return;
    int const layers = _occluded_halos;
    int const size = halo_occlusion_size;
    if (_halo_fbo == 0) {
        glGenFramebuffers(1, &_halo_fbo);
        glGenTextures(1, &_halo_depth);
        glGenTextures(1, &_halo_color);
    }
    if (layers > _halo_layers) {
        _halo_layers = layers;
        auto const set_params = []() {
            glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
            glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
            glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        };
        glBindTexture(GL_TEXTURE_2D_ARRAY, _halo_depth);
        glTexImage3D(GL_TEXTURE_2D_ARRAY, 0, GL_DEPTH_COMPONENT24, size, size, layers,
            0, GL_DEPTH_COMPONENT, GL_FLOAT, nullptr);
        set_params();
        glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_COMPARE_MODE, GL_NONE);
        glBindTexture(GL_TEXTURE_2D_ARRAY, _halo_color);
        glTexImage3D(GL_TEXTURE_2D_ARRAY, 0, GL_RGBA16F, size, size, layers,
            0, GL_RGBA, GL_HALF_FLOAT, nullptr);
        set_params();
        glBindTexture(GL_TEXTURE_2D_ARRAY, 0);
    }

    // Saved state, restored below
    GLint prev_fbo = 0;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &prev_fbo);
    glm::ivec4 prev_viewport;
    glGetIntegerv(GL_VIEWPORT, &prev_viewport.x);
    GLboolean const prev_depth_test = glIsEnabled(GL_DEPTH_TEST);
    GLboolean const prev_cull = glIsEnabled(GL_CULL_FACE);
    GLboolean const prev_scissor = glIsEnabled(GL_SCISSOR_TEST);
    GLint depth_func = GL_LESS;
    glGetIntegerv(GL_DEPTH_FUNC, &depth_func);

    // The programs are shared: u_AllCasters is set back to 0 below
    SSS::GL::Shaders* const mesh_shader = !_mesh_draws.empty() && _shadow_mesh_shaders.update()
        ? _shadow_mesh_shaders.shaders.get() : nullptr;
    if (mesh_shader) {
        mesh_shader->use();
        _setTextureUnits(*mesh_shader);
        glUniform1i(mesh_shader->getUniformLocation("u_Pass"), 0);
        glUniform1i(mesh_shader->getUniformLocation("u_AllCasters"), 1);
    }
    auto& shader = *_shadow_shaders.shaders;
    shader.use();
    _setTextureUnits(shader);
    GLint const loc_vp = shader.getUniformLocation("u_VP");
    GLint const loc_pass = shader.getUniformLocation("u_Pass");
    GLint const loc_light = shader.getUniformLocation("u_LightPosRadius");
    GLint const loc_all = shader.getUniformLocation("u_AllCasters");
    glUniform1i(loc_all, 1);

    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LESS);
    glDisable(GL_CULL_FACE);
    glDisable(GL_SCISSOR_TEST);
    glBindFramebuffer(GL_FRAMEBUFFER, _halo_fbo);
    glViewport(0, 0, size, size);
    glDrawBuffer(GL_COLOR_ATTACHMENT0);
    static constexpr GLfloat white[4] = { 1.f, 1.f, 1.f, 1.f };
    static constexpr GLfloat far_depth = 1.f;

    for (Halo const& halo : _halos) {
        GLint const layer = halo.layer;
        if (layer < 0)
            continue;
        glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, _halo_depth, 0, layer);
        glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, _halo_color, 0, layer);
        glUniformMatrix4fv(loc_vp, 1, GL_FALSE, &halo.occlusion_vp[0][0]);
        glUniform4fv(loc_light, 1, &halo.light_pos_dist.x);

        // Opaque depth
        glDepthMask(GL_TRUE);
        glClearBufferfv(GL_DEPTH, 0, &far_depth);
        glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE);
        glDisable(GL_BLEND);
        glUniform1i(loc_pass, 0);
        _drawBatches(shader);
        if (mesh_shader) {
            mesh_shader->use();
            glUniformMatrix4fv(mesh_shader->getUniformLocation("u_VP"), 1, GL_FALSE, &halo.occlusion_vp[0][0]);
            glUniform4fv(mesh_shader->getUniformLocation("u_LightPosRadius"), 1, &halo.light_pos_dist.x);
            _drawMeshes(*mesh_shader, true);
            shader.use();
            _vao.bind();
        }

        // Translucent transmittance, behind nothing opaque
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        glClearBufferfv(GL_COLOR, 0, white);
        glDepthMask(GL_FALSE);
        glEnable(GL_BLEND);
        glBlendEquationSeparate(GL_FUNC_ADD, GL_MIN);
        glBlendFuncSeparate(GL_ZERO, GL_SRC_COLOR, GL_ONE, GL_ONE);
        glUniform1i(loc_pass, 1);
        _drawBatches(shader);
    }

    glUniform1i(loc_all, 0);
    if (mesh_shader) {
        mesh_shader->use();
        glUniform1i(mesh_shader->getUniformLocation("u_AllCasters"), 0);
        shader.use();
    }
    // Window's default state (see SSS::GL::Window), and what was changed
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    glDepthMask(GL_TRUE);
    glDepthFunc(static_cast<GLenum>(depth_func));
    if (!prev_depth_test)
        glDisable(GL_DEPTH_TEST);
    if (prev_cull)
        glEnable(GL_CULL_FACE);
    if (prev_scissor)
        glEnable(GL_SCISSOR_TEST);
    glEnable(GL_BLEND);
    glBlendEquation(GL_FUNC_ADD);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(prev_fbo));
    glViewport(prev_viewport.x, prev_viewport.y, prev_viewport.z, prev_viewport.w);
}

void SceneRenderer::_drawHalos(GLint shadow_unit, bool on_top)
{
    bool any = false;
    for (Halo const& halo : _halos)
        any = any || halo.light->halo_on_top == on_top;
    if (!any || !camera || (on_top && _halo_layers == 0) || !_halo_shaders.update())
        return;
    if (_halo_vao == 0)
        glGenVertexArrays(1, &_halo_vao);

    auto& shader = *_halo_shaders.shaders;
    shader.use();
    glm::mat4 const vp = lensVP(*camera);
    glm::mat4 const inv_view = glm::inverse(camera->getView());
    glm::vec3 const right = glm::normalize(glm::vec3(inv_view[0]));
    glm::vec3 const up = glm::normalize(glm::vec3(inv_view[1]));
    glUniformMatrix4fv(shader.getUniformLocation("u_VP"), 1, GL_FALSE, &vp[0][0]);
    glUniform3fv(shader.getUniformLocation("u_CamRight"), 1, &right.x);
    glUniform3fv(shader.getUniformLocation("u_CamUp"), 1, &up.x);
    glUniform1i(shader.getUniformLocation("u_OnTop"), on_top ? 1 : 0);
    glUniform1i(shader.getUniformLocation("u_Texture"), 0);
    if (on_top) {
        glUniform1i(shader.getUniformLocation("u_OcclusionDepth"), shadow_unit);
        glUniform1i(shader.getUniformLocation("u_OcclusionColor"), shadow_unit + 1);
        glActiveTexture(GL_TEXTURE0 + shadow_unit);
        glBindTexture(GL_TEXTURE_2D_ARRAY, _halo_depth);
        glActiveTexture(GL_TEXTURE0 + shadow_unit + 1);
        glBindTexture(GL_TEXTURE_2D_ARRAY, _halo_color);
    }
    else {
        // Not read, but kept on array textures sampled without comparison:
        // the shadow maps stay bound for the translucent pass
        glUniform1i(shader.getUniformLocation("u_OcclusionDepth"), shadow_unit + 2);
        glUniform1i(shader.getUniformLocation("u_OcclusionColor"), shadow_unit + 1);
    }
    GLint const loc_light = shader.getUniformLocation("u_LightPosSize");
    GLint const loc_layer = shader.getUniformLocation("u_OcclusionLayer");
    GLint const loc_color = shader.getUniformLocation("u_Color");
    GLint const loc_core = shader.getUniformLocation("u_Core");
    GLint const loc_use_texture = shader.getUniformLocation("u_UseTexture");

    // Added, behind what's opaque (in the scene) or over everything (on top)
    GLboolean const prev_depth_test = glIsEnabled(GL_DEPTH_TEST);
    if (on_top)
        glDisable(GL_DEPTH_TEST);
    else {
        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LESS);
    }
    glDepthMask(GL_FALSE);
    glEnable(GL_BLEND);
    glBlendEquation(GL_FUNC_ADD);
    glBlendFunc(GL_ONE, GL_ONE);
    glBindVertexArray(_halo_vao);

    for (Halo const& halo : _halos) {
        PointLight const& light = *halo.light;
        if (light.halo_on_top != on_top)
            continue;
        glm::vec4 const pos_size(light.position, light.halo_size);
        glm::vec3 const color = glm::max(light.color * light.halo_color, glm::vec3(0.f))
            * (light.intensity * light.halo_intensity);
        glUniform4fv(loc_light, 1, &pos_size.x);
        glUniform1i(loc_layer, halo.layer);
        glUniform3fv(loc_color, 1, &color.x);
        glUniform1f(loc_core, std::clamp(light.halo_core, 0.f, 1.f));
        glUniform1i(loc_use_texture, light.halo_texture ? 1 : 0);
        if (light.halo_texture) {
            glActiveTexture(GL_TEXTURE0);
            light.halo_texture->bind();
        }
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    }

    // Window's default state (see SSS::GL::Window)
    glBindVertexArray(0);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glDepthMask(GL_TRUE);
    if (prev_depth_test)
        glEnable(GL_DEPTH_TEST);
    else
        glDisable(GL_DEPTH_TEST);
}

// Same VAO & instance VBOs as PlaneRenderer::render(), with the lit shader.
// Per-instance data, lights and light tiles are in SSBOs (bindings 1 to 4,
// see lit_plane.frag). SDF planes are not supported.
void SceneRenderer::_renderLit(SSS::GL::Shaders& shader)
{
    if (_ssbos[0] == 0)
        glGenBuffers(static_cast<GLsizei>(_ssbos.size()), _ssbos.data());

    glm::ivec4 viewport;
    glGetIntegerv(GL_VIEWPORT, &viewport.x);
    _updateGradientAtlas();
    // Before the lights: the meshes' bounds fit the shadow maps
    _buildBatches();
    _cullLights(viewport);
    _prepareHalos();
    upload_ssbo(_ssbos[0], 1, _gpu_instances);
    upload_ssbo(_ssbos[1], 2, _gpu_lights);
    upload_ssbo(_ssbos[2], 3, _tile_ranges);
    upload_ssbo(_ssbos[3], 4, _light_indices);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, 0);

    _vao.bind();
    _updateVBOs();
    _renderShadowMaps();
    _renderHaloOcclusion();

    glm::mat4 const vp = camera ? lensVP(*camera) : glm::mat4(1);
    glm::vec3 const ambient_lin = to_linear(ambient);
    // Distance along the view axis = -(view * p).z: the view's third row, negated
    glm::mat4 const view = camera ? camera->getView() : glm::mat4(1);
    glm::vec4 const view_depth = -glm::vec4(view[0][2], view[1][2], view[2][2], view[3][2]);
    // Off: everything sharp, but for the dialog blur
    float const dialog_blur_amount = getDialogBlur();
    glm::vec2 const current_focus = depth_of_field ? getCurrentFocus() : glm::vec2(0.f, FLT_MAX);
    glm::vec4 const focus(current_focus.x, current_focus.y,
        depth_of_field || dialog_blur_amount > 0.f ? std::max(focus_blur, 0.f) : 0.f,
        std::max(focus_max_blur, 0.f));
    glm::mat4 const proj = camera ? lensProjection(*camera) : glm::mat4(1);
    // Shadow maps on the first reserved units, gradient atlas on the last one
    GLint const shadow_unit = static_cast<GLint>(
        SSS::GL::Window::maxGLSLTextureUnits() - reserved_texture_units);
    float const time = std::chrono::duration<float>(
        std::chrono::steady_clock::now() - _start_time).count();

    // Same uniforms for the planes' and the meshes' shaders (lit_plane.frag)
    auto const set_uniforms = [&](SSS::GL::Shaders& s) {
        s.use();
        glUniformMatrix4fv(s.getUniformLocation("u_VP"), 1, GL_FALSE, &vp[0][0]);
        glUniform1i(s.getUniformLocation("u_NormalYDown"), normal_map_y_down ? 1 : 0);
        glUniform3fv(s.getUniformLocation("u_Ambient"), 1, &ambient_lin.x);
        glUniform4i(s.getUniformLocation("u_TileInfo"), viewport.x, viewport.y, _tiles_x, tile_size);
        glUniform4fv(s.getUniformLocation("u_ViewDepth"), 1, &view_depth.x);
        glUniform4fv(s.getUniformLocation("u_Focus"), 1, &focus.x);
        glUniform1f(s.getUniformLocation("u_FullBlur"), dialog_blur_amount);
        // World size of a pixel: x, times the distance if y = 1 (perspective)
        glUniform2f(s.getUniformLocation("u_PixelSize"),
            2.f / (proj[1][1] * static_cast<float>(std::max(viewport.w, 1))), proj[3][3] == 0.f ? 1.f : 0.f);
        _setTextureUnits(s);
        glUniform1i(s.getUniformLocation("u_ShadowDepth"), shadow_unit);
        glUniform1i(s.getUniformLocation("u_ShadowColor"), shadow_unit + 1);
        glUniform1i(s.getUniformLocation("u_ShadowDepthRaw"), shadow_unit + 2);
        glUniform1i(s.getUniformLocation("u_Gradients"), shadow_unit + 3);
        glUniform1f(s.getUniformLocation("u_Time"), time);
        glUniform1f(s.getUniformLocation("u_CausticsSpeed"), caustics_speed);
        glUniform1f(s.getUniformLocation("u_OpaqueCutoff"), std::clamp(opaque_cutoff, 0.005f, 1.f));
        glUniform1i(s.getUniformLocation("u_Pass"), 0);
    };

    glActiveTexture(GL_TEXTURE0 + shadow_unit);
    glBindTexture(GL_TEXTURE_2D_ARRAY, _shadow_depth);
    glActiveTexture(GL_TEXTURE0 + shadow_unit + 1);
    glBindTexture(GL_TEXTURE_2D_ARRAY, _translucent_casters ? _shadow_color : _shadow_white);
    glActiveTexture(GL_TEXTURE0 + shadow_unit + 2);
    glBindTexture(GL_TEXTURE_2D_ARRAY, _shadow_depth);
    glBindSampler(shadow_unit + 2, _shadow_depth_sampler);
    glActiveTexture(GL_TEXTURE0 + shadow_unit + 3);
    _gradient_atlas->bind();

    if (clear_depth_buffer)
        glClear(GL_DEPTH_BUFFER_BIT);
    set_uniforms(shader);
    GLint const loc_pass = shader.getUniformLocation("u_Pass");
    // Opaque texels, in any order: depth alone hides what's behind them
    glDisable(GL_BLEND);
    _drawBatches(shader);
    // Opaque meshes, then back to the planes
    if (!_mesh_draws.empty() && _lit_mesh_shaders.update()) {
        set_uniforms(*_lit_mesh_shaders.shaders);
        _drawMeshes(*_lit_mesh_shaders.shaders, false);
        shader.use();
        _vao.bind();
    }
    // Custom geometry (e.g. grass), depth tested & written like the opaque texels
    if (!_drawables.empty()) {
        for (auto const& drawable : _drawables)
            drawable->drawScene(vp, view, viewport);
        glDisable(GL_BLEND);
        glDepthMask(GL_TRUE);
        glActiveTexture(GL_TEXTURE0);
        shader.use();
        _vao.bind();
    }
    // Halos in the scene: behind the opaque texels, under the translucent ones
    _drawHalos(shadow_unit, false);
    shader.use();
    _vao.bind();
    // Translucent ones, back to front, blended over the opaque ones
    glEnable(GL_BLEND);
    glDepthMask(GL_FALSE);
    glUniform1i(loc_pass, 1);
    _drawBatches(shader);
    // Meshes' partial coverage (see the masks in lit_plane.frag), blended
    if (!_mesh_draws.empty() && _lit_mesh_shaders.update()) {
        SSS::GL::Shaders& mesh_shader = *_lit_mesh_shaders.shaders;
        mesh_shader.use();
        set_uniforms(mesh_shader);
        glUniform1i(mesh_shader.getUniformLocation("u_Pass"), 1);
        _drawMeshes(mesh_shader, false);
        glUniform1i(mesh_shader.getUniformLocation("u_Pass"), 0);
    }
    // Window's default state (see SSS::GL::Window)
    glDepthMask(GL_TRUE);
    glBindSampler(shadow_unit + 2, 0);
    _vao.unbind();
    // Glares over the finished scene
    _drawHalos(shadow_unit, true);
    glActiveTexture(GL_TEXTURE0);
}

void SceneRenderer::render()
{
    if (!isActive())
        return;
    _updateDialogBlur();
    _rendered = true;
    for (auto& layer : _scroll_layers) {
        if (!layer.is_setup)
            _setupLayer(layer);
    }
    _moveLayers();
    _followPlanes();
    _sortPlanes();
    if (lighting && _lit_shaders.update())
        _renderLit(*_lit_shaders.shaders);
    else
        SSS::GL::PlaneRenderer::render();
}

void SceneRenderer::warmUpShaders()
{
    _lit_shaders.update();
    _shadow_shaders.update();
    _lit_mesh_shaders.update();
    _shadow_mesh_shaders.update();
    _halo_shaders.update();
}

void SceneRenderer::pause()
{
    _play = false;
}

void SceneRenderer::toggle()
{
    if (_play)
        pause();
    else
        play();
}

void SceneRenderer::play()
{
    _play = true;
    _last_update = std::chrono::steady_clock::now();
}
