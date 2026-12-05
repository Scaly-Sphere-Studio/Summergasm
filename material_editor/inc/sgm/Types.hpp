#pragma once

// Core value types & diagnostics of the SGM material language.
// Pure C++20, no dependency: the compiler core can move to any project.

#include <string>
#include <vector>

namespace sgm {

// Types of the language. color is an alias of vec3 (vec4 with alpha)
enum class Type {
    Error,      // Already reported: silences cascading errors
    Void,
    Bool,
    Int,
    Float,
    Vec2,
    Vec3,
    Vec4,
    Texture,    // sampler2DArray (SSS::GL textures are 2D arrays)
};

// Number of components: 1 for scalars, 2-4 for vectors, 0 otherwise
int width(Type type) noexcept;
// Float / vecN of the given width (1: float)
Type vecType(int width) noexcept;
bool isNumeric(Type type) noexcept;     // int, float, vecN
bool isFloatLike(Type type) noexcept;   // float, vecN
// GLSL spelling of the type
char const* glslName(Type type) noexcept;
// Language spelling of the type
char const* typeName(Type type) noexcept;
// Parses a type name ("float", "color", ...). Returns false if unknown.
bool parseType(std::string const& name, Type& type) noexcept;

// Position in a source file. line & col start at 1.
struct SourceLoc {
    int line{ 0 };
    int col{ 0 };
    int offset{ 0 };
};

struct Diagnostic {
    std::string file;                   // Display path of the file
    SourceLoc loc;
    std::string message;
    std::vector<std::string> chain;     // "imported from" locations, innermost first
    bool warning{ false };

    // "file:line:col: error: message (imported from a.sgm:3)"
    std::string format() const;
};

} // namespace sgm
