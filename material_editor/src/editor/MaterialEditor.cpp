#include "editor/MaterialEditor.hpp"
#include "editor/PreviewMeshes.hpp"
#include "editor/PreviewRenderer.hpp"
#include "editor/SgmHighlight.hpp"
#include "sgm/NodeLibrary.hpp"

#include <SSS/GL/Window.hpp>
#include <SSS/GL/Objects/Shaders.hpp>
#include <SSS/GL/Objects/Texture.hpp>
#include <SSS/ImGuiH.hpp>

#include <imgui.h>
#include <imgui_internal.h>     // ImGuiInputTextState: refresh the script box after a reload
#include <imgui_stdlib.h>

#pragma warning(push, 0)
#include <nlohmann/json.hpp>
#pragma warning(pop)

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <fstream>
#include <map>
#include <sstream>

namespace fs = std::filesystem;
using clock_type = std::chrono::steady_clock;

namespace editor {

// ================================================================ Static helpers

fs::path MaterialEditor::findBundleDir(fs::path start)
{
    std::error_code ec;
    start = fs::weakly_canonical(start, ec);
    for (fs::path dir = start; !dir.empty(); dir = dir.parent_path()) {
        if (fs::is_regular_file(dir / "third_party" / "FastNoiseLite.glsl", ec))
            return dir;
        if (fs::is_regular_file(dir / "material_editor" / "third_party" / "FastNoiseLite.glsl", ec))
            return dir / "material_editor";
        if (dir == dir.parent_path())
            break;
    }
    return {};
}

sgm::CompileOptions MaterialEditor::compileOptions(EditorConfig const& config)
{
    sgm::CompileOptions o;
    o.module_paths = config.module_paths;
    if (!config.bundle_dir.empty()) {
        o.module_paths.push_back(config.bundle_dir / "modules");
        o.fastnoise_path = config.bundle_dir / "third_party" / "FastNoiseLite.glsl";
    }
    return o;
}

namespace {

// UTF-8 strings <-> paths (std::string paths would use the ANSI code page)
fs::path fromUtf8(std::string const& s)
{
    return fs::path(std::u8string(s.begin(), s.end()));
}

std::string toUtf8(fs::path const& p)
{
    std::u8string const u = p.u8string();
    return std::string(u.begin(), u.end());
}

bool readFile(fs::path const& p, std::string& out)
{
    std::ifstream f(p, std::ios::binary);
    if (!f)
        return false;
    std::ostringstream ss;
    ss << f.rdbuf();
    out = ss.str();
    return true;
}

bool writeFile(fs::path const& p, std::string const& data)
{
    std::error_code ec;
    if (p.has_parent_path())
        fs::create_directories(p.parent_path(), ec);
    std::ofstream f(p, std::ios::binary);
    if (!f)
        return false;
    f << data;
    return static_cast<bool>(f);
}

fs::path settingsFile()
{
    char* appdata = nullptr;
    size_t len = 0;
    fs::path base;
    if (_dupenv_s(&appdata, &len, "APPDATA") == 0 && appdata) {
        base = appdata;
        std::free(appdata);
    }
    if (base.empty())
        return {};
    return base / "SummergasmMaterialEditor" / "settings.json";
}

float pingPong(float t)
{
    float const f = t - std::floor(t * 0.5f) * 2.f;
    return f < 1.f ? f : 2.f - f;
}

// 1-based line -> byte offset of its start
int lineOffset(std::string const& text, int line)
{
    if (line <= 1)
        return 0;
    int current = 1;
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == '\n' && ++current == line)
            return static_cast<int>(i + 1);
    }
    return static_cast<int>(text.size());
}

ImVec4 const color_error(1.f, 0.42f, 0.38f, 1.f);
ImVec4 const color_warning(1.f, 0.8f, 0.35f, 1.f);
ImVec4 const color_ok(0.5f, 0.9f, 0.5f, 1.f);
ImVec4 const color_dim(0.6f, 0.6f, 0.65f, 1.f);

// ================================================================ Implementation

class EditorImpl : public MaterialEditor {
public:
    explicit EditorImpl(EditorConfig config);
    ~EditorImpl() override;

    bool open(fs::path const& path) override;
    bool newMaterial(fs::path const& path, std::string const& template_name) override;
    void update() override;
    void drawPanels() override;
    bool isOpen() const override { return _open; }
    void close() override;
    fs::path currentFile() const override { return _file; }
    sgm::Result const& lastResult() const override { return _result; }
    std::vector<std::string> templateNames() const override;

private:
    struct ParamValue {
        sgm::Type type{ sgm::Type::Float };
        float v[4]{};
        bool animate{ false };
        float speed{ 0.25f };
    };

    EditorConfig _cfg;
    sgm::CompileOptions _opts;
    SSS::GL::Window* _window{ nullptr };
    bool _open{ false };
    bool _gl_ready{ false };
    clock_type::time_point _last_frame{};
    clock_type::time_point _last_tick{};

    // Document
    fs::path _file;
    std::string _text;
    std::string _saved_text;
    bool _first_compile{ true };

    // Compilation
    sgm::Result _result;            // Last compile (diagnostics)
    sgm::Result _active;            // Last successful compile (rendered)
    std::string _gl_log;
    bool _compile_pending{ false };
    bool _auto_compile{ true };
    bool _highlight{ true };      // syntax colors in the script panel
    bool _highlight_ok{ true };   // false if the overlay couldn't find the text widget last frame
    clock_type::time_point _last_edit{};
    double _compile_ms{ 0.0 };

    // Preview
    std::unique_ptr<PreviewRenderer> _renderer;
    MaterialProgram _program;
    GpuMesh _mesh;
    std::string _mesh_name{ "Card" };
    std::string _loaded_mesh;
    float _card_aspect{ 0.f };
    std::string _mesh_error;
    OrbitCamera _cam;
    PreviewState _state;
    bool _playing{ true };
    float _time{ 0.f };
    bool _auto_spin{ false };
    int _preview_w{ 512 }, _preview_h{ 512 };
    std::vector<std::string> _models;

    // Params & textures
    std::map<std::string, ParamValue> _values;
    std::map<std::string, SSS::GL::Texture::Shared> _tex_cache;
    std::vector<std::pair<std::string, SSS::GL::Texture::Shared>> _bound;
    std::vector<std::string> _tex_warnings;
    SSS::GL::Texture::Shared _placeholder;

    // Hot reload
    std::map<fs::path, fs::file_time_type> _watch;
    clock_type::time_point _last_watch{};
    bool _disk_changed{ false };
    bool _reload_text_widget{ false };  // _text was replaced: refresh the active InputText's own buffer

    // UI state
    std::unique_ptr<ImGui::FileBrowser> _fb_open, _fb_save, _fb_dir, _fb_model, _fb_module_dir;
    int _jump_line{ -1 };
    std::string _insert;
    int _cursor_line{ 1 };
    std::string _node_filter;
    std::string _status;
    bool _ask_close{ false };
    bool _show_new{ false };
    std::string _new_name{ "new_material" };
    std::string _new_template{ "blank" };
    fs::path _new_dir;
    bool _request_new_popup{ false };
    std::vector<fs::path> _recent;
    std::string _glsl_view;

    // ---- methods
    void _ensureWindow();
    void _initGL();
    void _releaseGL();
    void _frame(bool fullscreen);
    void _tick();
    void _renderPreview();
    void _compile();
    void _applyResult(sgm::Result const& r);
    void _syncParams(sgm::Result const& r);
    void _loadTextures(sgm::Result const& r);
    SSS::GL::Texture::Shared _placeholderTexture();
    void _selectMesh(std::string const& name);
    void _scanModels();
    void _watchFiles();
    bool _save();
    bool _saveAs(fs::path const& p);
    void _exportGlsl();
    void _addRecent(fs::path const& p);
    void _loadSettings();
    void _saveSettings();
    fs::path _materialsDir() const;

    void _drawContents();
    void _drawMenu();
    void _drawStartPage();
    void _drawToolbar();
    void _drawScript(ImVec2 size);
    void _drawPreview(ImVec2 size);
    void _drawParams();
    void _drawBottom();
    void _drawPopups();
    static int _textCallback(ImGuiInputTextCallbackData* data);
};

EditorImpl::EditorImpl(EditorConfig config) : _cfg(std::move(config))
{
    _opts = compileOptions(_cfg);
    auto flags_open = ImGuiFileBrowserFlags_CloseOnEsc | ImGuiFileBrowserFlags_ConfirmOnEnter;
    _fb_open = std::make_unique<ImGui::FileBrowser>(flags_open);
    _fb_open->SetTitle("Open a material");
    _fb_open->SetTypeFilters({ ".sgm" });
    _fb_save = std::make_unique<ImGui::FileBrowser>(flags_open | ImGuiFileBrowserFlags_EnterNewFilename |
        ImGuiFileBrowserFlags_CreateNewDir);
    _fb_save->SetTitle("Save the material as");
    _fb_save->SetTypeFilters({ ".sgm" });
    _fb_dir = std::make_unique<ImGui::FileBrowser>(flags_open | ImGuiFileBrowserFlags_SelectDirectory |
        ImGuiFileBrowserFlags_CreateNewDir);
    _fb_dir->SetTitle("Folder of the new material");
    _fb_model = std::make_unique<ImGui::FileBrowser>(flags_open);
    _fb_model->SetTitle("Load a model (obj, fbx, gltf, glb, dae, ...)");
    _fb_model->SetTypeFilters({ ".obj", ".fbx", ".gltf", ".glb", ".dae", ".ply", ".stl", ".3ds", ".blend" });
    _fb_module_dir = std::make_unique<ImGui::FileBrowser>(flags_open | ImGuiFileBrowserFlags_SelectDirectory);
    _fb_module_dir->SetTitle("Add a module folder");
    if (!_cfg.bundle_dir.empty()) {
        std::error_code ec;
        for (auto* fb : { _fb_open.get(), _fb_save.get(), _fb_dir.get() })
            fb->SetDirectory(fs::is_directory(_materialsDir(), ec) ? _materialsDir() : _cfg.bundle_dir);
        if (fs::is_directory(_cfg.bundle_dir / "models", ec))
            _fb_model->SetDirectory(_cfg.bundle_dir / "models");
    }
    _new_dir = _materialsDir();
    _loadSettings();
    _scanModels();
    if (_cfg.standalone)
        _open = true;
}

EditorImpl::~EditorImpl()
{
    if (_window && _gl_ready) {
        auto const ctx = _window->setContext();
        _releaseGL();
    }
    else if (!_cfg.own_window && _gl_ready) {
        _releaseGL();
    }
}

fs::path EditorImpl::_materialsDir() const
{
    return _cfg.bundle_dir.empty() ? fs::current_path() : _cfg.bundle_dir / "materials";
}

std::vector<std::string> EditorImpl::templateNames() const
{
    std::vector<std::string> names;
    std::error_code ec;
    fs::path const dir = _cfg.bundle_dir / "templates";
    if (fs::is_directory(dir, ec)) {
        for (auto const& e : fs::directory_iterator(dir, ec))
            if (e.path().extension() == ".sgm")
                names.push_back(e.path().stem().string());
    }
    std::sort(names.begin(), names.end());
    return names;
}

// ---------------------------------------------------------------- Settings

void EditorImpl::_loadSettings()
{
    if (!_cfg.persist_settings)
        return;
    fs::path const p = settingsFile();
    std::string data;
    if (p.empty() || !readFile(p, data))
        return;
    try {
        auto j = nlohmann::json::parse(data);
        for (auto const& r : j.value("recent", nlohmann::json::array()))
            _recent.emplace_back(fromUtf8(r.get<std::string>()));
        for (auto const& m : j.value("module_paths", nlohmann::json::array())) {
            fs::path mp = fromUtf8(m.get<std::string>());
            if (std::find(_cfg.module_paths.begin(), _cfg.module_paths.end(), mp) == _cfg.module_paths.end())
                _cfg.module_paths.push_back(mp);
        }
        for (auto const& a : j.value("asset_paths", nlohmann::json::array())) {
            fs::path ap = fromUtf8(a.get<std::string>());
            if (std::find(_cfg.asset_paths.begin(), _cfg.asset_paths.end(), ap) == _cfg.asset_paths.end())
                _cfg.asset_paths.push_back(ap);
        }
        _opts = compileOptions(_cfg);
    }
    catch (...) {
        // Corrupted settings: ignored
    }
}

void EditorImpl::_saveSettings()
{
    if (!_cfg.persist_settings)
        return;
    fs::path const p = settingsFile();
    if (p.empty())
        return;
    nlohmann::json j;
    j["recent"] = nlohmann::json::array();
    for (auto const& r : _recent)
        j["recent"].push_back(toUtf8(r));
    j["module_paths"] = nlohmann::json::array();
    for (auto const& m : _cfg.module_paths)
        j["module_paths"].push_back(toUtf8(m));
    j["asset_paths"] = nlohmann::json::array();
    for (auto const& a : _cfg.asset_paths)
        j["asset_paths"].push_back(toUtf8(a));
    writeFile(p, j.dump(2));
}

void EditorImpl::_addRecent(fs::path const& p)
{
    std::error_code ec;
    fs::path const c = fs::weakly_canonical(p, ec);
    _recent.erase(std::remove(_recent.begin(), _recent.end(), c), _recent.end());
    _recent.insert(_recent.begin(), c);
    if (_recent.size() > 12)
        _recent.resize(12);
    _saveSettings();
}

// ---------------------------------------------------------------- Documents

bool EditorImpl::open(fs::path const& path)
{
    std::error_code ec;
    // Time taken before reading, so a write during the read is seen by the next poll
    auto const time = fs::last_write_time(path, ec);
    std::string text;
    if (!readFile(path, text)) {
        _status = "Can't open " + path.string();
        return false;
    }
    _file = fs::weakly_canonical(path, ec);
    _text = text;
    _saved_text = text;
    _reload_text_widget = true;
    _first_compile = true;
    _compile_pending = true;
    _disk_changed = false;
    _result = {};
    _active = {};
    _values.clear();
    _watch.clear();
    _watch[_file] = time;   // watched from now on, not only after the first compile
    _open = true;
    _addRecent(_file);
    _status = "Opened " + _file.filename().string();
    _ensureWindow();
    if (_window)
        _window->setTitle("Material Editor - " + _file.filename().string());
    return true;
}

bool EditorImpl::newMaterial(fs::path const& path, std::string const& template_name)
{
    fs::path p = path;
    if (!p.has_extension())
        p += ".sgm";
    std::error_code ec;
    if (fs::exists(p, ec)) {
        _status = p.filename().string() + " already exists";
        return false;
    }
    std::string text;
    fs::path const tmpl = _cfg.bundle_dir / "templates" / (template_name + ".sgm");
    if (!readFile(tmpl, text))
        text = "material untitled\n\noutput.color = #cccccc\n";
    // Rename the material after the file
    std::string const name = p.stem().string();
    size_t const pos = text.find("material ");
    if (pos != std::string::npos) {
        size_t const end = text.find_first_of("\r\n", pos);
        text.replace(pos, end - pos, "material " + name);
    }
    if (!writeFile(p, text)) {
        _status = "Can't write " + p.string();
        return false;
    }
    return open(p);
}

bool EditorImpl::_save()
{
    if (_file.empty()) {
        _fb_save->Open();
        return false;
    }
    return _saveAs(_file);
}

bool EditorImpl::_saveAs(fs::path const& path)
{
    fs::path p = path;
    if (!p.has_extension())
        p += ".sgm";
    if (!writeFile(p, _text)) {
        _status = "Can't write " + p.string();
        return false;
    }
    std::error_code ec;
    bool const renamed = _file != fs::weakly_canonical(p, ec);
    _file = fs::weakly_canonical(p, ec);
    _saved_text = _text;
    _disk_changed = false;
    _watch[_file] = fs::last_write_time(_file, ec);
    _status = "Saved " + _file.filename().string();
    if (renamed) {
        _addRecent(_file);
        if (_window)
            _window->setTitle("Material Editor - " + _file.filename().string());
        _compile_pending = true;
    }
    if (on_saved)
        on_saved(_file);
    return true;
}

void EditorImpl::_exportGlsl()
{
    if (!_active.ok) {
        _status = "Nothing to export: the material doesn't compile";
        return;
    }
    fs::path dir = _cfg.export_path;
    if (dir.empty())
        dir = _file.empty() ? fs::current_path() : _file.parent_path();
    fs::path const frag = dir / (_active.name + ".frag");
    fs::path const vert = dir / (_active.name + ".vert");
    if (writeFile(frag, _active.fragment_source) && writeFile(vert, _active.vertex_source))
        _status = "Exported " + frag.string() + " & .vert";
    else
        _status = "Can't write to " + dir.string();
}

// ---------------------------------------------------------------- Window & GL

void EditorImpl::_ensureWindow()
{
    if (!_cfg.own_window || _window)
        return;
    SSS::GL::Window::CreateArgs args;
    args.w = _cfg.width;
    args.h = _cfg.height;
    args.title = "Material Editor";
    _window = &SSS::GL::Window::create(args);
    _window->setVSYNC(_cfg.vsync);
    _initGL();
}

void EditorImpl::_initGL()
{
    if (_gl_ready)
        return;
    // GL objects of the editor window's context (or the host's, when embedded)
    if (_window) {
        auto const c = _window->setContext();
        _renderer = std::make_unique<PreviewRenderer>();
    }
    else {
        _renderer = std::make_unique<PreviewRenderer>();
    }
    _gl_ready = true;
    _loaded_mesh.clear();
}

void EditorImpl::_releaseGL()
{
    _program.release();
    _mesh.release();
    _renderer.reset();
    _bound.clear();
    _tex_cache.clear();
    _placeholder.reset();
    _gl_ready = false;
}

void EditorImpl::close()
{
    if (!_open)
        return;
    _open = false;
    if (_window) {
        {
            auto const ctx = _window->setContext();
            _releaseGL();
        }
        if (_cfg.standalone)
            return;     // The standalone app ends with its window
        if (_cfg.host_window)
            SSS::ImGuiH::setContext(_cfg.host_window);
        _window->close();
        _window = nullptr;
    }
    else {
        _releaseGL();
    }
}

void EditorImpl::update()
{
    if (!_cfg.own_window)
        return;
    if (!_open && !_cfg.standalone)
        return;
    _ensureWindow();
    if (!_window)
        return;
    if (_window->shouldClose()) {
        if (_text != _saved_text && !_file.empty()) {
            glfwSetWindowShouldClose(_window->getGLFWwindow(), GLFW_FALSE);
            _ask_close = true;
        }
        else {
            close();
            return;
        }
    }
    auto const now = clock_type::now();
    if (_cfg.max_fps > 0 && now - _last_frame < std::chrono::microseconds(1000000 / _cfg.max_fps))
        return;
    _last_frame = now;

    auto const ctx = _window->setContext();
    SSS::ImGuiH::setContext(_window->getGLFWwindow(), "#version 430");
    _tick();
    _renderPreview();
    glViewport(0, 0, _window->getWidth(), _window->getHeight());
    glClearColor(0.09f, 0.09f, 0.1f, 1.f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    if (!SSS::ImGuiH::newFrame())
        return;
    _frame(true);
    SSS::ImGuiH::render();
    if (_window)
        _window->printFrame();
}

void EditorImpl::drawPanels()
{
    if (!_open)
        return;
    if (!_gl_ready)
        _initGL();
    GLint viewport[4];
    glGetIntegerv(GL_VIEWPORT, viewport);
    _tick();
    _renderPreview();
    glViewport(viewport[0], viewport[1], viewport[2], viewport[3]);
    _frame(false);
}

// ---------------------------------------------------------------- Per frame

void EditorImpl::_tick()
{
    auto const now = clock_type::now();
    if (_last_tick == clock_type::time_point{})
        _last_tick = now;
    float const dt = std::min(std::chrono::duration<float>(now - _last_tick).count(), 0.25f);
    _last_tick = now;
    if (_playing)
        _time += dt;
    if (_auto_spin)
        _state.spin += dt * 0.6f;

    // Animated params
    for (auto& [name, v] : _values) {
        if (!v.animate)
            continue;
        for (auto const& p : _active.params) {
            if (p.name == name) {
                float const lo = p.has_range ? p.min : 0.f;
                float const hi = p.has_range ? p.max : 1.f;
                v.v[0] = lo + (hi - lo) * pingPong(_time * v.speed);
            }
        }
    }

    // Compile 300 ms after the last keystroke (at once for explicit requests)
    _watchFiles();
    if (_compile_pending && (_first_compile || _last_edit == clock_type::time_point{} ||
        now - _last_edit > std::chrono::milliseconds(300)))
        _compile();

    // Card ratio follows the first texture
    if (_mesh_name == "Card" && !_bound.empty() && _bound[0].second) {
        int w = 0, h = 0;
        _bound[0].second->getCurrentDimensions(w, h);
        float const aspect = (w > 0 && h > 0) ? static_cast<float>(w) / h : 0.f;
        if (aspect > 0.f && std::abs(aspect - _card_aspect) > 1e-3f) {
            _card_aspect = aspect;
            _loaded_mesh.clear();
        }
    }
    if (_loaded_mesh != _mesh_name)
        _selectMesh(_mesh_name);
}

void EditorImpl::_renderPreview()
{
    if (!_renderer)
        return;
    _state.time = _time;
    _state.settings = _active.settings;
    MaterialProgram* prog = _program.valid() ? &_program : nullptr;
    _renderer->render(_preview_w, _preview_h, prog, _mesh, _cam, _state, [this](MaterialProgram& p) {
        for (auto const& param : _active.params) {
            int const loc = p.location(param.uniform);
            if (loc < 0)
                continue;
            auto it = _values.find(param.name);
            float const* v = it != _values.end() ? it->second.v : param.def;
            switch (param.type) {
            case sgm::Type::Float: glUniform1f(loc, v[0]); break;
            case sgm::Type::Int:   glUniform1i(loc, static_cast<int>(std::lround(v[0]))); break;
            case sgm::Type::Bool:  glUniform1i(loc, v[0] != 0.f ? 1 : 0); break;
            case sgm::Type::Vec2:  glUniform2f(loc, v[0], v[1]); break;
            case sgm::Type::Vec3:  glUniform3f(loc, v[0], v[1], v[2]); break;
            case sgm::Type::Vec4:  glUniform4f(loc, v[0], v[1], v[2], v[3]); break;
            default: break;
            }
        }
        int unit = 0;
        for (auto const& [uniform, tex] : _bound) {
            int const loc = p.location(uniform);
            if (loc < 0 || !tex)
                continue;
            glActiveTexture(GL_TEXTURE0 + unit);
            glBindTexture(GL_TEXTURE_2D_ARRAY, tex->getBasicTextureID());
            glUniform1i(loc, unit);
            ++unit;
        }
        glActiveTexture(GL_TEXTURE0);
    });
}

// ---------------------------------------------------------------- Compilation

void EditorImpl::_compile()
{
    _compile_pending = false;
    _opts = compileOptions(_cfg);
    fs::path const file = _file;
    std::string const& text = _text;
    _opts.read_file = [file, &text](fs::path const& p, std::string& out) {
        std::error_code ec;
        if (!file.empty() && fs::equivalent(p, file, ec)) {
            out = text;
            return true;
        }
        return false;
    };
    auto const t0 = clock_type::now();
    sgm::Result r = sgm::compile(_text, _file, _opts);
    _compile_ms = std::chrono::duration<double, std::milli>(clock_type::now() - t0).count();
    _gl_log.clear();

    // Watch the material & its imports
    std::error_code ec;
    for (auto const& dep : r.dependencies) {
        fs::path const& key = dep;
        if (!_watch.count(key))
            _watch[key] = fs::last_write_time(dep, ec);
    }

    _glsl_view = r.ok ? r.fragment_source : _glsl_view;
    if (r.ok && !r.is_module) {
        std::string log;
        if (_program.build(r.vertex_source, r.fragment_source, log)) {
            _applyResult(r);
        }
        else {
            _gl_log = log;
            r.ok = false;
        }
    }
    _result = std::move(r);
    if (_result.is_module)
        _status = _result.ok ? "Module checked: no error" : "Module has errors";
    else
        _status = _result.ok ? "Compiled in " + std::to_string(static_cast<int>(_compile_ms)) + " ms" : "Compile failed";
}

void EditorImpl::_applyResult(sgm::Result const& r)
{
    _syncParams(r);
    _active = r;
    _loadTextures(r);
    if (_first_compile) {
        _first_compile = false;
        std::string const pv = r.settings.preview;
        if (!pv.empty()) {
            std::string lower = pv;
            std::transform(lower.begin(), lower.end(), lower.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
            if (lower == "card") _mesh_name = "Card";
            else if (lower == "sphere") _mesh_name = "Sphere";
            else if (lower == "cube") _mesh_name = "Cube";
            else _mesh_name = pv;
        }
    }
    if (on_compiled) {
        SSS::GL::Shaders::Shared shaders = SSS::GL::Shaders::create();
        shaders->loadFromStrings(r.vertex_source, r.fragment_source);
        on_compiled(r, shaders);
    }
}

void EditorImpl::_syncParams(sgm::Result const& r)
{
    std::map<std::string, ParamValue> next;
    for (auto const& p : r.params) {
        ParamValue v;
        v.type = p.type;
        std::copy(std::begin(p.def), std::end(p.def), v.v);
        auto it = _values.find(p.name);
        if (it != _values.end() && it->second.type == p.type)
            v = it->second;
        next[p.name] = v;
    }
    _values = std::move(next);
}

SSS::GL::Texture::Shared EditorImpl::_placeholderTexture()
{
    if (_placeholder)
        return _placeholder;
    // Playing card look-alike: cream card, red frame & a diamond
    int const w = 256, h = 360;
    std::vector<uint8_t> px(static_cast<size_t>(w) * h * 4);
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            uint8_t r = 242, g = 232, b = 210;
            int const border = std::min({ x, y, w - 1 - x, h - 1 - y });
            if (border < 10) { r = 120; g = 20; b = 30; }
            else if (border < 14) { r = 242; g = 232; b = 210; }
            else if (border < 17) { r = 160; g = 40; b = 45; }
            float const dx = std::abs(x - w * 0.5f) / (w * 0.28f);
            float const dy = std::abs(y - h * 0.5f) / (h * 0.3f);
            if (dx + dy < 1.f) {
                float const t = dx + dy;
                r = static_cast<uint8_t>(200 - 60 * t);
                g = static_cast<uint8_t>(30 + 20 * t);
                b = 40;
            }
            if (((x / 12 + y / 12) & 1) && border >= 17 && dx + dy >= 1.f && dx + dy < 1.15f) {
                r = 230; g = 190; b = 90;
            }
            size_t const i = (static_cast<size_t>(y) * w + x) * 4;
            px[i] = r; px[i + 1] = g; px[i + 2] = b; px[i + 3] = 255;
        }
    }
    _placeholder = SSS::GL::Texture::create();
    _placeholder->editRawPixels(px.data(), w, h);
    return _placeholder;
}

void EditorImpl::_loadTextures(sgm::Result const& r)
{
    _bound.clear();
    _tex_warnings.clear();
    std::error_code ec;
    for (auto const& t : r.textures) {
        fs::path found;
        if (!t.file.empty()) {
            std::vector<fs::path> candidates;
            fs::path const f = fromUtf8(t.file);
            if (f.is_absolute())
                candidates.push_back(f);
            candidates.push_back(t.base_dir / f);
            if (!_file.empty())
                candidates.push_back(_file.parent_path() / f);
            for (auto const& a : _cfg.asset_paths)
                candidates.push_back(a / f);
            if (!_cfg.bundle_dir.empty())
                candidates.push_back(_cfg.bundle_dir / "assets" / f);
            for (auto const& c : candidates) {
                if (fs::is_regular_file(c, ec)) {
                    found = fs::weakly_canonical(c, ec);
                    break;
                }
            }
        }
        SSS::GL::Texture::Shared tex;
        if (found.empty()) {
            tex = _placeholderTexture();
            if (!t.file.empty())
                _tex_warnings.push_back("texture '" + t.name + "': \"" + t.file + "\" not found, using a placeholder "
                    "(put it next to the material or in the assets folder)");
        }
        else {
            std::string const key = found.generic_string();
            auto it = _tex_cache.find(key);
            if (it == _tex_cache.end()) {
                tex = SSS::GL::Texture::create(found);
                tex->setRepeat(true);
                _tex_cache[key] = tex;
            }
            else {
                tex = it->second;
            }
        }
        _bound.emplace_back(t.uniform, tex);
    }
}

void EditorImpl::_watchFiles()
{
    auto const now = clock_type::now();
    if (now - _last_watch < std::chrono::milliseconds(500))
        return;
    _last_watch = now;
    std::error_code ec;
    bool deps_changed = false;
    auto const disk_now = fs::file_time_type::clock::now();
    for (auto& [key, time] : _watch) {
        fs::path const& p = key;
        auto const t = fs::last_write_time(p, ec);
        if (ec || t == time)
            continue;
        // Let the other editor finish writing (it may truncate, then write): a file
        // touched less than 200 ms ago is checked again at the next poll
        if (disk_now - t < std::chrono::milliseconds(200))
            continue;
        if (!_file.empty() && fs::equivalent(p, _file, ec)) {
            // The time is only stored once the file was read in full: a locked file or
            // one rewritten during the read is retried at the next poll
            std::string text;
            if (!readFile(_file, text) || fs::last_write_time(p, ec) != t || ec)
                continue;
            time = t;
            if (text != _saved_text) {
                if (_text == _saved_text) {
                    _text = text;
                    _saved_text = text;
                    _reload_text_widget = true;
                    deps_changed = true;
                    _status = "Reloaded " + _file.filename().string() + " (changed on disk)";
                }
                else {
                    _disk_changed = true;
                }
            }
        }
        else {
            time = t;
            deps_changed = true;
        }
    }
    if (deps_changed) {
        _compile_pending = true;
        _last_edit = clock_type::time_point{};
    }
}

// ---------------------------------------------------------------- Meshes

void EditorImpl::_scanModels()
{
    _models.clear();
    std::error_code ec;
    fs::path const dir = _cfg.bundle_dir / "models";
    if (_cfg.bundle_dir.empty() || !fs::is_directory(dir, ec))
        return;
    static char const* const exts[] = { ".obj", ".fbx", ".gltf", ".glb", ".dae", ".ply", ".stl", ".3ds", ".blend" };
    for (auto const& e : fs::directory_iterator(dir, ec)) {
        std::string ext = e.path().extension().string();
        std::transform(ext.begin(), ext.end(), ext.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        for (char const* x : exts)
            if (ext == x)
                _models.push_back(e.path().filename().string());
    }
    std::sort(_models.begin(), _models.end());
}

void EditorImpl::_selectMesh(std::string const& name)
{
    _mesh_name = name;
    _loaded_mesh = name;
    _mesh_error.clear();
    MeshData data;
    if (name == "Card") {
        data = makeCard(_card_aspect > 0.f ? _card_aspect : 256.f / 360.f);
    }
    else if (name == "Sphere") {
        data = makeSphere();
    }
    else if (name == "Cube") {
        data = makeCube();
    }
    else {
        fs::path p = fromUtf8(name);
        std::error_code ec;
        if (!p.is_absolute()) {
            fs::path const in_models = _cfg.bundle_dir / "models" / p;
            if (fs::is_regular_file(in_models, ec))
                p = in_models;
            else if (!_file.empty() && fs::is_regular_file(_file.parent_path() / p, ec))
                p = _file.parent_path() / p;
        }
        std::string error;
        if (!loadModel(p, data, error)) {
            _mesh_error = error;
            data = makeSphere();
        }
    }
    _mesh.upload(data);
}

// ---------------------------------------------------------------- UI

void EditorImpl::_frame(bool fullscreen)
{
    // Shortcuts
    ImGuiIO& io = ImGui::GetIO();
    if (io.KeyCtrl && ImGui::IsKeyPressed(ImGuiKey_S, false))
        _save();
    if (ImGui::IsKeyPressed(ImGuiKey_F5, false) || (io.KeyCtrl && ImGui::IsKeyPressed(ImGuiKey_B, false)))
        _compile_pending = true, _last_edit = {};

    ImGuiWindowFlags flags = ImGuiWindowFlags_MenuBar | ImGuiWindowFlags_NoCollapse;
    bool keep_open = true;
    if (fullscreen) {
        ImGuiViewport const* vp = ImGui::GetMainViewport();
        ImGui::SetNextWindowPos(vp->WorkPos);
        ImGui::SetNextWindowSize(vp->WorkSize);
        flags |= ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoResize |
            ImGuiWindowFlags_NoBringToFrontOnFocus | ImGuiWindowFlags_NoSavedSettings;
        ImGui::PushStyleVar(ImGuiStyleVar_WindowRounding, 0.f);
        ImGui::Begin("##sgm_material_editor", nullptr, flags);
        ImGui::PopStyleVar();
    }
    else {
        ImGui::SetNextWindowSize(ImVec2(1200, 760), ImGuiCond_FirstUseEver);
        ImGui::Begin("Material Editor##sgm", &keep_open, flags);
    }
    _drawMenu();
    if (_file.empty() && _cfg.standalone)
        _drawStartPage();
    else if (!_file.empty())
        _drawContents();
    else
        ImGui::TextDisabled("No material: File > New or File > Open");
    ImGui::End();
    _drawPopups();

    if (!keep_open)
        close();
}

void EditorImpl::_drawMenu()
{
    if (!ImGui::BeginMenuBar())
        return;
    if (ImGui::BeginMenu("File")) {
        if (ImGui::MenuItem("New material..."))
            _request_new_popup = true;
        if (ImGui::MenuItem("Open..."))
            _fb_open->Open();
        if (ImGui::BeginMenu("Open recent", !_recent.empty())) {
            for (auto const& r : _recent)
                if (ImGui::MenuItem(r.filename().string().c_str(), r.parent_path().string().c_str()))
                    open(r);
            ImGui::EndMenu();
        }
        ImGui::Separator();
        if (ImGui::MenuItem("Save", "Ctrl+S", false, !_file.empty()))
            _save();
        if (ImGui::MenuItem("Save as...", nullptr, false, !_file.empty()))
            _fb_save->Open();
        if (ImGui::MenuItem("Export GLSL (.frag/.vert)", nullptr, false, _active.ok))
            _exportGlsl();
        ImGui::Separator();
        if (ImGui::MenuItem(_cfg.standalone ? "Quit" : "Close editor")) {
            if (_window)
                glfwSetWindowShouldClose(_window->getGLFWwindow(), GLFW_TRUE);
            else
                close();
        }
        ImGui::EndMenu();
    }
    if (ImGui::BeginMenu("Material")) {
        if (ImGui::MenuItem("Compile", "F5"))
            _compile_pending = true, _last_edit = {};
        ImGui::MenuItem("Auto compile", nullptr, &_auto_compile);
        ImGui::MenuItem("Syntax colors", nullptr, &_highlight);
        if (ImGui::MenuItem("Reload from disk", nullptr, false, !_file.empty()))
            open(_file);
        ImGui::EndMenu();
    }
    if (ImGui::BeginMenu("Preview")) {
        ImGui::MenuItem("Play time", nullptr, &_playing);
        ImGui::MenuItem("Spin model", nullptr, &_auto_spin);
        if (ImGui::MenuItem("Reset camera"))
            _cam = OrbitCamera{};
        if (ImGui::MenuItem("Rescan models folder"))
            _scanModels();
        ImGui::EndMenu();
    }
    if (!_status.empty()) {
        ImGui::Separator();
        ImGui::TextColored(color_dim, "%s", _status.c_str());
    }
    ImGui::EndMenuBar();
}

void EditorImpl::_drawStartPage()
{
    ImGui::Dummy(ImVec2(0, 20));
    ImGui::SetWindowFontScale(1.6f);
    ImGui::TextUnformatted("SGM Material Editor");
    ImGui::SetWindowFontScale(1.f);
    ImGui::TextColored(color_dim, "Write materials as Blender/Unity-like node scripts, compiled to GLSL.");
    ImGui::Dummy(ImVec2(0, 16));
    if (ImGui::Button("New material...", ImVec2(220, 0)))
        _request_new_popup = true;
    if (ImGui::Button("Open...", ImVec2(220, 0)))
        _fb_open->Open();
    ImGui::Dummy(ImVec2(0, 16));
    ImGui::TextUnformatted("Recent");
    ImGui::Separator();
    if (_recent.empty())
        ImGui::TextDisabled("No recent material");
    for (auto const& r : _recent) {
        std::string const label = r.filename().string() + "   " + r.parent_path().string();
        if (ImGui::Selectable(label.c_str()))
            open(r);
    }
    if (_cfg.bundle_dir.empty())
        ImGui::TextColored(color_warning, "Bundled folder not found: imports of the bundled modules & Noise nodes won't work.");
}

void EditorImpl::_drawContents()
{
    if (_disk_changed) {
        ImGui::TextColored(color_warning, "%s changed on disk.", _file.filename().string().c_str());
        ImGui::SameLine();
        if (ImGui::SmallButton("Reload (lose my edits)"))
            open(_file);
        ImGui::SameLine();
        if (ImGui::SmallButton("Keep mine"))
            _disk_changed = false;
    }
    _drawToolbar();

    ImVec2 const avail = ImGui::GetContentRegionAvail();
    float const bottom_h = std::max(150.f, avail.y * 0.27f);
    float const top_h = std::max(100.f, avail.y - bottom_h - ImGui::GetStyle().ItemSpacing.y);
    ImGuiTableFlags const tflags = ImGuiTableFlags_Resizable | ImGuiTableFlags_BordersInnerV;
    if (ImGui::BeginTable("##sgm_layout", 3, tflags, ImVec2(0, top_h))) {
        ImGui::TableSetupColumn("Script", ImGuiTableColumnFlags_WidthStretch, 0.36f);
        ImGui::TableSetupColumn("Preview", ImGuiTableColumnFlags_WidthStretch, 0.40f);
        ImGui::TableSetupColumn("Parameters", ImGuiTableColumnFlags_WidthStretch, 0.24f);
        ImGui::TableNextRow();
        ImGui::TableNextColumn();
        _drawScript(ImVec2(-1, top_h - 8));
        ImGui::TableNextColumn();
        _drawPreview(ImVec2(ImGui::GetContentRegionAvail().x, top_h - 8));
        ImGui::TableNextColumn();
        ImGui::BeginChild("##sgm_params", ImVec2(0, top_h - 8));
        _drawParams();
        ImGui::EndChild();
        ImGui::EndTable();
    }
    _drawBottom();
}

void EditorImpl::_drawToolbar()
{
    bool const dirty = _text != _saved_text;
    ImGui::TextUnformatted((_file.filename().string() + (dirty ? " *" : "")).c_str());
    ImGui::SameLine();
    size_t const errors = _result.errorCount() + (_gl_log.empty() ? 0 : 1);
    if (_result.is_module)
        ImGui::TextColored(errors ? color_error : color_ok, errors ? "  module: %d error(s)" : "  module OK", static_cast<int>(errors));
    else if (errors)
        ImGui::TextColored(color_error, "  %d error(s), showing the last good version", static_cast<int>(errors));
    else if (_active.ok)
        ImGui::TextColored(color_ok, "  OK (%.0f ms)", _compile_ms);
    ImGui::SameLine();
    ImGui::TextColored(color_dim, "  Ln %d", _cursor_line);
    float const right = ImGui::GetContentRegionAvail().x;
    ImGui::SameLine(ImGui::GetCursorPosX() + std::max(0.f, right - 250.f));
    if (ImGui::Button("Compile"))
        _compile_pending = true, _last_edit = {};
    ImGui::SameLine();
    ImGui::Checkbox("Auto", &_auto_compile);
    ImGui::SameLine();
    if (ImGui::Button("Save"))
        _save();
}

int EditorImpl::_textCallback(ImGuiInputTextCallbackData* data)
{
    auto* self = static_cast<EditorImpl*>(data->UserData);
    if (data->EventFlag == ImGuiInputTextFlags_CallbackAlways) {
        if (self->_jump_line > 0) {
            std::string const text(data->Buf, data->BufTextLen);
            int const start = lineOffset(text, self->_jump_line);
            size_t end = text.find('\n', start);
            if (end == std::string::npos) end = text.size();
            data->CursorPos = start;
            data->SelectionStart = start;
            data->SelectionEnd = static_cast<int>(end);
            self->_jump_line = -1;
        }
        if (!self->_insert.empty()) {
            if (data->HasSelection())
                data->DeleteChars(std::min(data->SelectionStart, data->SelectionEnd),
                    std::abs(data->SelectionEnd - data->SelectionStart));
            data->InsertChars(data->CursorPos, self->_insert.c_str());
            self->_insert.clear();
        }
        int line = 1;
        for (int i = 0; i < data->CursorPos && i < data->BufTextLen; ++i)
            if (data->Buf[i] == '\n')
                ++line;
        self->_cursor_line = line;
    }
    return 0;
}

void EditorImpl::_drawScript(ImVec2 size)
{
    if (_jump_line > 0 || !_insert.empty())
        ImGui::SetKeyboardFocusHere();
    ImGuiInputTextFlags const flags = ImGuiInputTextFlags_AllowTabInput | ImGuiInputTextFlags_CallbackAlways;
    // Syntax colors: ImGui draws the text transparent (caret & selection stay visible),
    // then the colored tokens are painted at the same place
    bool const colored = _highlight && _highlight_ok;
    if (colored)
        ImGui::PushStyleColor(ImGuiCol_Text, IM_COL32(0, 0, 0, 0));
    ImGuiID const text_id = ImGui::GetID("##sgm_source");
    bool const edited = ImGui::InputTextMultiline("##sgm_source", &_text, size, flags, &EditorImpl::_textCallback, this);
    // While the text box is active it edits its own copy of the text, and would keep
    // showing (then write back) the old script after a reload from disk
    if (_reload_text_widget) {
        if (ImGuiInputTextState* state = ImGui::GetInputTextState(text_id))
            state->ReloadUserBufAndKeepSelection();
        _reload_text_widget = false;
    }
    if (colored)
        ImGui::PopStyleColor();
    if (_highlight)
        _highlight_ok = drawHighlightedInput("##sgm_source", _text);
    if (edited) {
        _last_edit = clock_type::now();
        if (_auto_compile)
            _compile_pending = true;
    }
}

void EditorImpl::_drawPreview(ImVec2 size)
{
    float const y0 = ImGui::GetCursorPosY();
    // Toolbar: mesh & background
    ImGui::SetNextItemWidth(150);
    if (ImGui::BeginCombo("##mesh", _mesh_name.c_str())) {
        for (char const* builtin : { "Card", "Sphere", "Cube" })
            if (ImGui::Selectable(builtin, _mesh_name == builtin))
                _mesh_name = builtin, _loaded_mesh.clear();
        if (!_models.empty())
            ImGui::Separator();
        for (auto const& m : _models)
            if (ImGui::Selectable(m.c_str(), _mesh_name == m))
                _mesh_name = m, _loaded_mesh.clear();
        ImGui::Separator();
        if (ImGui::Selectable("Load model..."))
            _fb_model->Open();
        ImGui::EndCombo();
    }
    ImGui::SameLine();
    ImGui::SetNextItemWidth(90);
    int bg = static_cast<int>(_state.background);
    if (ImGui::Combo("##bg", &bg, "Checker\0Dark\0Grey\0White\0"))
        _state.background = static_cast<Background>(bg);
    ImGui::SameLine();
    if (ImGui::Button(_playing ? "Pause" : "Play"))
        _playing = !_playing;
    ImGui::SameLine();
    ImGui::Checkbox("Spin", &_auto_spin);
    if (!_mesh_error.empty())
        ImGui::TextColored(color_error, "%s", _mesh_error.c_str());

    // Table cells don't clip their height: fit the image in the given size
    ImVec2 const img(std::max(16.f, size.x), std::max(16.f, size.y - (ImGui::GetCursorPosY() - y0) - 4));
    _preview_w = static_cast<int>(img.x);
    _preview_h = static_cast<int>(img.y);
    if (_renderer && _renderer->texture()) {
        ImTextureID const id = static_cast<ImTextureID>(_renderer->texture());
        ImGui::Image(ImTextureRef(id), img, ImVec2(0, 1), ImVec2(1, 0));
    }
    else {
        ImGui::Dummy(img);
    }
    if (ImGui::IsItemHovered()) {
        ImGuiIO& io = ImGui::GetIO();
        if (ImGui::IsMouseDragging(ImGuiMouseButton_Left))
            _cam.orbit(io.MouseDelta.x, io.MouseDelta.y);
        if (ImGui::IsMouseDragging(ImGuiMouseButton_Right) || ImGui::IsMouseDragging(ImGuiMouseButton_Middle))
            _cam.pan(io.MouseDelta.x, io.MouseDelta.y);
        if (io.MouseWheel != 0.f)
            _cam.zoom(io.MouseWheel);
        if (ImGui::IsMouseDoubleClicked(ImGuiMouseButton_Left))
            _cam = OrbitCamera{};
        ImGui::SetTooltip("Left drag: orbit, right drag: pan, wheel: zoom, double click: reset");
    }
}

void EditorImpl::_drawParams()
{
    if (ImGui::CollapsingHeader("Parameters", ImGuiTreeNodeFlags_DefaultOpen)) {
        if (_active.params.empty())
            ImGui::TextDisabled("No param (declare: param float x = 0.5 range(0, 1))");
        for (auto const& p : _active.params) {
            auto it = _values.find(p.name);
            if (it == _values.end())
                continue;
            ParamValue& v = it->second;
            ImGui::PushID(p.name.c_str());
            char const* label = p.name.c_str();
            float const lo = p.has_range ? p.min : 0.f;
            float const hi = p.has_range ? p.max : 1.f;
            switch (p.type) {
            case sgm::Type::Float:
                if (p.has_range)
                    ImGui::SliderFloat(label, &v.v[0], lo, hi, "%.3f");
                else
                    ImGui::DragFloat(label, &v.v[0], 0.01f);
                ImGui::SameLine();
                ImGui::Checkbox("##anim", &v.animate);
                if (ImGui::IsItemHovered())
                    ImGui::SetTooltip("Animate (ping-pong over the range)");
                if (v.animate) {
                    ImGui::Indent();
                    ImGui::SliderFloat("speed", &v.speed, 0.02f, 2.f, "%.2f");
                    ImGui::Unindent();
                }
                break;
            case sgm::Type::Int: {
                int i = static_cast<int>(std::lround(v.v[0]));
                if (ImGui::SliderInt(label, &i, static_cast<int>(lo), static_cast<int>(p.has_range ? hi : 10.f)))
                    v.v[0] = static_cast<float>(i);
                break;
            }
            case sgm::Type::Bool: {
                bool b = v.v[0] != 0.f;
                if (ImGui::Checkbox(label, &b))
                    v.v[0] = b ? 1.f : 0.f;
                break;
            }
            case sgm::Type::Vec2:
                ImGui::DragFloat2(label, v.v, 0.01f, p.has_range ? lo : 0.f, p.has_range ? hi : 0.f);
                break;
            case sgm::Type::Vec3:
                if (p.is_color)
                    ImGui::ColorEdit3(label, v.v, ImGuiColorEditFlags_Float);
                else
                    ImGui::DragFloat3(label, v.v, 0.01f, p.has_range ? lo : 0.f, p.has_range ? hi : 0.f);
                break;
            case sgm::Type::Vec4:
                if (p.is_color)
                    ImGui::ColorEdit4(label, v.v, ImGuiColorEditFlags_Float | ImGuiColorEditFlags_AlphaBar);
                else
                    ImGui::DragFloat4(label, v.v, 0.01f, p.has_range ? lo : 0.f, p.has_range ? hi : 0.f);
                break;
            default:
                break;
            }
            if (ImGui::BeginPopupContextItem("##ctx")) {
                if (ImGui::MenuItem("Reset to default"))
                    std::copy(std::begin(p.def), std::end(p.def), v.v);
                ImGui::EndPopup();
            }
            ImGui::PopID();
        }
        if (!_active.params.empty() && ImGui::SmallButton("Reset all")) {
            for (auto const& p : _active.params)
                if (auto it = _values.find(p.name); it != _values.end())
                    std::copy(std::begin(p.def), std::end(p.def), it->second.v);
        }
    }
    if (ImGui::CollapsingHeader("Textures", ImGuiTreeNodeFlags_DefaultOpen)) {
        if (_active.textures.empty())
            ImGui::TextDisabled("No texture (declare: texture albedo = \"file.png\")");
        for (size_t i = 0; i < _active.textures.size() && i < _bound.size(); ++i) {
            auto const& t = _active.textures[i];
            auto const& tex = _bound[i].second;
            if (tex && tex->getBasicTextureID()) {
                int w = 0, h = 0;
                tex->getCurrentDimensions(w, h);
                ImGui::Text("%s: %s (%dx%d)%s", t.name.c_str(), t.file.empty() ? "-" : t.file.c_str(), w, h,
                    tex == _placeholder ? " [placeholder]" : "");
            }
        }
        if (!_active.textures.empty() && ImGui::SmallButton("Reload textures")) {
            _tex_cache.clear();
            _loadTextures(_active);
        }
    }
    if (ImGui::CollapsingHeader("Lighting & scene")) {
        ImGui::DragFloat3("light dir", &_state.light_dir.x, 0.01f, -1.f, 1.f);
        ImGui::ColorEdit3("light", &_state.light_color.x);
        ImGui::ColorEdit3("ambient", &_state.ambient.x);
        ImGui::SliderFloat("spin", &_state.spin, -3.1416f, 3.1416f);
        ImGui::SliderFloat("object random", &_state.object_random, 0.f, 1.f);
        ImGui::DragFloat("time", &_time, 0.01f);
    }
    if (ImGui::CollapsingHeader("Search paths")) {
        ImGui::TextColored(color_dim, "import looks next to the file, then here, then in the bundled modules.");
        int remove = -1;
        for (size_t i = 0; i < _cfg.module_paths.size(); ++i) {
            ImGui::PushID(static_cast<int>(i));
            if (ImGui::SmallButton("x"))
                remove = static_cast<int>(i);
            ImGui::SameLine();
            ImGui::TextUnformatted(_cfg.module_paths[i].string().c_str());
            ImGui::PopID();
        }
        if (remove >= 0) {
            _cfg.module_paths.erase(_cfg.module_paths.begin() + remove);
            _saveSettings();
            _compile_pending = true;
        }
        if (ImGui::SmallButton("Add module folder..."))
            _fb_module_dir->Open();
        if (!_cfg.bundle_dir.empty())
            ImGui::TextColored(color_dim, "Bundled: %s", (_cfg.bundle_dir / "modules").string().c_str());
    }
}

void EditorImpl::_drawBottom()
{
    if (!ImGui::BeginTabBar("##sgm_bottom"))
        return;
    size_t const problems = _result.diagnostics.size() + _tex_warnings.size() + (_gl_log.empty() ? 0 : 1);
    std::string const tab = "Problems (" + std::to_string(problems) + ")###problems";
    if (ImGui::BeginTabItem(tab.c_str())) {
        ImGui::BeginChild("##problems");
        if (problems == 0)
            ImGui::TextColored(color_ok, "No problem.");
        std::string const root = _file.filename().generic_string();
        for (size_t i = 0; i < _result.diagnostics.size(); ++i) {
            auto const& d = _result.diagnostics[i];
            ImGui::PushStyleColor(ImGuiCol_Text, d.warning ? color_warning : color_error);
            std::string const label = d.format() + "##d" + std::to_string(i);
            if (ImGui::Selectable(label.c_str()) && d.chain.empty() && d.loc.line > 0)
                _jump_line = d.loc.line;
            ImGui::PopStyleColor();
        }
        for (auto const& w : _tex_warnings)
            ImGui::TextColored(color_warning, "%s", w.c_str());
        if (!_gl_log.empty()) {
            ImGui::TextColored(color_error, "GLSL compilation failed (please report: the compiler should catch this):");
            ImGui::TextUnformatted(_gl_log.c_str());
        }
        ImGui::EndChild();
        ImGui::EndTabItem();
    }
    if (ImGui::BeginTabItem("Generated GLSL")) {
        if (ImGui::SmallButton("Copy"))
            ImGui::SetClipboardText(_glsl_view.c_str());
        ImGui::SameLine();
        if (ImGui::SmallButton("Export .frag/.vert"))
            _exportGlsl();
        ImGui::InputTextMultiline("##glsl", &_glsl_view, ImVec2(-1, -1), ImGuiInputTextFlags_ReadOnly);
        ImGui::EndTabItem();
    }
    if (ImGui::BeginTabItem("Nodes")) {
        ImGui::SetNextItemWidth(260);
        ImGui::InputTextWithHint("##filter", "filter (noise, color, uv...)", &_node_filter);
        ImGui::SameLine();
        ImGui::TextColored(color_dim, "double click: insert at the cursor");
        ImGui::BeginChild("##nodes");
        std::string filter = _node_filter;
        std::transform(filter.begin(), filter.end(), filter.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        if (ImGui::BeginTable("##nodes_table", 3, ImGuiTableFlags_RowBg | ImGuiTableFlags_Resizable | ImGuiTableFlags_ScrollY)) {
            ImGui::TableSetupColumn("Node", ImGuiTableColumnFlags_WidthFixed, 190.f);
            ImGui::TableSetupColumn("Inputs & options");
            ImGui::TableSetupColumn("Description");
            ImGui::TableSetupScrollFreeze(0, 1);
            ImGui::TableHeadersRow();
            for (auto const& n : sgm::NodeLibrary::get().all()) {
                std::string hay = n.name + " " + n.doc + " " + n.equivalent;
                std::transform(hay.begin(), hay.end(), hay.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
                if (!filter.empty() && hay.find(filter) == std::string::npos)
                    continue;
                ImGui::TableNextRow();
                ImGui::TableNextColumn();
                if (ImGui::Selectable(n.name.c_str(), false, ImGuiSelectableFlags_SpanAllColumns | ImGuiSelectableFlags_AllowDoubleClick)
                    && ImGui::IsMouseDoubleClicked(ImGuiMouseButton_Left))
                    _insert = n.inputs.empty() && n.options.empty() ? n.name : n.name + "()";
                ImGui::TableNextColumn();
                ImGui::TextUnformatted(n.signature.c_str());
                ImGui::TableNextColumn();
                ImGui::TextWrapped("%s", (n.doc + (n.equivalent.empty() ? "" : "  [" + n.equivalent + "]")).c_str());
            }
            ImGui::EndTable();
        }
        ImGui::EndChild();
        ImGui::EndTabItem();
    }
    ImGui::EndTabBar();
}

void EditorImpl::_drawPopups()
{
    // New material
    if (_request_new_popup) {
        _request_new_popup = false;
        ImGui::OpenPopup("New material##sgm");
        if (!_file.empty())
            _new_dir = _file.parent_path();
    }
    if (ImGui::BeginPopupModal("New material##sgm", nullptr, ImGuiWindowFlags_AlwaysAutoResize)) {
        ImGui::InputText("name", &_new_name);
        auto const names = templateNames();
        if (ImGui::BeginCombo("template", _new_template.c_str())) {
            for (auto const& t : names)
                if (ImGui::Selectable(t.c_str(), t == _new_template))
                    _new_template = t;
            ImGui::EndCombo();
        }
        ImGui::Text("folder: %s", _new_dir.string().c_str());
        ImGui::SameLine();
        if (ImGui::SmallButton("Browse..."))
            _fb_dir->Open();
        _fb_dir->Display();
        if (_fb_dir->HasSelected()) {
            _new_dir = _fb_dir->GetSelected();
            _fb_dir->ClearSelected();
        }
        fs::path const target = _new_dir / (_new_name + ".sgm");
        std::error_code ec;
        bool const exists = fs::exists(target, ec);
        if (exists)
            ImGui::TextColored(color_error, "%s already exists", target.filename().string().c_str());
        ImGui::BeginDisabled(exists || _new_name.empty());
        if (ImGui::Button("Create", ImVec2(120, 0))) {
            newMaterial(target, _new_template);
            ImGui::CloseCurrentPopup();
        }
        ImGui::EndDisabled();
        ImGui::SameLine();
        if (ImGui::Button("Cancel", ImVec2(120, 0)))
            ImGui::CloseCurrentPopup();
        ImGui::EndPopup();
    }

    // Unsaved changes on close
    if (_ask_close) {
        _ask_close = false;
        ImGui::OpenPopup("Unsaved changes##sgm");
    }
    if (ImGui::BeginPopupModal("Unsaved changes##sgm", nullptr, ImGuiWindowFlags_AlwaysAutoResize)) {
        ImGui::Text("%s has unsaved changes.", _file.filename().string().c_str());
        if (ImGui::Button("Save & close", ImVec2(120, 0))) {
            ImGui::CloseCurrentPopup();
            if (_save()) {
                _saved_text = _text;
                if (_window) glfwSetWindowShouldClose(_window->getGLFWwindow(), GLFW_TRUE);
            }
        }
        ImGui::SameLine();
        if (ImGui::Button("Discard", ImVec2(120, 0))) {
            ImGui::CloseCurrentPopup();
            _saved_text = _text;
            if (_window) glfwSetWindowShouldClose(_window->getGLFWwindow(), GLFW_TRUE);
            else close();
        }
        ImGui::SameLine();
        if (ImGui::Button("Cancel", ImVec2(120, 0)))
            ImGui::CloseCurrentPopup();
        ImGui::EndPopup();
    }

    // File browsers
    _fb_open->Display();
    if (_fb_open->HasSelected()) {
        fs::path const p = _fb_open->GetSelected();
        _fb_open->ClearSelected();
        open(p);
    }
    _fb_save->Display();
    if (_fb_save->HasSelected()) {
        fs::path const p = _fb_save->GetSelected();
        _fb_save->ClearSelected();
        _saveAs(p);
    }
    _fb_model->Display();
    if (_fb_model->HasSelected()) {
        fs::path const p = _fb_model->GetSelected();
        _fb_model->ClearSelected();
        _mesh_name = toUtf8(p);
        _loaded_mesh.clear();
    }
    _fb_module_dir->Display();
    if (_fb_module_dir->HasSelected()) {
        _cfg.module_paths.push_back(_fb_module_dir->GetSelected());
        _fb_module_dir->ClearSelected();
        _saveSettings();
        _compile_pending = true;
    }
}

} // namespace

std::unique_ptr<MaterialEditor> MaterialEditor::create(EditorConfig config)
{
    return std::make_unique<EditorImpl>(std::move(config));
}

} // namespace editor
