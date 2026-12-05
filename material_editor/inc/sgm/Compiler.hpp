#pragma once

// SGM material compiler: .sgm source -> GLSL vertex & fragment shaders.
//
//   sgm::CompileOptions opts;
//   opts.module_paths = { "material_editor/modules" };
//   opts.fastnoise_path = "material_editor/third_party/FastNoiseLite.glsl";
//   sgm::Result r = sgm::compileFile("card_burn.sgm", opts);
//   if (r.ok) shaders->loadFromStrings(r.vertex_source, r.fragment_source);

#include "sgm/Types.hpp"

#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace sgm {

struct ParamInfo {
    std::string name;           // Display name ("progress", "burn.progress")
    std::string uniform;        // GLSL uniform name
    Type type{ Type::Float };
    float def[4]{ 0.f, 0.f, 0.f, 0.f };
    float min{ 0.f };
    float max{ 1.f };
    bool has_range{ false };
    bool is_color{ false };     // Declared as color / rgba
};

struct TextureInfo {
    std::string name;           // Display name
    std::string uniform;        // GLSL sampler name
    std::string file;           // As written in the source ("" if none)
    std::filesystem::path base_dir; // Folder of the file that declared it
};

enum class Blend { Opaque, Alpha, AlphaClip, Additive };

struct Settings {
    Blend blend{ Blend::Opaque };
    bool lit{ true };
    bool cull_back{ true };
    float alpha_clip{ 0.5f };
    std::string preview;        // Preferred preview model ("card", "sphere", "teapot.obj", ...)
};

struct Result {
    bool ok{ false };
    bool is_module{ false };    // The file is a module: nothing to render
    std::string name;
    std::vector<Diagnostic> diagnostics;
    std::string vertex_source;
    std::string fragment_source;
    std::vector<ParamInfo> params;
    std::vector<TextureInfo> textures;
    Settings settings;
    // Every file read (the material & its imports), for hot reloading
    std::vector<std::filesystem::path> dependencies;

    // All diagnostics, one per line
    std::string diagnosticsText() const;
    size_t errorCount() const;
};

struct CompileOptions {
    // Folders searched by 'import', after the folder of the importing file
    std::vector<std::filesystem::path> module_paths;
    // FastNoiseLite.glsl, inlined when a Noise node is used
    std::filesystem::path fastnoise_path;
    // Optional file reader (e.g. to use unsaved editor buffers). Default: disk.
    std::function<bool(std::filesystem::path const&, std::string&)> read_file;
};

// Compiles a material (or checks a module). 'path' is used to resolve relative
// imports & textures and in messages; it may not exist (unsaved buffer).
Result compile(std::string const& source, std::filesystem::path const& path, CompileOptions const& options);
Result compileFile(std::filesystem::path const& path, CompileOptions const& options);

// Vertex shader matching every generated fragment shader
std::string const& vertexShader();

// Markdown reference of the built-in nodes
std::string nodeReference();

// Compiles every node with each of its options (self test of the library).
// Returns the generated GLSL, and the diagnostics in 'diags'.
std::string selfTestSource();

} // namespace sgm
