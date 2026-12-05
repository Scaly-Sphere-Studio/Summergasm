#include "editor/PreviewRenderer.hpp"

#include <SSS/GL/Window.hpp>   // glad (OpenGL functions)

#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>

#include <algorithm>
#include <cmath>

namespace editor {

// ---------------------------------------------------------------- OrbitCamera

glm::vec3 OrbitCamera::position() const
{
    glm::vec3 const dir(std::cos(pitch) * std::sin(yaw), std::sin(pitch), std::cos(pitch) * std::cos(yaw));
    return target + dir * distance;
}

glm::mat4 OrbitCamera::view() const
{
    return glm::lookAt(position(), target, glm::vec3(0.f, 1.f, 0.f));
}

void OrbitCamera::orbit(float dx, float dy)
{
    yaw -= dx * 0.008f;
    pitch = std::clamp(pitch + dy * 0.008f, -1.55f, 1.55f);
}

void OrbitCamera::pan(float dx, float dy)
{
    glm::mat4 const inv = glm::inverse(view());
    glm::vec3 const right(inv[0]);
    glm::vec3 const up(inv[1]);
    float const k = distance * 0.0018f;
    target += (-right * dx + up * dy) * k;
}

void OrbitCamera::zoom(float steps)
{
    distance = std::clamp(distance * std::pow(0.88f, steps), 0.3f, 50.f);
}

// ---------------------------------------------------------------- MaterialProgram

namespace {

unsigned compileStage(GLenum stage, std::string const& src, std::string& log)
{
    GLuint const id = glCreateShader(stage);
    char const* ptr = src.c_str();
    glShaderSource(id, 1, &ptr, nullptr);
    glCompileShader(id);
    GLint ok = 0;
    glGetShaderiv(id, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        GLint len = 0;
        glGetShaderiv(id, GL_INFO_LOG_LENGTH, &len);
        std::string msg(std::max(len, 1), '\0');
        glGetShaderInfoLog(id, len, nullptr, msg.data());
        log += (stage == GL_VERTEX_SHADER ? "Vertex shader:\n" : "Fragment shader:\n") + std::string(msg.c_str());
        glDeleteShader(id);
        return 0;
    }
    return id;
}

unsigned linkProgram(std::string const& vs, std::string const& fs, std::string& log)
{
    GLuint const v = compileStage(GL_VERTEX_SHADER, vs, log);
    GLuint const f = compileStage(GL_FRAGMENT_SHADER, fs, log);
    if (!v || !f) {
        if (v) glDeleteShader(v);
        if (f) glDeleteShader(f);
        return 0;
    }
    GLuint const p = glCreateProgram();
    glAttachShader(p, v);
    glAttachShader(p, f);
    glLinkProgram(p);
    glDeleteShader(v);
    glDeleteShader(f);
    GLint ok = 0;
    glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) {
        GLint len = 0;
        glGetProgramiv(p, GL_INFO_LOG_LENGTH, &len);
        std::string msg(std::max(len, 1), '\0');
        glGetProgramInfoLog(p, len, nullptr, msg.data());
        log += "Link:\n" + std::string(msg.c_str());
        glDeleteProgram(p);
        return 0;
    }
    return p;
}

char const* const bg_vertex = R"GLSL(#version 430 core
out vec2 v_UV;
void main()
{
    vec2 uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    v_UV = uv;
    gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
}
)GLSL";

char const* const bg_fragment = R"GLSL(#version 430 core
in vec2 v_UV;
out vec4 o_Color;
uniform int u_Mode;
uniform vec2 u_Size;
void main()
{
    if (u_Mode == 0) {
        vec2 cell = floor(v_UV * u_Size / 16.0);
        float c = mod(cell.x + cell.y, 2.0);
        o_Color = vec4(vec3(mix(0.28, 0.36, c)), 1.0);
    }
    else if (u_Mode == 1) {
        o_Color = vec4(mix(vec3(0.05, 0.05, 0.07), vec3(0.12, 0.12, 0.15), v_UV.y), 1.0);
    }
    else if (u_Mode == 2) {
        o_Color = vec4(vec3(0.42), 1.0);
    }
    else {
        o_Color = vec4(vec3(0.95), 1.0);
    }
}
)GLSL";

} // namespace

MaterialProgram::~MaterialProgram()
{
    release();
}

void MaterialProgram::release()
{
    if (_id)
        glDeleteProgram(_id);
    _id = 0;
    _locations.clear();
}

bool MaterialProgram::build(std::string const& vertex, std::string const& fragment, std::string& log)
{
    unsigned const p = linkProgram(vertex, fragment, log);
    if (!p)
        return false;
    release();
    _id = p;
    return true;
}

int MaterialProgram::location(std::string const& name)
{
    auto it = _locations.find(name);
    if (it != _locations.end())
        return it->second;
    int const loc = glGetUniformLocation(_id, name.c_str());
    _locations[name] = loc;
    return loc;
}

// ---------------------------------------------------------------- PreviewRenderer

PreviewRenderer::PreviewRenderer()
{
    std::string log;
    _bg_program = linkProgram(bg_vertex, bg_fragment, log);
    glGenVertexArrays(1, &_bg_vao);
}

PreviewRenderer::~PreviewRenderer()
{
    _releaseTargets();
    if (_bg_program) glDeleteProgram(_bg_program);
    if (_bg_vao) glDeleteVertexArrays(1, &_bg_vao);
}

void PreviewRenderer::_releaseTargets()
{
    if (_msaa_fbo) glDeleteFramebuffers(1, &_msaa_fbo);
    if (_resolve_fbo) glDeleteFramebuffers(1, &_resolve_fbo);
    if (_msaa_color) glDeleteRenderbuffers(1, &_msaa_color);
    if (_msaa_depth) glDeleteRenderbuffers(1, &_msaa_depth);
    if (_resolve_tex) glDeleteTextures(1, &_resolve_tex);
    _msaa_fbo = _resolve_fbo = _msaa_color = _msaa_depth = _resolve_tex = 0;
    _w = _h = 0;
}

void PreviewRenderer::_resize(int w, int h)
{
    _releaseTargets();
    _w = w;
    _h = h;
    glGenRenderbuffers(1, &_msaa_color);
    glBindRenderbuffer(GL_RENDERBUFFER, _msaa_color);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, _samples, GL_RGBA8, w, h);
    glGenRenderbuffers(1, &_msaa_depth);
    glBindRenderbuffer(GL_RENDERBUFFER, _msaa_depth);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, _samples, GL_DEPTH24_STENCIL8, w, h);
    glBindRenderbuffer(GL_RENDERBUFFER, 0);
    glGenFramebuffers(1, &_msaa_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _msaa_fbo);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, _msaa_color);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, _msaa_depth);

    glGenTextures(1, &_resolve_tex);
    glBindTexture(GL_TEXTURE_2D, _resolve_tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_2D, 0);
    glGenFramebuffers(1, &_resolve_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _resolve_fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _resolve_tex, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

bool PreviewRenderer::_begin(int w, int h, PreviewState const& state)
{
    w = std::max(w, 8);
    h = std::max(h, 8);
    if (w != _w || h != _h)
        _resize(w, h);
    if (!_msaa_fbo)
        return false;
    glBindFramebuffer(GL_FRAMEBUFFER, _msaa_fbo);
    glViewport(0, 0, _w, _h);
    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_BLEND);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    glDepthMask(GL_TRUE);
    glClearColor(0.f, 0.f, 0.f, 1.f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);

    // Background
    if (_bg_program) {
        glUseProgram(_bg_program);
        glUniform1i(glGetUniformLocation(_bg_program, "u_Mode"), static_cast<int>(state.background));
        glUniform2f(glGetUniformLocation(_bg_program, "u_Size"), static_cast<float>(_w), static_cast<float>(_h));
        glBindVertexArray(_bg_vao);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        glBindVertexArray(0);
    }
    return true;
}

void PreviewRenderer::_setupMaterial(MaterialProgram& p, OrbitCamera const& cam, PreviewState const& state)
{
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LESS);
    if (state.settings.cull_back) {
        glEnable(GL_CULL_FACE);
        glCullFace(GL_BACK);
    }
    switch (state.settings.blend) {
    case sgm::Blend::Alpha:
        glEnable(GL_BLEND);
        glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        break;
    case sgm::Blend::Additive:
        glEnable(GL_BLEND);
        glBlendFunc(GL_SRC_ALPHA, GL_ONE);
        glDepthMask(GL_FALSE);
        break;
    default:
        glDisable(GL_BLEND);
        break;
    }
    glUseProgram(p.id());
    glm::mat4 const model = glm::rotate(glm::mat4(1.f), state.spin, glm::vec3(0.f, 1.f, 0.f));
    glm::mat4 const view = cam.view();
    glm::mat4 const proj = glm::perspective(glm::radians(cam.fov), static_cast<float>(_w) / _h, 0.05f, 100.f);
    glm::vec3 const eye = cam.position();
    auto mat = [&](char const* n, glm::mat4 const& m) {
        int const l = p.location(n);
        if (l >= 0) glUniformMatrix4fv(l, 1, GL_FALSE, glm::value_ptr(m));
    };
    auto vec3 = [&](char const* n, glm::vec3 const& v) {
        int const l = p.location(n);
        if (l >= 0) glUniform3f(l, v.x, v.y, v.z);
    };
    mat("u_Model", model);
    mat("u_View", view);
    mat("u_Proj", proj);
    vec3("u_CameraPos", eye);
    vec3("u_LightDir", glm::normalize(state.light_dir));
    vec3("u_LightColor", state.light_color);
    vec3("u_Ambient", state.ambient);
    if (int l = p.location("u_Time"); l >= 0) glUniform1f(l, state.time);
    if (int l = p.location("u_Resolution"); l >= 0) glUniform2f(l, static_cast<float>(_w), static_cast<float>(_h));
    if (int l = p.location("u_ObjectRandom"); l >= 0) glUniform1f(l, state.object_random);
}

void PreviewRenderer::_end()
{
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glDisable(GL_BLEND);
    glDepthMask(GL_TRUE);
    glUseProgram(0);
    glActiveTexture(GL_TEXTURE0);
    // Resolve the multisampled image into the texture
    glBindFramebuffer(GL_READ_FRAMEBUFFER, _msaa_fbo);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, _resolve_fbo);
    glBlitFramebuffer(0, 0, _w, _h, 0, 0, _w, _h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

} // namespace editor
