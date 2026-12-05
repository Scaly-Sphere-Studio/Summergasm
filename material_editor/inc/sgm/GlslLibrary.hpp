#pragma once

// GLSL helper functions used by the nodes. Only the helpers reached by a
// material are emitted in its shader, after their dependencies.

#include <map>
#include <string>
#include <vector>

namespace sgm {

struct GlslHelper {
    std::string code;
    std::vector<std::string> deps;
};

// Static helpers, by name. Generic helpers (written with $T) are already
// expanded to their float, vec2, vec3 & vec4 overloads.
std::map<std::string, GlslHelper> const& glslHelpers();

// Varyings, uniforms & output struct shared by every generated fragment shader
extern char const* const fragment_prelude;
// Vertex shader matching the fragment prelude (attributes 0-3: pos, normal, uv, tangent)
extern char const* const vertex_shader;

} // namespace sgm
