#pragma once

#include "includes.hpp"
#include "SceneRenderer.hpp"
#include "Petanque/TerrainMap.hpp"

#include <chrono>
#include <filesystem>
#include <unordered_map>

// Grass blades over the grass patches of a TerrainMap, drawn by the
// SceneRenderers they're attached to (see SceneDrawable): cartoon blades,
// instanced, shaped & colored by resources/shaders/petanque_grass.vert &
// .frag (hot reloaded when edited).
//
// Spawn mask: a value 0-1 per terrain cell, 0 off the grass, rising from the
// patch's edge to 1 at edge_fade meters inside it (blades thin out & shorten
// toward the edge, so they grow in the patch's center). The court's borders
// (the planks) are not an edge: a patch touching one keeps its blades up to
// border_margin from it. None on the bare spot (setBareSpot: the throwing
// circle). Rebuilt whenever the terrain's materials change
// (TerrainMap::getRevision) or the bare spot moves.
//
// Trail: a texture over the court (same layout as the terrain's: u along x,
// its top row the far side), RG the direction the blades are pushed (court
// x, y, * 0.5 + 0.5), B how much they lie down (0-1). Balls on the ground
// stamp it (stampBall, each frame), it fades back at trail_recover per
// second, and the blades read it to lie down along it.
namespace Petanque {

    class GrassField : public SceneDrawable, public std::enable_shared_from_this<GrassField> {
    private:
        explicit GrassField(TerrainMap::Shared terrain);

    public:
        using Shared = std::shared_ptr<GrassField>;
        static Shared create(TerrainMap::Shared terrain);
        ~GrassField();

        GrassField(GrassField const&) = delete;
        GrassField& operator=(GrassField const&) = delete;

        // Tunables (lengths in meters, angles in radians, colors sRGB 0-1).
        // Spawn fields apply at the next rebuild (rebuild() or a terrain
        // change), the look ones at once.
        struct Params {
            // Spawn
            float density{ 2600.f };        // blades per square meter, at mask 1
            int max_blades{ 120000 };
            float edge_fade{ 0.22f };       // mask 0 -> 1 over this distance inside the patch
            float edge_noise{ 0.08f };      // the edge wobbles by this much (tufts)
            float border_margin{ 0.012f };  // closest to the planks
            float grass_threshold{ 0.5f };  // grass weight of a cell in the patch
            float height_min{ 0.045f };
            float height_max{ 0.09f };
            float edge_height{ 0.45f };     // share of the height at mask 0
            float width{ 0.010f };          // at the root
            // Clumps: the height varies by +- clump_height (share) & the
            // color by patches, clump_scale per meter
            float clump_scale{ 6.f };
            float clump_height{ 0.35f };
            // Uneven patches: a broader noise (patch_scale per meter) thins
            // the blades out (patch_holes 0-1: bare spots) & varies their
            // height by +- patch_height (share)
            float patch_scale{ 2.2f };
            float patch_holes{ 0.6f };
            float patch_height{ 0.3f };
            uint32_t seed{ 1 };
            // Shape & motion
            float bend{ 0.5f };            // natural curve (random up to this)
            float face_camera{ 0.7f };      // 0: random facing, 1: all facing the camera
            float lay_angle{ 1.35f };       // tilt when fully laid down
            float wind_strength{ 0.12f };
            float wind_speed{ 1.3f };
            float wind_scale{ 0.9f };       // gusts per meter
            glm::vec2 wind_dir{ 0.8f, 0.6f };
            // Look: a round brush stroke per blade (rounded tip), one of
            // colors jittered per blade (color_jitter: brightness & warmth),
            // darker toward the base (base_dark: brightness at the root, up
            // to base_height of the blade). Flattened blades get flat_tint
            // (lighter: a mowed stripe).
            std::array<glm::vec3, 3> colors{ glm::vec3{ 0.30f, 0.62f, 0.20f },
                glm::vec3{ 0.36f, 0.70f, 0.22f }, glm::vec3{ 0.27f, 0.56f, 0.24f } };
            float color_jitter{ 0.14f };
            float base_dark{ 0.55f };
            float base_height{ 0.6f };
            glm::vec3 flat_tint{ 0.70f, 0.84f, 0.40f };
            float flat_tint_amount{ 0.35f };
            // Blades under a ball on the ground fade out (dithered) within
            // fade_radius of its radius, gone at fade_inner of it
            float fade_radius{ 1.1f };
            float fade_inner{ 0.6f };
            // Trail
            float trail_res{ 64.f };        // texels per meter
            float trail_radius{ 1.05f };    // share of the ball's radius
            float trail_recover{ 0.05f };   // per second (0: stays down)
            float trail_spread{ 0.45f };    // blades pushed aside from the path
        } params;

        // Look: draws into each renderer (both views of the court)
        void attach(SceneRenderer& renderer);
        void detach(SceneRenderer& renderer);
        bool visible{ true };
        // World units per meter: world = ((x - size_x / 2) * S, z * S, -y * S)
        float world_scale{ 100.f };

        // Each frame, from the scene's script: rebuilds if the terrain
        // changed, the trail recovers & is uploaded
        void update(float dt);
        // Spawn again now (after changing spawn params)
        void rebuild();

        // A ball this frame, at (x, y) with radius: on the ground, it lays
        // the blades under it down along its motion since its last stamp
        // (pushed outward from it when it doesn't move); off the ground (in
        // the hand, flying), it's forgotten until it lands
        void stampBall(int id, float x, float y, float radius, bool grounded);
        void forgetBall(int id);
        void clearTrail();
        // The court turned 180 degrees (see TerrainMap::turn): the trail too
        void turnTrail();
        // No blades within radius of (x, y) (court meters, its edge wobbling
        // by edge_noise), e.g. the throwing circle: set again to move it.
        // Applied at the next update().
        void setBareSpot(float x, float y, float radius);
        void clearBareSpot();

        inline int getBladeCount() const noexcept { return static_cast<int>(_blades.size()); };
        // Spawn mask (one texel per terrain cell, grey) & trail, to look at
        inline SSS::GL::Texture::Shared getMaskTexture() const noexcept { return _mask_texture; };
        inline SSS::GL::Texture::Shared getTrailTexture() const noexcept { return _trail_texture; };
        // Spawn mask at a point (0-1)
        float mask(float x, float y) const;
        // How much the blades lie down at a point (0-1)
        float trailAmount(float x, float y) const;

        void drawScene(glm::mat4 const& vp, glm::mat4 const& view, glm::ivec4 const& viewport) override;

    private:
        TerrainMap::Shared _terrain;
        uint32_t _revision{ 0 };
        bool _built{ false };
        // Bare spot: x, y, radius (radius 0: none), & blades to spawn again
        glm::vec3 _bare{ 0.f };
        bool _respawn{ false };

        // Per blade (instance attributes): court x, y, height, random 0-1;
        // facing angle, width, curve, color index
        struct Blade {
            glm::vec4 a;
            glm::vec4 b;
        };
        std::vector<Blade> _blades;
        bool _blades_dirty{ false };

        // Mask, per terrain cell
        std::vector<float> _mask;
        SSS::GL::Texture::Shared _mask_texture;
        void _buildMask();
        void _spawn();

        // Trail: direction (court x, y) & amount per texel, rows from the far side
        int _trail_w{ 0 }, _trail_h{ 0 };
        std::vector<glm::vec3> _trail;
        std::vector<SSS::RGBA32> _trail_pixels;
        SSS::GL::Texture::Shared _trail_texture;
        bool _trail_dirty{ true };
        bool _trail_any{ false };
        float _recover_t{ 0.f };
        std::unordered_map<int, glm::vec2> _last_pos;
        // Balls on the ground this frame: x, y, radius (the blades under fade)
        std::unordered_map<int, glm::vec3> _balls;
        void _allocTrail();
        // Lays the blades down in a capsule from a to b (direction dir, an
        // outward push when zero)
        void _stamp(glm::vec2 a, glm::vec2 b, float radius);

        // GL (created at the first draw)
        GLuint _vao{ 0 }, _vbo{ 0 };
        size_t _vbo_capacity{ 0 };
        SSS::GL::Shaders::Shared _shaders;
        std::filesystem::file_time_type _vert_time, _frag_time;
        std::chrono::steady_clock::time_point _last_check;
        std::chrono::steady_clock::time_point const _start{ std::chrono::steady_clock::now() };
        bool _updateShaders();
    };
}
