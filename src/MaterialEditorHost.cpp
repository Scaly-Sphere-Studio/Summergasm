#include "MaterialEditorHost.hpp"
#include "includes.hpp"
#include "lua_include.hpp"

#include "editor/MaterialEditor.hpp"

namespace fs = std::filesystem;

namespace {

std::unique_ptr<editor::MaterialEditor> editor_instance;
sol::protected_function on_compiled_lua;

fs::path bundleDir()
{
    return fs::path(g->home_folder) / "material_editor";
}

editor::MaterialEditor& instance()
{
    if (!editor_instance) {
        editor::EditorConfig cfg;
        cfg.bundle_dir = bundleDir();
        cfg.asset_paths = { fs::path(g->assets_folder) };
        cfg.export_path = fs::path(g->resources_folder) / "shaders";
        cfg.own_window = true;
        cfg.host_window = g->window->getGLFWwindow();
        cfg.vsync = false;      // Swaps would wait for each other's vsync
        cfg.max_fps = 60;
        editor_instance = editor::MaterialEditor::create(cfg);
        editor_instance->on_compiled = [](sgm::Result const& r, editor::MaterialEditor::ShadersPtr shaders) {
            if (!on_compiled_lua.valid())
                return;
            sol::state& lua = g->lua();
            sol::table uniforms = lua.create_table();
            for (auto const& p : r.params)
                uniforms[p.name] = p.uniform;
            for (auto const& t : r.textures)
                uniforms[t.name] = t.uniform;
            auto const res = on_compiled_lua(r.name, shaders, uniforms);
            if (!res.valid()) {
                sol::error const err = res;
                LOG_CTX_ERR("material_editor_on_compiled", err.what());
            }
        };
    }
    return *editor_instance;
}

// Name in material_editor/materials/ (".sgm" optional), or a path
fs::path materialPath(std::string const& name)
{
    fs::path p(std::u8string(name.begin(), name.end()));
    if (!p.has_extension())
        p += ".sgm";
    std::error_code ec;
    if (p.is_absolute() || fs::is_regular_file(p, ec))
        return p;
    return bundleDir() / "materials" / p;
}

} // namespace

void material_editor_setup_lua(sol::state& lua)
{
    // C++ functions return true on error, like the other Summergasm commands
    lua["material_editor"] = [](sol::optional<std::string> name) {
        editor::MaterialEditor& ed = instance();
        if (!name) {
            fs::path const def = bundleDir() / "materials" / "card_burn.sgm";
            return !ed.open(ed.currentFile().empty() ? def : ed.currentFile());
        }
        fs::path const p = materialPath(*name);
        if (!ed.open(p)) {
            LOG_CTX_ERR("material_editor", "can't open " + p.string());
            return true;
        }
        return false;
    };
    lua["material_editor_new"] = [](std::string const& name, sol::optional<std::string> tmpl) {
        editor::MaterialEditor& ed = instance();
        fs::path p(std::u8string(name.begin(), name.end()));
        if (!p.is_absolute() && !p.has_parent_path())
            p = bundleDir() / "materials" / p;
        if (!ed.newMaterial(p, tmpl.value_or("blank"))) {
            LOG_CTX_ERR("material_editor_new", "can't create " + p.string() + " (exists already?)");
            return true;
        }
        return false;
    };
    lua["material_editor_on_compiled"] = [](sol::optional<sol::protected_function> f) {
        on_compiled_lua = f ? *f : sol::protected_function();
    };
    lua["material_editor_close"] = []() {
        if (editor_instance)
            editor_instance->close();
    };
}

void material_editor_update()
{
    if (editor_instance && editor_instance->isOpen())
        editor_instance->update();
}

void material_editor_free()
{
    if (editor_instance)
        editor_instance->close();
    editor_instance.reset();
    on_compiled_lua = sol::protected_function();
}
