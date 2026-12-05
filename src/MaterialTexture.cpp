#include "MaterialTexture.hpp"
#include "GLStateGuard.hpp"

#include "sgm/Compiler.hpp"

#include <glm/gtc/type_ptr.hpp>

#include <algorithm>

namespace fs = std::filesystem;

namespace {

// Fullscreen triangle, no vertex buffer: draw 3 vertices. Writes the varyings
// of sgm::vertexShader(). The render target's row 0 is the texture's top (the
// way planes show it): Geometry.uv.y is flipped, 1 at the top like a card.
char const* const fullscreen_vertex = R"GLSL(#version 430 core
out vec3 v_ObjPos;
out vec3 v_WorldPos;
out vec3 v_Normal;
out vec3 v_Tangent;
out vec2 v_UV;

void main()
{
    vec2 rt = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    v_UV = vec2(rt.x, 1.0 - rt.y);
    v_ObjPos = vec3(v_UV - 0.5, 0.0);
    v_WorldPos = v_ObjPos;
    v_Normal = vec3(0.0, 0.0, 1.0);
    v_Tangent = vec3(1.0, 0.0, 0.0);
    gl_Position = vec4(rt * 2.0 - 1.0, 0.0, 1.0);
}
)GLSL";

fs::path bundleDir()
{
    return fs::path(g->home_folder) / "material_editor";
}

fs::path fromUtf8(std::string const& s)
{
    return fs::path(std::u8string(s.begin(), s.end()));
}

// Name in material_editor/materials/ (".sgm" optional), or a path
fs::path materialPath(std::string const& name)
{
    fs::path p = fromUtf8(name);
    if (!p.has_extension())
        p += ".sgm";
    std::error_code ec;
    if (p.is_absolute() || fs::is_regular_file(p, ec))
        return p;
    return bundleDir() / "materials" / p;
}

GLuint compileStage(GLenum stage, std::string const& source, std::string& log)
{
    GLuint const s = glCreateShader(stage);
    char const* src = source.c_str();
    glShaderSource(s, 1, &src, nullptr);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        GLint len = 0;
        glGetShaderiv(s, GL_INFO_LOG_LENGTH, &len);
        std::string msg(std::max(len, 1), '\0');
        glGetShaderInfoLog(s, len, nullptr, msg.data());
        log += (stage == GL_VERTEX_SHADER ? "Vertex shader:\n" : "Fragment shader:\n") + std::string(msg.c_str());
        glDeleteShader(s);
        return 0;
    }
    return s;
}

GLuint linkProgram(std::string const& vs, std::string const& fs_src, std::string& log)
{
    GLuint const v = compileStage(GL_VERTEX_SHADER, vs, log);
    GLuint const f = compileStage(GL_FRAGMENT_SHADER, fs_src, log);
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

// Image files shared by every material texture, while one uses them
std::map<std::string, std::weak_ptr<SSS::GL::Texture>> texture_cache;

} // namespace

MaterialTexture::MaterialTexture(fs::path path, int width, int height)
    : _path(std::move(path))
    , _width(std::max(width, 1))
    , _height(std::max(height, 1))
{
    _texture = SSS::GL::Texture::createRenderTarget(_width, _height);

    glGenFramebuffers(1, &_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _fbo);
    glFramebufferTextureLayer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, _texture->getBasicTextureID(), 0, 0);
    GLenum const draw_buffers[]{ GL_COLOR_ATTACHMENT0 };
    glDrawBuffers(1, draw_buffers);
    // Transparent until the material compiles
    GLfloat const zero[4]{ 0.f, 0.f, 0.f, 0.f };
    glClearBufferfv(GL_COLOR, 0, zero);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);

    glGenVertexArrays(1, &_vao);
}

MaterialTexture::~MaterialTexture()
{
    if (_program) glDeleteProgram(_program);
    glDeleteFramebuffers(1, &_fbo);
    glDeleteVertexArrays(1, &_vao);
}

MaterialTexture::Shared MaterialTexture::create(std::string const& name, int width, int height)
{
    Shared ret(new MaterialTexture(materialPath(name), width, height));
    ret->reload();
    return ret;
}

bool MaterialTexture::reload()
{
    sgm::CompileOptions opts;
    opts.module_paths = { bundleDir() / "modules" };
    opts.fastnoise_path = bundleDir() / "third_party" / "FastNoiseLite.glsl";
    sgm::Result const r = sgm::compileFile(_path, opts);

    // Watch the files read, even when it fails: fixing it reloads
    std::error_code ec;
    std::map<fs::path, fs::file_time_type> watch;
    std::vector<fs::path> files = r.dependencies;
    files.push_back(_path);
    for (auto const& f : files) {
        auto const it = _watch.find(f);
        auto const t = fs::last_write_time(f, ec);
        watch[f] = ec ? (it != _watch.end() ? it->second : fs::file_time_type{}) : t;
    }
    _watch = std::move(watch);

    std::string const label = "MaterialTexture " + _path.filename().string();
    if (!r.ok || r.is_module) {
        _errors = r.is_module ? "the file is a module, not a material" : r.diagnosticsText();
        LOG_CTX_ERR(label, _errors);
        return false;
    }

    std::string log;
    GLuint const program = linkProgram(fullscreen_vertex, r.fragment_source, log);
    if (!program) {
        _errors = log;
        LOG_CTX_ERR(label, log);
        return false;
    }
    if (_program)
        glDeleteProgram(_program);
    _program = program;
    _locations.clear();
    _errors.clear();

    _params.clear();
    for (auto const& p : r.params) {
        Param param;
        param.name = p.name;
        param.uniform = p.uniform;
        param.type = static_cast<int>(p.type);
        param.def = glm::vec4(p.def[0], p.def[1], p.def[2], p.def[3]);
        _params.push_back(std::move(param));
    }
    _textures.clear();
    for (auto const& t : r.textures) {
        BoundTexture bound;
        bound.name = t.name;
        bound.uniform = t.uniform;
        if (!t.file.empty())
            bound.file_texture = _loadTexture(t.file, t.base_dir);
        _textures.push_back(std::move(bound));
    }
    return true;
}

SSS::GL::Texture::Shared MaterialTexture::_loadTexture(std::string const& file, fs::path const& base_dir)
{
    std::error_code ec;
    fs::path const f = fromUtf8(file);
    std::vector<fs::path> candidates;
    if (f.is_absolute())
        candidates.push_back(f);
    candidates.push_back(base_dir / f);
    candidates.push_back(_path.parent_path() / f);
    candidates.push_back(fs::path(g->assets_folder) / f);
    candidates.push_back(bundleDir() / "assets" / f);
    for (auto const& c : candidates) {
        if (!fs::is_regular_file(c, ec))
            continue;
        fs::path const found = fs::weakly_canonical(c, ec);
        std::string const key = found.generic_string();
        if (auto cached = texture_cache[key].lock())
            return cached;
        auto tex = SSS::GL::Texture::create(found);
        tex->setRepeat(true);
        texture_cache[key] = tex;
        return tex;
    }
    LOG_CTX_ERR("MaterialTexture " + _path.filename().string(), "texture \"" + file + "\" not found");
    return nullptr;
}

bool MaterialTexture::hasParam(std::string const& name) const
{
    return std::any_of(_params.begin(), _params.end(), [&](Param const& p) { return p.name == name; });
}

bool MaterialTexture::setParam(std::string const& name, glm::vec4 value)
{
    _values[name] = value;
    return hasParam(name);
}

glm::vec4 MaterialTexture::getParam(std::string const& name) const
{
    if (auto const it = _values.find(name); it != _values.end())
        return it->second;
    for (auto const& p : _params) {
        if (p.name == name)
            return p.def;
    }
    return glm::vec4(0.f);
}

std::vector<std::string> MaterialTexture::getParamNames() const
{
    std::vector<std::string> names;
    for (auto const& p : _params)
        names.push_back(p.name);
    return names;
}

void MaterialTexture::resetParam(std::string const& name)
{
    _values.erase(name);
}

bool MaterialTexture::setTextureOverride(std::string const& name, SSS::GL::Texture::Shared texture)
{
    if (texture)
        _texture_overrides[name] = std::move(texture);
    else
        _texture_overrides.erase(name);
    return std::any_of(_textures.begin(), _textures.end(), [&](BoundTexture const& t) { return t.name == name; });
}

GLint MaterialTexture::_location(std::string const& name)
{
    auto const it = _locations.find(name);
    if (it != _locations.end())
        return it->second;
    GLint const loc = glGetUniformLocation(_program, name.c_str());
    _locations[name] = loc;
    return loc;
}

void MaterialTexture::_watchFiles(float dt)
{
    _watch_timer += dt;
    if (!auto_reload || _watch_timer < 0.5f)
        return;
    _watch_timer = 0.f;
    std::error_code ec;
    bool changed = false;
    for (auto const& [file, time] : _watch) {
        auto const t = fs::last_write_time(file, ec);
        if (!ec && t != time)
            changed = true;
    }
    if (changed && reload())
        LOG_CTX_MSG("MaterialTexture", _path.filename().string() + " reloaded");
}

void MaterialTexture::update(float dt)
{
    time += dt * speed;
    _watchFiles(dt);
    render();
}

void MaterialTexture::render()
{
    if (!_program)
        return;

    GLStateGuard guard;
    glBindFramebuffer(GL_FRAMEBUFFER, _fbo);
    glViewport(0, 0, _width, _height);
    glDisablei(GL_BLEND, 0);
    glDisablei(GL_BLEND, 1);
    GLfloat const zero[4]{ 0.f, 0.f, 0.f, 0.f };
    glClearBufferfv(GL_COLOR, 0, zero);

    glUseProgram(_program);

    // Standard uniforms: a card facing the camera, lit from the top right
    glm::mat4 const identity(1.f);
    if (GLint l = _location("u_Model"); l >= 0) glUniformMatrix4fv(l, 1, GL_FALSE, glm::value_ptr(identity));
    if (GLint l = _location("u_View"); l >= 0) glUniformMatrix4fv(l, 1, GL_FALSE, glm::value_ptr(identity));
    if (GLint l = _location("u_Time"); l >= 0) glUniform1f(l, time);
    if (GLint l = _location("u_CameraPos"); l >= 0) glUniform3f(l, 0.f, 0.f, 1.f);
    if (GLint l = _location("u_LightDir"); l >= 0) {
        glm::vec3 const d = glm::normalize(glm::vec3(0.45f, 0.75f, 0.55f));
        glUniform3f(l, d.x, d.y, d.z);
    }
    if (GLint l = _location("u_LightColor"); l >= 0) glUniform3f(l, 1.f, 1.f, 1.f);
    if (GLint l = _location("u_Ambient"); l >= 0) glUniform3f(l, 0.25f, 0.25f, 0.25f);
    if (GLint l = _location("u_Resolution"); l >= 0) glUniform2f(l, static_cast<float>(_width), static_cast<float>(_height));
    if (GLint l = _location("u_ObjectRandom"); l >= 0) glUniform1f(l, 0.5f);

    for (auto const& p : _params) {
        GLint const l = _location(p.uniform);
        if (l < 0)
            continue;
        glm::vec4 v = p.def;
        if (auto const it = _values.find(p.name); it != _values.end())
            v = it->second;
        switch (static_cast<sgm::Type>(p.type)) {
        case sgm::Type::Bool:
        case sgm::Type::Int:    glUniform1i(l, static_cast<int>(std::lround(v.x))); break;
        case sgm::Type::Float:  glUniform1f(l, v.x); break;
        case sgm::Type::Vec2:   glUniform2f(l, v.x, v.y); break;
        case sgm::Type::Vec3:   glUniform3f(l, v.x, v.y, v.z); break;
        case sgm::Type::Vec4:   glUniform4f(l, v.x, v.y, v.z, v.w); break;
        default: break;
        }
    }

    GLint unit = 0;
    for (auto const& t : _textures) {
        GLint const l = _location(t.uniform);
        if (l < 0)
            continue;
        SSS::GL::Texture::Shared tex = t.file_texture;
        if (auto const it = _texture_overrides.find(t.name); it != _texture_overrides.end())
            tex = it->second;
        glActiveTexture(GL_TEXTURE0 + unit);
        glBindTexture(GL_TEXTURE_2D_ARRAY, tex ? tex->getBasicTextureID() : 0);
        glUniform1i(l, unit);
        ++unit;
    }
    glActiveTexture(GL_TEXTURE0);

    glBindVertexArray(_vao);
    glDrawArrays(GL_TRIANGLES, 0, 3);
}
