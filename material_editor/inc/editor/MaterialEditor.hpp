#pragma once

// Material editor: script editor, live preview & parameters for .sgm materials.
// One component, embeddable in any SSS::GL host (or run by the standalone app).
//
//   editor::EditorConfig cfg;
//   cfg.bundle_dir = editor::MaterialEditor::findBundleDir(SSS::PWD);
//   auto ed = editor::MaterialEditor::create(cfg);
//   ed->open("material_editor/materials/card_burn.sgm");
//   while (...) { SSS::GL::pollEverything(); ed->update(); ... }

#include "sgm/Compiler.hpp"

#include <filesystem>
#include <functional>
#include <memory>
#include <string>
#include <vector>

struct GLFWwindow;
namespace SSS::GL { class Shaders; }

namespace editor {

struct EditorConfig {
    // Folder of the bundled resources: modules/, templates/, models/, assets/,
    // third_party/FastNoiseLite.glsl (see findBundleDir)
    std::filesystem::path bundle_dir;
    // Extra folders for 'import' (the bundled modules/ are always searched last)
    std::vector<std::filesystem::path> module_paths;
    // Extra folders searched for texture files
    std::vector<std::filesystem::path> asset_paths;
    // Where "Export GLSL" writes (empty: next to the material)
    std::filesystem::path export_path;

    bool own_window{ true };        // false: draw with drawPanels() in the host's ImGui frame
    // own_window: window the ImGui context goes back to when the editor closes
    // (the host's window). Null for the standalone app.
    GLFWwindow* host_window{ nullptr };
    int width{ 1500 };
    int height{ 860 };
    bool vsync{ false };
    int max_fps{ 60 };              // own_window: frames are skipped above this rate (0: no limit)
    bool persist_settings{ true };  // Recent files & search paths in %APPDATA%
    bool standalone{ false };       // Start page & quit on close
};

class MaterialEditor {
public:
    using ShadersPtr = std::shared_ptr<SSS::GL::Shaders>;

    static std::unique_ptr<MaterialEditor> create(EditorConfig config);
    virtual ~MaterialEditor() = default;

    // Opens any .sgm file (materials or modules)
    virtual bool open(std::filesystem::path const& path) = 0;
    // Creates a material from templates/<template_name>.sgm, then opens it
    virtual bool newMaterial(std::filesystem::path const& path, std::string const& template_name = "blank") = 0;
    // own_window: frame of the editor window (context, ImGui, preview, present).
    // Call it once per host frame, after SSS::GL::pollEverything().
    virtual void update() = 0;
    // Embedded mode: draws the panels in the host's current ImGui frame
    virtual void drawPanels() = 0;
    virtual bool isOpen() const = 0;
    virtual void close() = 0;
    virtual std::filesystem::path currentFile() const = 0;
    virtual sgm::Result const& lastResult() const = 0;
    // Names of templates/*.sgm
    virtual std::vector<std::string> templateNames() const = 0;

    // Host hooks
    // After each successful compile: the result & a linked SSS::GL program
    // (shared with the host's contexts), e.g. to apply the material in a scene
    std::function<void(sgm::Result const&, ShadersPtr)> on_compiled;
    std::function<void(std::filesystem::path const&)> on_saved;

    // Looks for the bundled folder from 'start' and its parents
    // ("material_editor/" or a folder containing "third_party/FastNoiseLite.glsl")
    static std::filesystem::path findBundleDir(std::filesystem::path start);
    // Compile options for a material (bundled modules & FastNoiseLite)
    static sgm::CompileOptions compileOptions(EditorConfig const& config);
};

} // namespace editor
