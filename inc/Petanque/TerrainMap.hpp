#pragma once

#include "includes.hpp"

#include <array>

// Ground of the pétanque court, authoritative on the CPU (the physics reads
// it every substep, see PetanqueSim): a grid of cells over the court, each
// with a mix of materials, a height and a disturbance (dug up, trampled).
// Its look is composed on the CPU too, into a texture uploaded when it
// changed (update()), drawn on the court's ground plane.
//
// Court coordinates, in meters: x along the length, from 0 (the throwing
// circle's end) to size_x; y across, from -size_y / 2 to size_y / 2. The
// texture's top row is the far side (+y), its left column x = 0.
namespace Petanque {

    // Material ids
    enum MaterialId : int { Gravel = 0, Sand = 1, Dirt = 2, Grass = 3, MaterialCount = 4 };

    // How a material plays & looks. All tweakable from Lua.
    struct Material {
        std::string name;
        // Rolling resistance: deceleration = roll_friction * g
        float roll_friction{ 0.06f };
        // Viscous drag (1/s): deceleration = drag * speed (sinking in sand)
        float drag{ 0.1f };
        // Vertical bounce when a ball lands (share of the vertical speed kept)
        float restitution{ 0.3f };
        // Share of the horizontal speed lost when a ball lands
        float absorb{ 0.25f };
        // Random heading kicks while rolling (radians per sqrt(meter))
        float deflection{ 0.02f };
        // Crater depth (meters) dug per joule of landing
        float softness{ 0.0015f };
        // Extra roll_friction per unit of disturbance
        float disturb_gain{ 0.04f };
        // Steering authority while rolling on it (see PetanqueSim::steer)
        float grip{ 1.f };
        // Look: grain between color_a & color_b (sRGB 0-1), grain: 0 smooth
        // blotches, 1 fine speckles
        glm::vec3 color_a{ 0.5f };
        glm::vec3 color_b{ 0.4f };
        float grain{ 0.5f };
    };

    // Material properties blended at a point, with the ground's state there
    struct GroundSample {
        Material props;
        float height{ 0.f };
        glm::vec2 gradient{ 0.f };
        float disturb{ 0.f };
    };

    class TerrainMap {
    private:
        TerrainMap(int cells_x, int cells_y, float size_x, float size_y, int display_scale);

    public:
        using Shared = std::shared_ptr<TerrainMap>;
        // cells_x * cells_y cells over size_x * size_y meters, the texture
        // display_scale texels per cell
        static Shared create(int cells_x, int cells_y, float size_x, float size_y, int display_scale);

        TerrainMap(TerrainMap const&) = delete;
        TerrainMap& operator=(TerrainMap const&) = delete;

        inline int getCellsX() const noexcept { return _cells_x; };
        inline int getCellsY() const noexcept { return _cells_y; };
        inline float getSizeX() const noexcept { return _size_x; };
        inline float getSizeY() const noexcept { return _size_y; };

        // Material table (id: MaterialId). Changing one recomposes the look.
        Material const& getMaterial(int id) const;
        void setMaterial(int id, Material const& material);

        // Queries, bilinear between the cells' centers (clamped to the court)
        GroundSample sample(float x, float y) const;
        float height(float x, float y) const;
        // Slope (dh/dx, dh/dy)
        glm::vec2 gradient(float x, float y) const;
        // Weights of the 4 materials (sum 1)
        glm::vec4 weights(float x, float y) const;
        // Material with the most weight
        int dominant(float x, float y) const;
        float disturbance(float x, float y) const;

        // Edits (court meters)
        // The whole court of one material, flat, untouched
        void fill(int id);
        // Shifts the weights toward a material in a disc: strength 0-1 at
        // its center, feather: share of the radius fading out
        void paintCircle(int id, float x, float y, float radius, float strength, float feather);
        // Shifts the weights toward a material in a rectangle (court meters),
        // fading out over feather meters inside its edges
        void paintRect(int id, float x0, float y0, float x1, float y1, float strength, float feather);
        // Patches of a material where a value noise (scale: patches per
        // meter) is over threshold (0-1), soft edges
        void paintNoise(int id, float threshold, float scale, uint32_t seed);
        // Dent of depth (meters) & radius, with a raised rim (share of the
        // depth), the ground disturbed around it
        void stampCrater(float x, float y, float radius, float depth, float rim);
        // Disturbance added in a disc (fading out to its edge)
        void disturb(float x, float y, float radius, float amount);
        // Heights back to flat, disturbance cleared
        void resetHeight();
        // Disturbance & heights heal toward rest at rate (per second)
        void relax(float rate, float dt);

        // Look
        // Texture of the ground: GL.Plane.new(terrain.texture)
        inline SSS::GL::Texture::Shared getTexture() const noexcept { return _texture; };
        // Recomposes what changed and uploads it. Call once per frame, from
        // the GL thread (the scene's script).
        void update();
        // Light direction for the height shading (court x, y; z up)
        glm::vec3 light_dir{ -0.5f, 0.6f, 0.62f };
        // Time the last update() took (milliseconds), to watch its cost
        inline float getUpdateMs() const noexcept { return _update_ms; };
        // Strength of the slope shading & of the disturbance darkening
        float height_shade{ 2.2f };
        float disturb_shade{ 0.35f };
        // A custom image for a material (its CPU pixels, tiled over the
        // court every tile meters) instead of the procedural grain. nullptr:
        // back to the grain. Read once loaded (see update()).
        void setSwatch(int id, SSS::GL::Texture::Shared texture, float tile);

    private:
        struct Cell {
            std::array<uint8_t, MaterialCount> w{};
            float height{ 0.f };
            float disturb{ 0.f };
        };
        int _cells_x, _cells_y;
        float _size_x, _size_y;
        int _scale;
        std::vector<Cell> _cells;
        std::array<Material, MaterialCount> _materials;

        // Texture: _cells_x * _scale by _cells_y * _scale texels
        int _tex_w, _tex_h;
        SSS::GL::Texture::Shared _texture;
        std::vector<SSS::RGBA32> _pixels;
        // Per texel noise (fine, smooth), fixed: the grain doesn't flicker
        std::vector<uint8_t> _noise_fine;
        std::vector<uint8_t> _noise_smooth;
        // Texel rect to recompose [x0, x1) x [y0, y1), empty if x0 >= x1
        int _dirty_x0{ 0 }, _dirty_y0{ 0 }, _dirty_x1{ 0 }, _dirty_y1{ 0 };
        bool _upload{ false };
        float _update_ms{ 0.f };
        void _markDirty(float x0, float y0, float x1, float y1);
        void _markAllDirty();
        void _compose(int x0, int y0, int x1, int y1);

        struct Swatch {
            SSS::GL::Texture::Shared texture;
            float tile{ 1.f };
            int w{ 0 }, h{ 0 };
            std::vector<SSS::RGBA32> pixels;
        };
        std::array<Swatch, MaterialCount> _swatches;
        // Copies the swatches' pixels once loaded, true if one just did
        bool _loadSwatches();

        Cell& _cell(int i, int j) { return _cells[static_cast<size_t>(j) * _cells_x + i]; };
        Cell const& _cell(int i, int j) const { return _cells[static_cast<size_t>(j) * _cells_x + i]; };
        // Cell coordinates (continuous, cell centers at integers + 0.5) of a point
        glm::vec2 _toCell(float x, float y) const;
        // Bilinear corners & weights of a point
        struct Bilinear { int i0, j0, i1, j1; float fx, fy; };
        Bilinear _bilinear(float x, float y) const;
    };
}
