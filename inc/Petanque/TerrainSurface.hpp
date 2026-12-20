#pragma once

#include "includes.hpp"
#include "SceneRenderer.hpp"
#include "Petanque/TerrainMap.hpp"

#include <chrono>
#include <filesystem>

// Ground of the pétanque court as a mesh following its heights (the relief &
// the craters, see TerrainMap::getHeightTexture), drawn by the SceneRenderers
// it's attached to (see SceneDrawable) instead of a flat plane: one vertex
// per cell corner, raised by the vertex shader, colored by the terrain's
// texture. Unlit, as the court's planes (their shading is in the texture).
// Shaders: resources/shaders/petanque_ground.vert & .frag (hot reloaded).
//
// Relief view (relief_view 0 -> 1, eased by the caller): the ground turns
// into a map of its relief, as a golf green read before a putt: the heights
// as a color ramp (low to high) & contour lines (the marks of the throws
// included), and a grid drifting down the relief's slopes (faster where
// it's steeper, still on flat ground; the marks' small dents ignored). It
// spreads out from relief_origin (court meters) as relief_view rises.
namespace Petanque {

    class TerrainSurface : public SceneDrawable, public std::enable_shared_from_this<TerrainSurface> {
    private:
        explicit TerrainSurface(TerrainMap::Shared terrain);

    public:
        using Shared = std::shared_ptr<TerrainSurface>;
        static Shared create(TerrainMap::Shared terrain);
        ~TerrainSurface();

        TerrainSurface(TerrainSurface const&) = delete;
        TerrainSurface& operator=(TerrainSurface const&) = delete;

        // Draws into each renderer (both views of the court)
        void attach(SceneRenderer& renderer);
        void detach(SceneRenderer& renderer);
        bool visible{ true };
        // World units per meter: world = ((x - size_x / 2) * S, z * S, -y * S)
        float world_scale{ 100.f };

        // Relief view: 0 off, 1 fully shown, spreading from relief_origin
        float relief_view{ 0.f };
        glm::vec2 relief_origin{ 1.f, 0.f };
        // Its look (meters, seconds, colors sRGB 0-1)
        struct Relief {
            // Ramp from the lowest to the highest point of the court
            std::array<glm::vec3, 5> colors{ glm::vec3{ 0.17f, 0.37f, 0.66f }, glm::vec3{ 0.25f, 0.69f, 0.63f },
                glm::vec3{ 0.61f, 0.84f, 0.35f }, glm::vec3{ 0.95f, 0.82f, 0.29f }, glm::vec3{ 0.88f, 0.38f, 0.23f } };
            // Share of the ground's own look kept under the ramp
            float ground_mix{ 0.22f };
            // Height between contour lines, their darkness
            float contour{ 0.004f };
            float contour_dark{ 0.3f };
            // Grid: spacing, line width (share of the spacing), opacity, color
            float grid{ 0.25f };
            float grid_width{ 0.06f };
            float grid_alpha{ 0.7f };
            glm::vec3 grid_color{ 1.f, 1.f, 1.f };
            // Drift downhill: meters per second per unit of slope (m/m),
            // capped at flow_max (m/s); the grid repeats its drift every
            // flow_period seconds (crossfading)
            float flow_gain{ 6.f };
            float flow_max{ 0.15f };
            float flow_period{ 1.1f };
            // Slopes under flat_slope (m/m) look flat: the grid keeps still
            float flat_slope{ 0.004f };
            // Width of the spreading edge (meters)
            float reveal_edge{ 0.8f };
        } relief;

        void drawScene(glm::mat4 const& vp, glm::mat4 const& view, glm::ivec4 const& viewport) override;

    private:
        TerrainMap::Shared _terrain;

        // GL (created at the first draw): the grid over the court
        GLuint _vao{ 0 }, _vbo{ 0 }, _ibo{ 0 };
        GLsizei _index_count{ 0 };
        void _buildMesh();
        SSS::GL::Shaders::Shared _shaders;
        std::filesystem::file_time_type _vert_time, _frag_time;
        std::chrono::steady_clock::time_point _last_check;
        std::chrono::steady_clock::time_point const _start{ std::chrono::steady_clock::now() };
        bool _updateShaders();
    };
}
