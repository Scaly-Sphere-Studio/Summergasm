#pragma once

// Offscreen preview of a material: multisampled framebuffer, background,
// orbit camera & one mesh. All GL objects belong to the current context.

#include "editor/PreviewMeshes.hpp"
#include "sgm/Compiler.hpp"

#include <glm/glm.hpp>

#include <map>
#include <string>

namespace editor {

struct OrbitCamera {
    float yaw{ 0.0f };          // Radians, around +Y
    float pitch{ 0.15f };
    float distance{ 3.4f };
    glm::vec3 target{ 0.f };
    float fov{ 40.f };          // Degrees

    glm::vec3 position() const;
    glm::mat4 view() const;
    void orbit(float dx, float dy);
    void pan(float dx, float dy);
    void zoom(float steps);
};

// Linked program with its uniform locations
class MaterialProgram {
public:
    MaterialProgram() = default;
    ~MaterialProgram();
    MaterialProgram(MaterialProgram const&) = delete;
    MaterialProgram& operator=(MaterialProgram const&) = delete;

    // Compiles & links. Returns false with the driver logs in 'log'.
    bool build(std::string const& vertex, std::string const& fragment, std::string& log);
    void release();
    bool valid() const noexcept { return _id != 0; }
    unsigned id() const noexcept { return _id; }
    int location(std::string const& name);

private:
    unsigned _id{ 0 };
    std::map<std::string, int> _locations;
};

enum class Background { Checker, Dark, Grey, White };

struct PreviewState {
    sgm::Settings settings;
    float time{ 0.f };
    glm::vec3 light_dir{ 0.45f, 0.75f, 0.55f };
    glm::vec3 light_color{ 1.f };
    glm::vec3 ambient{ 0.25f };
    Background background{ Background::Checker };
    float object_random{ 0.5f };
    float spin{ 0.f };          // Model rotation around Y (radians)
};

class PreviewRenderer {
public:
    PreviewRenderer();
    ~PreviewRenderer();
    PreviewRenderer(PreviewRenderer const&) = delete;
    PreviewRenderer& operator=(PreviewRenderer const&) = delete;

    // Renders into the offscreen target (resized to w x h). Uniforms of the
    // params & textures must be set by 'bind_material' on the program in use.
    template <class BindFn>
    void render(int w, int h, MaterialProgram* program, GpuMesh const& mesh, OrbitCamera const& cam,
        PreviewState const& state, BindFn&& bind_material)
    {
        if (!_begin(w, h, state))
            return;
        if (program && program->valid() && mesh.valid()) {
            _setupMaterial(*program, cam, state);
            bind_material(*program);
            mesh.draw();
        }
        _end();
    }

    // Color texture of the last render (GL_TEXTURE_2D), for ImGui::Image
    unsigned texture() const noexcept { return _resolve_tex; }
    int width() const noexcept { return _w; }
    int height() const noexcept { return _h; }

private:
    int _w{ 0 }, _h{ 0 };
    unsigned _msaa_fbo{ 0 }, _msaa_color{ 0 }, _msaa_depth{ 0 };
    unsigned _resolve_fbo{ 0 }, _resolve_tex{ 0 };
    unsigned _bg_program{ 0 }, _bg_vao{ 0 };
    int _samples{ 4 };

    bool _begin(int w, int h, PreviewState const& state);
    void _setupMaterial(MaterialProgram& program, OrbitCamera const& cam, PreviewState const& state);
    void _end();
    void _resize(int w, int h);
    void _releaseTargets();
};

} // namespace editor
