// Standalone material editor.
//
//   MaterialEditor.exe [file.sgm] [--modules <dir>]...      editor window
//   MaterialEditor.exe --compile <file.sgm> [-o <out.frag>] [--modules <dir>]...
//                                                           headless compile (exit code 1 on errors)
//   MaterialEditor.exe --selftest [-o <out.frag>]           compiles every node & option
//   MaterialEditor.exe --doc [-o <out.md>]                  markdown reference of the nodes

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <Windows.h>

#include "editor/MaterialEditor.hpp"
#include "sgm/Compiler.hpp"

#include <SSS/GL/Window.hpp>

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace fs = std::filesystem;

// Laptops with a dedicated GPU: ask for it
extern "C" {
    __declspec(dllexport) unsigned long NvOptimusEnablement = 1;
    __declspec(dllexport) int AmdPowerXpressRequestHighPerformance = 1;
}

namespace {

fs::path exeDir()
{
    wchar_t buf[MAX_PATH] = {};
    GetModuleFileNameW(nullptr, buf, MAX_PATH);
    return fs::path(buf).parent_path();
}

bool writeText(fs::path const& p, std::string const& text)
{
    std::ofstream f(p, std::ios::binary);
    f << text;
    return static_cast<bool>(f);
}

int compileCommand(fs::path const& file, fs::path out, editor::EditorConfig const& cfg)
{
    sgm::CompileOptions opts = editor::MaterialEditor::compileOptions(cfg);
    sgm::Result r = sgm::compileFile(file, opts);
    std::cerr << r.diagnosticsText();
    if (!r.ok) {
        std::cerr << r.errorCount() << " error(s)\n";
        return 1;
    }
    if (r.is_module) {
        std::cerr << "module OK\n";
        return 0;
    }
    if (out.empty())
        out = file.parent_path() / (r.name + ".frag");
    fs::path vert = out;
    vert.replace_extension(".vert");
    if (!writeText(out, r.fragment_source) || !writeText(vert, r.vertex_source)) {
        std::cerr << "can't write " << out.string() << "\n";
        return 1;
    }
    std::cerr << "wrote " << out.string() << " & " << vert.filename().string() << " (" << r.params.size()
        << " params, " << r.textures.size() << " textures)\n";
    for (auto const& p : r.params) {
        std::cerr << "  param " << sgm::typeName(p.type) << " " << p.name << " -> " << p.uniform << " = (";
        for (int i = 0; i < std::max(1, sgm::width(p.type)); ++i)
            std::cerr << (i ? ", " : "") << p.def[i];
        std::cerr << ")";
        if (p.has_range)
            std::cerr << " range(" << p.min << ", " << p.max << ")";
        std::cerr << "\n";
    }
    for (auto const& t : r.textures)
        std::cerr << "  texture " << t.name << " -> " << t.uniform << " = \"" << t.file << "\"\n";
    return 0;
}

} // namespace

int main(int argc, char** argv) try
{
    editor::EditorConfig cfg;
    cfg.standalone = true;
    cfg.vsync = true;
    cfg.max_fps = 0;
    cfg.bundle_dir = editor::MaterialEditor::findBundleDir(exeDir());
    if (cfg.bundle_dir.empty())
        cfg.bundle_dir = editor::MaterialEditor::findBundleDir(fs::current_path());

    std::string mode;
    fs::path file, out;
    for (int i = 1; i < argc; ++i) {
        std::string const a = argv[i];
        if ((a == "--modules" || a == "-m") && i + 1 < argc)
            cfg.module_paths.emplace_back(fs::path(argv[++i]));
        else if ((a == "-o" || a == "--out") && i + 1 < argc)
            out = fs::path(argv[++i]);
        else if (a == "--compile" || a == "--selftest" || a == "--doc")
            mode = a;
        else if (a == "--bundle" && i + 1 < argc)
            cfg.bundle_dir = fs::path(argv[++i]);
        else if (a == "-h" || a == "--help") {
            std::cout << "MaterialEditor [file.sgm] [--modules dir]...\n"
                         "MaterialEditor --compile file.sgm [-o out.frag] [--modules dir]...\n"
                         "MaterialEditor --selftest [-o out.frag]\n"
                         "MaterialEditor --doc [-o out.md]\n";
            return 0;
        }
        else
            file = fs::path(a);
    }

    if (mode == "--compile") {
        if (file.empty()) {
            std::cerr << "--compile needs a .sgm file\n";
            return 2;
        }
        return compileCommand(file, out, cfg);
    }
    if (mode == "--selftest") {
        sgm::CompileOptions opts = editor::MaterialEditor::compileOptions(cfg);
        std::string const src = sgm::selfTestSource();
        sgm::Result r = sgm::compile(src, "selftest.sgm", opts);
        std::cerr << r.diagnosticsText();
        if (out.empty())
            out = "selftest.frag";
        writeText(out, r.fragment_source);
        fs::path sgm_out = out;
        sgm_out.replace_extension(".sgm");
        writeText(sgm_out, src);
        std::cerr << (r.ok ? "self test compiled: " : "self test FAILED: ") << out.string() << "\n";
        return r.ok ? 0 : 1;
    }
    if (mode == "--doc") {
        std::string const md = sgm::nodeReference();
        if (out.empty())
            std::cout << md;
        else
            writeText(out, md);
        return 0;
    }

    // Editor window. glad is linked statically: SSS::GL loads this module's functions.
    SSS_GL_EXPOSE_OPENGL;
    std::unique_ptr<editor::MaterialEditor> ed = editor::MaterialEditor::create(cfg);
    if (!file.empty())
        ed->open(file);
    ed->update();   // Creates the window
    while (ed->isOpen()) {
        SSS::GL::pollEverything();
        ed->update();
    }
    ed.reset();
    return 0;
}
CATCH_AND_LOG_FUNC_EXC
