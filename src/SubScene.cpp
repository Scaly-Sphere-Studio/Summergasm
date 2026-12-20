#include "SubScene.hpp"
#include "CameraLens.hpp"
#include "GLStateGuard.hpp"

#include <algorithm>

namespace {

char const* const compose_vertex = R"GLSL(#version 430 core
out vec2 v_UV;
void main()
{
    vec2 uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    v_UV = uv;
    gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
}
)GLSL";

// The scene target is drawn like the window (row 0 at the bottom), the result
// is read by planes (row 0 at the top): flipped here. Masks are textures
// loaded like the planes' (row 0 at the top), sampled in the result's space.
char const* const compose_fragment = R"GLSL(#version 430 core
in vec2 v_UV;
out vec4 o_Color;
uniform sampler2D u_Scene;
uniform sampler2DArray u_Mask;
uniform bool u_HasMask;
uniform bool u_Invert;
uniform bool u_Opaque;
void main()
{
    vec4 c = texture(u_Scene, vec2(v_UV.x, 1.0 - v_UV.y));
    float m = 1.0;
    if (u_HasMask) {
        vec4 k = texture(u_Mask, vec3(v_UV, 0.0));
        m = dot(k.rgb, vec3(0.299, 0.587, 0.114)) * k.a;
    }
    if (u_Invert)
        m = 1.0 - m;
    // Opaque: the scene covers the whole target (its see-through planes
    // lowered the alpha blending over it, they'd darken the result)
    o_Color = vec4(c.rgb, (u_Opaque ? 1.0 : c.a) * m);
}
)GLSL";

GLuint compileStage(GLenum stage, char const* source)
{
    GLuint const s = glCreateShader(stage);
    glShaderSource(s, 1, &source, nullptr);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[1024]{};
        glGetShaderInfoLog(s, sizeof(log), nullptr, log);
        LOG_CTX_ERR("SubScene", log);
    }
    return s;
}

} // namespace

SubScene::SubScene(int width, int height)
    : _width(std::max(width, 1))
    , _height(std::max(height, 1))
{
    _texture = SSS::GL::Texture::createRenderTarget(_width, _height);

    GLuint const v = compileStage(GL_VERTEX_SHADER, compose_vertex);
    GLuint const f = compileStage(GL_FRAGMENT_SHADER, compose_fragment);
    _program = glCreateProgram();
    glAttachShader(_program, v);
    glAttachShader(_program, f);
    glLinkProgram(_program);
    glDeleteShader(v);
    glDeleteShader(f);

    glGenVertexArrays(1, &_vao);
    glGenFramebuffers(1, &_scene_fbo);
    glGenFramebuffers(1, &_out_fbo);
    glGenTextures(1, &_scene_tex);
    glGenRenderbuffers(1, &_scene_depth);
    _allocate();
}

SubScene::~SubScene()
{
    glDeleteProgram(_program);
    glDeleteVertexArrays(1, &_vao);
    glDeleteFramebuffers(1, &_scene_fbo);
    glDeleteFramebuffers(1, &_out_fbo);
    glDeleteTextures(1, &_scene_tex);
    glDeleteRenderbuffers(1, &_scene_depth);
}

SubScene::Shared SubScene::create(int width, int height)
{
    return Shared(new SubScene(width, height));
}

void SubScene::_allocate()
{
    GLint prev_fbo = 0;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &prev_fbo);

    glBindTexture(GL_TEXTURE_2D, _scene_tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, _width, _height, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_2D, 0);
    glBindRenderbuffer(GL_RENDERBUFFER, _scene_depth);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, _width, _height);
    glBindRenderbuffer(GL_RENDERBUFFER, 0);

    glBindFramebuffer(GL_FRAMEBUFFER, _scene_fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _scene_tex, 0);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, _scene_depth);
    GLenum const buffers[]{ GL_COLOR_ATTACHMENT0 };
    glDrawBuffers(1, buffers);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
        LOG_CTX_ERR("SubScene", "incomplete scene framebuffer");

    glBindFramebuffer(GL_FRAMEBUFFER, _out_fbo);
    glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, _texture->getBasicTextureID(), 0, 0);
    glDrawBuffers(1, buffers);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
        LOG_CTX_ERR("SubScene", "incomplete output framebuffer");

    glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(prev_fbo));
}

void SubScene::resize(int width, int height)
{
    width = std::max(width, 1);
    height = std::max(height, 1);
    if (width == _width && height == _height)
        return;
    _width = width;
    _height = height;
    // Same texture object: planes showing it follow the new size
    std::vector<uint32_t> const zero(static_cast<size_t>(_width) * _height, 0u);
    _texture->editRawPixels(zero.data(), _width, _height);
    _allocate();
}

void SubScene::addRenderer(std::shared_ptr<SSS::GL::RendererBase> renderer)
{
    if (renderer && std::find(_renderers.begin(), _renderers.end(), renderer) == _renderers.end())
        _renderers.push_back(std::move(renderer));
}

void SubScene::removeRenderer(std::shared_ptr<SSS::GL::RendererBase> const& renderer)
{
    _renderers.erase(std::remove(_renderers.begin(), _renderers.end(), renderer), _renderers.end());
}

void SubScene::render()
{
    GLStateGuard guard;
    GLboolean const scissor = glIsEnabled(GL_SCISSOR_TEST);
    glDisable(GL_SCISSOR_TEST);
    GLfloat prev_clear[4]{};
    glGetFloatv(GL_COLOR_CLEAR_VALUE, prev_clear);

    // The scene, as the window would draw it
    glBindFramebuffer(GL_FRAMEBUFFER, _scene_fbo);
    glViewport(0, 0, _width, _height);
    glDepthMask(GL_TRUE);
    glClearColor(clear_color.r, clear_color.g, clear_color.b, clear_color.a);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
    // The window's default state, which the renderers rely on (see
    // SSS::GL::Window): alpha blending & the depth test. GLStateGuard
    // disabled the depth test, & restores both when leaving.
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LESS);
    float const previous_aspect = getLensTargetAspect();
    setLensTargetAspect(static_cast<float>(_width) / static_cast<float>(_height));
    for (auto const& renderer : _renderers) {
        if (renderer && renderer->isActive())
            renderer->render();
    }
    setLensTargetAspect(previous_aspect);

    // Masked into the result
    glDisable(GL_DEPTH_TEST);
    glBindFramebuffer(GL_FRAMEBUFFER, _out_fbo);
    glViewport(0, 0, _width, _height);
    glDisablei(GL_BLEND, 0);
    glUseProgram(_program);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, _scene_tex);
    glUniform1i(glGetUniformLocation(_program, "u_Scene"), 0);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D_ARRAY, _mask ? _mask->getBasicTextureID() : 0);
    glUniform1i(glGetUniformLocation(_program, "u_Mask"), 1);
    glUniform1i(glGetUniformLocation(_program, "u_HasMask"), _mask ? 1 : 0);
    glUniform1i(glGetUniformLocation(_program, "u_Invert"), mask_invert ? 1 : 0);
    glUniform1i(glGetUniformLocation(_program, "u_Opaque"), opaque ? 1 : 0);
    glBindVertexArray(_vao);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glActiveTexture(GL_TEXTURE0);

    glClearColor(prev_clear[0], prev_clear[1], prev_clear[2], prev_clear[3]);
    if (scissor)
        glEnable(GL_SCISSOR_TEST);
}
