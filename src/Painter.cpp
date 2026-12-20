#include "Painter.hpp"
#include "SceneRenderer.hpp"
#include "CameraLens.hpp"
#include "GLStateGuard.hpp"

#include <glm/gtc/constants.hpp>
#include <glm/gtc/matrix_transform.hpp>

#include <algorithm>
#include <numeric>

namespace {

// Brush variants: 4 (see BrushPoint::brush_index), odd ones mirrored
constexpr uint32_t brush_variants = 4;
// The brush image is 100 x 139 pixels: its width relative to its height
constexpr float brush_aspect = 100.f / 139.f;

void bindTexture(GLuint unit, SSS::GL::Texture::Shared const& texture)
{
    glActiveTexture(GL_TEXTURE0 + unit);
    glBindTexture(GL_TEXTURE_2D_ARRAY, texture->getBasicTextureID());
}

void clearColor(GLuint attachment)
{
    GLfloat const zero[4]{ 0.f, 0.f, 0.f, 0.f };
    glClearBufferfv(GL_COLOR, static_cast<GLint>(attachment), zero);
}

} // namespace

Painter::Painter(SSS::GL::Texture::Shared target, SSS::GL::Texture::Shared brush, int size,
    glm::vec3 color, float lifetime, float floor)
    : _target(std::move(target))
    , _brush(std::move(brush))
    , _size(size)
    , _color(color)
    , _lifetime(std::max(lifetime, 0.01f))
    , _floor(std::clamp(floor, 0.f, 1.f))
{
    _ink = SSS::GL::Texture::createRenderTarget(size, size);
    _reveal = SSS::GL::Texture::createRenderTarget(size, size);
    _shown = SSS::GL::Texture::createRenderTarget(size, size);
    _baked = SSS::GL::Texture::createRenderTarget(size, size);

    std::string const folder = SceneRenderer::shaders_folder;
    _stamp_shader = SSS::GL::Shaders::create(folder + "painter_stamp.vert", folder + "painter_stamp.frag");
    _compose_shader = SSS::GL::Shaders::create(folder + "painter_fullscreen.vert", folder + "painter_compose.frag");

    glGenFramebuffers(1, &_ink_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _ink_fbo);
    glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, _ink->getBasicTextureID(), 0, 0);
    glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT1, _reveal->getBasicTextureID(), 0, 0);
    GLenum const draw_buffers[]{ GL_COLOR_ATTACHMENT0, GL_COLOR_ATTACHMENT1 };
    glDrawBuffers(2, draw_buffers);

    glGenFramebuffers(1, &_compose_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _compose_fbo);
    glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, _shown->getBasicTextureID(), 0, 0);
    GLenum const compose_buffers[]{ GL_COLOR_ATTACHMENT0 };
    glDrawBuffers(1, compose_buffers);

    // Baking: the stamp shader's ink output only (its reveal output already
    // went to the reveal when the points were live)
    glGenFramebuffers(1, &_baked_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _baked_fbo);
    glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, _baked->getBasicTextureID(), 0, 0);
    GLenum const baked_buffers[]{ GL_COLOR_ATTACHMENT0, GL_NONE };
    glDrawBuffers(2, baked_buffers);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);

    glGenBuffers(1, &_ssbo);
    glGenVertexArrays(1, &_vao);

    reset();
}

Painter::~Painter()
{
    glDeleteFramebuffers(1, &_ink_fbo);
    glDeleteFramebuffers(1, &_compose_fbo);
    glDeleteFramebuffers(1, &_baked_fbo);
    glDeleteBuffers(1, &_ssbo);
    glDeleteVertexArrays(1, &_vao);
}

Painter::Shared Painter::create(SSS::GL::Texture::Shared target, SSS::GL::Texture::Shared brush, int size,
    glm::vec3 color, float lifetime, float floor)
{
    return Shared(new Painter(std::move(target), std::move(brush), size, color, lifetime, floor));
}

void Painter::setSurface(glm::vec3 translation, glm::vec3 scaling) noexcept
{
    _surface_translation = translation;
    _surface_scaling = glm::vec2(scaling);
}

void Painter::setSurfaceRotation(glm::vec3 angles) noexcept
{
    // Same as SSS::GL::ModelBase::rotate
    glm::mat4 rotation(1.f);
    rotation = glm::rotate(rotation, glm::radians(angles.x), glm::vec3(1.f, 0.f, 0.f));
    rotation = glm::rotate(rotation, glm::radians(angles.y), glm::vec3(0.f, 1.f, 0.f));
    rotation = glm::rotate(rotation, glm::radians(angles.z), glm::vec3(0.f, 0.f, 1.f));
    _surface_rotation = glm::mat3(rotation);
}

uint32_t Painter::_nextRandom()
{
    // xorshift32
    _rng ^= _rng << 13;
    _rng ^= _rng >> 17;
    _rng ^= _rng << 5;
    return _rng;
}

float Painter::_nextFloat()
{
    return static_cast<float>(_nextRandom() >> 8) / 16777216.f;
}

void Painter::pushPoint(glm::vec2 uv, glm::vec2 dir)
{
    float const len = glm::length(dir);
    dir = len > 1e-6f ? dir / len : glm::vec2(1.f, 0.f);

    // Jitter: the value varies a bit, and the hue shifts slightly
    float const value = 1.f + (_nextFloat() - 0.5f) * 0.2f;
    float const hue = (_nextFloat() - 0.5f) * 0.1f;
    glm::vec3 const c = glm::clamp(_color * value + glm::vec3(hue, -hue * 0.5f, hue * 0.25f), 0.f, 1.f);

    BrushPoint p{};
    p.uv = uv;
    p.dir = dir;
    p.color = glm::vec4(c, glm::clamp(_stamp_strength, 0.f, 1.f));
    p.brush_index = _nextRandom() % brush_variants;
    // (bit 4: an erasing stamp, see painter_stamp.vert)
    if (_stamp_erase)
        p.brush_index |= 16u;
    p.scale = std::max(_stamp_scale, 0.f);
    p.age = 0.f;
    p.seed = _nextFloat();
    _points.push_back(p);
    _born.push_back(_time);
    // Beyond max_points, the oldest are baked at the next update
}

void Painter::pushSegment(glm::vec2 a, glm::vec2 b)
{
    glm::vec2 const delta = b - a;
    float const len = glm::length(delta);
    if (len < 1e-6f)
        return;
    glm::vec2 const dir = delta / len;
    int const steps = std::max(1, static_cast<int>(std::ceil(len / std::max(_spacing, 1e-4f))));
    for (int i = 1; i <= steps; ++i) {
        float const t = static_cast<float>(i) / static_cast<float>(steps);
        pushPoint(a + delta * t, dir);
    }
}

void Painter::stroke(SSS::GL::Camera::Shared const& camera, int cursor_x, int cursor_y, int window_w, int window_h, bool down)
{
    if (!down || !camera || window_w <= 0 || window_h <= 0) {
        lift();
        return;
    }

    // Cursor ray (world space), from the near to the far plane
    CursorRay const ray = cursorRay(*camera, glm::vec2(cursor_x, cursor_y), glm::ivec2(window_w, window_h));
    glm::vec3 const origin = ray.origin;
    glm::vec3 const direction = ray.direction;

    // Hit on the surface's plane: its local axes are the rotation's columns
    glm::vec3 const normal = _surface_rotation[2];
    float const facing = glm::dot(direction, normal);
    if (std::abs(facing) < 1e-6f) {
        lift();
        return;
    }
    float const t = glm::dot(_surface_translation - origin, normal) / facing;
    glm::vec3 const offset = origin + direction * t - _surface_translation;
    glm::vec2 const local{
        glm::dot(offset, _surface_rotation[0]) / _surface_scaling.x,
        glm::dot(offset, _surface_rotation[1]) / _surface_scaling.y };
    if (t < 0.f || std::abs(local.x) > 0.5f || std::abs(local.y) > 0.5f) {
        lift();
        return;
    }

    // Texture uv: v = 0 at the top of the surface
    glm::vec2 const uv{ local.x + 0.5f, 0.5f - local.y };
    if (_last_uv)
        pushSegment(*_last_uv, uv);
    else
        pushPoint(uv, glm::vec2(1.f, 0.f));
    _last_uv = uv;
}

void Painter::update(float dt)
{
    _time += dt;
    for (size_t i = 0; i < _points.size(); ++i) {
        _points[i].age = std::clamp((_time - _born[i]) / _lifetime, 0.f, 1.f);
    }

    // Points are in birth order: the faded ones lead. Baked with them, the
    // oldest beyond max_points (not faded yet: they freeze where they are).
    size_t bake = 0;
    while (bake < _points.size() && _points[bake].age >= 1.f)
        ++bake;
    if (_points.size() > max_points)
        bake = std::max(bake, _points.size() - max_points);

    GLStateGuard guard;
    if (bake > 0)
        _bakeOldest(bake);
    _uploadPoints();
    _stampAll();
    _compose();
}

void Painter::reset()
{
    _points.clear();
    _born.clear();
    _last_uv.reset();

    GLStateGuard guard;
    glBindFramebuffer(GL_FRAMEBUFFER, _ink_fbo);
    glViewport(0, 0, _size, _size);
    clearColor(0);
    clearColor(1);
    glBindFramebuffer(GL_FRAMEBUFFER, _baked_fbo);
    clearColor(0);
}

void Painter::_uploadPoints()
{
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, _ssbo);
    // Never empty: 0-sized buffers can't be bound
    GLsizeiptr const size = static_cast<GLsizeiptr>(std::max<size_t>(_points.size(), 1) * sizeof(BrushPoint));
    glBufferData(GL_SHADER_STORAGE_BUFFER, size, nullptr, GL_DYNAMIC_DRAW);
    if (!_points.empty()) {
        glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0,
            static_cast<GLsizeiptr>(_points.size() * sizeof(BrushPoint)), _points.data());
    }
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 5, _ssbo);
}

void Painter::_bakeOldest(size_t count)
{
    // Stamps them once into the baked layer, over the ones baked before
    // (older), then lets them go: they're drawn from it from now on
    _uploadPoints();
    glBindFramebuffer(GL_FRAMEBUFFER, _baked_fbo);
    glViewport(0, 0, _size, _size);
    _drawStamps(count);

    _points.erase(_points.begin(), _points.begin() + count);
    _born.erase(_born.begin(), _born.begin() + count);
}

void Painter::_drawStamps(size_t count)
{
    // Ink: premultiplied, the newest stamp on top. Reveal: max, never fades.
    glEnablei(GL_BLEND, 0);
    glBlendFunci(0, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glBlendEquationi(0, GL_FUNC_ADD);
    glEnablei(GL_BLEND, 1);
    glBlendEquationi(1, GL_MAX);

    _stamp_shader->use();
    _stamp_shader->setUniform("u_Target", 0);
    _stamp_shader->setUniform("u_Brush", 1);
    _stamp_shader->setUniform("u_EraseBrush", 2);
    _stamp_shader->setUniform("u_Mask", 3);
    _stamp_shader->setUniform("u_HasMask", _mask ? 1 : 0);
    _stamp_shader->setUniform("u_Size", glm::vec2(_radius * brush_aspect, _radius));
    _stamp_shader->setUniform("u_Floor", _floor);
    bindTexture(0, _target);
    bindTexture(1, _brush);
    bindTexture(2, _erase_brush ? _erase_brush : _brush);
    bindTexture(3, _mask ? _mask : _target);

    glBindVertexArray(_vao);
    glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, static_cast<GLsizei>(count));
}

void Painter::_stampAll()
{
    // The ink starts from the baked strokes, the live points restamped over
    // them every frame; the reveal is kept
    glCopyImageSubData(
        _baked->getBasicTextureID(), GL_TEXTURE_2D_ARRAY, 0, 0, 0, 0,
        _ink->getBasicTextureID(), GL_TEXTURE_2D_ARRAY, 0, 0, 0, 0,
        _size, _size, 1);

    if (_points.empty())
        return;

    glBindFramebuffer(GL_FRAMEBUFFER, _ink_fbo);
    glViewport(0, 0, _size, _size);
    _drawStamps(_points.size());
}

void Painter::_compose()
{
    glBindFramebuffer(GL_FRAMEBUFFER, _compose_fbo);
    glViewport(0, 0, _size, _size);
    glDisablei(GL_BLEND, 0);
    glDisablei(GL_BLEND, 1);

    _compose_shader->use();
    _compose_shader->setUniform("u_Target", 0);
    _compose_shader->setUniform("u_Ink", 1);
    _compose_shader->setUniform("u_Reveal", 2);
    _compose_shader->setUniform("u_Night", _night);
    _compose_shader->setUniform("u_HiddenAlpha", _hidden_alpha);
    _compose_shader->setUniform("u_InkOpacity", _ink_opacity);
    _compose_shader->setUniform("u_Mask", 3);
    _compose_shader->setUniform("u_HasMask", _mask ? 1 : 0);
    _compose_shader->setUniform("u_Revealed", _revealed ? 1 : 0);
    bindTexture(0, _target);
    bindTexture(1, _ink);
    bindTexture(2, _reveal);
    bindTexture(3, _mask ? _mask : _target);

    glBindVertexArray(_vao);
    glDrawArrays(GL_TRIANGLES, 0, 3);
}
