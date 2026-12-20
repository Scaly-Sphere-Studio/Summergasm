#pragma once

#include "includes.hpp"

#include <array>

// Ground of the pétanque court, authoritative on the CPU (the physics reads
// it every substep, see PetanqueSim): a grid of cells over the court, each
// with a mix of materials, a height and a disturbance (dug up, trampled).
// The height is the court's relief (elevation: lasting hills & hollows, see
// addElevationNoise) plus the marks of the throws (craters, which heal).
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

    // Scuffed ground (e.g. trodden by the players around the throwing
    // circle): a patch over the materials, seen only (the balls don't feel
    // it), with no clear outline: its edge frays with a noise, holes &
    // blotches inside, streaks dragged by the feet. Only the texture: the
    // cells (materials, heights) & the grass blades are untouched. One at a
    // time, moved or cleared at will (court coordinates: not turned with the
    // court).
    struct Scuff {
        glm::vec2 center{ 1.f, 0.f };
        // Mean radius (meters)
        float radius{ 0.42f };
        // Share of the radius the edge wanders in & out
        float fray{ 0.35f };
        // Share of the (frayed) radius fading out
        float feather{ 0.45f };
        // Opacity at its densest (0-1)
        float strength{ 0.85f };
        // Holes & blotches inside (0: even)
        float patchiness{ 0.55f };
        // Streaks: strength (0: none), across the streaks per meter, &
        // direction (radians, 0: along x, the throwing line)
        float scratches{ 0.6f };
        float scratch_scale{ 28.f };
        float angle{ 0.f };
        // Look: grain between color_a & color_b (sRGB 0-1), unless a texture
        // is set (setScuffTexture)
        glm::vec3 color_a{ 0.66f, 0.55f, 0.43f };
        glm::vec3 color_b{ 0.47f, 0.37f, 0.27f };
        // Shape of the noises (a new one: another patch)
        uint32_t seed{ 1 };
        // Fully scuffed within this radius (meters, e.g. the throwing
        // circle's inside), whatever the noises
        float core_radius{ 0.3f };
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
        ~TerrainMap();

        TerrainMap(TerrainMap const&) = delete;
        TerrainMap& operator=(TerrainMap const&) = delete;

        inline int getCellsX() const noexcept { return _cells_x; };
        inline int getCellsY() const noexcept { return _cells_y; };
        inline float getSizeX() const noexcept { return _size_x; };
        inline float getSizeY() const noexcept { return _size_y; };
        // Bumped by every change of the materials' layout (fill, paint*,
        // turn): what's drawn from it (e.g. GrassField) rebuilds then
        inline uint32_t getRevision() const noexcept { return _revision; };

        // Material table (id: MaterialId). Changing one recomposes the look.
        Material const& getMaterial(int id) const;
        void setMaterial(int id, Material const& material);

        // Queries, bilinear between the cells' centers (clamped to the court)
        GroundSample sample(float x, float y) const;
        // Ground height: elevation + marks
        float height(float x, float y) const;
        // The relief alone (no marks)
        float elevation(float x, float y) const;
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
        // Materials read from an image (scaled over the whole court, its top
        // row the far side, +y): each pixel is the material whose color
        // (colors, sRGB 0-1, by MaterialId) is nearest, the edges then
        // softened over blur cells. false (nothing painted) while the
        // image's pixels aren't loaded yet: try again next frame.
        bool paintImage(SSS::GL::Texture::Shared const& image,
            std::array<glm::vec3, MaterialCount> const& colors, int blur);
        // Dent of depth (meters) & radius, with a raised rim (share of the
        // depth), the ground disturbed around it. display_only: only seen
        // (the look & the heights texture), not felt by the balls: a fresh
        // dent shown as the ball lands, while the ball is still in it (see
        // PetanqueSim's craters). Stamped again with -depth to take it back.
        void stampCrater(float x, float y, float radius, float depth, float rim, bool display_only = false);
        // The ground as seen: height() plus the display-only dents
        float displayHeight(float x, float y) const;
        // Disturbance added in a disc (fading out to its edge)
        void disturb(float x, float y, float radius, float amount);
        // The court turned 180 degrees (players switching ends): materials,
        // heights & disturbance
        void turn();
        // Marks (craters) back to flat, disturbance cleared: the elevation stays
        void resetHeight();
        // Smudges the band x0-x1 (court meters, the whole width): marks &
        // disturbance blurred over radius (meters) & scaled by keep (0-1),
        // the elevation untouched
        void rake(float x0, float x1, float radius, float keep);
        // Disturbance & marks heal toward rest at rate (per second): the
        // elevation stays
        void relax(float rate, float dt);

        // Elevation (the court's relief, meters), cleared by fill only
        // Adds hills & hollows: fbm noise of octaves, the first one scale
        // bumps per meter, each next one twice finer & roughness (0-1) as
        // strong. Peaks reach about +- amplitude; the court's average stays.
        void addElevationNoise(float amplitude, float scale, uint32_t seed, int octaves, float roughness);
        // Adds a tilt: rise (meters per meter) along x & y, centered on the court
        void addElevationTilt(float rise_x, float rise_y);
        // Levels a disc to its center's elevation (e.g. the throwing circle),
        // blending back to the relief over feather meters past radius
        void flattenElevation(float x, float y, float radius, float feather);
        // Adds the elevation of a grey image stretched over the court (its
        // top row the far side, +y): black -amplitude, mid grey 0, white
        // +amplitude, bilinear. false (nothing added) while the image's
        // pixels aren't loaded yet: try again next frame.
        bool addElevationImage(SSS::GL::Texture::Shared const& image, float amplitude);
        void clearElevation();
        // Lowest & highest elevation over the court
        inline glm::vec2 getElevationRange() const noexcept { return _elevation_range; };

        // The ground's state (cells, & what's pending to redraw), saved then
        // put back: a trial run (PetanqueSim::ghostThrow) leaves no trace.
        // Not for elevation edits nor turn() in between.
        struct Snapshot;
        Snapshot snapshot() const;
        void restore(Snapshot const& snapshot);

        // Heights, one texel per cell (GL_RG32F: r the height, elevation +
        // marks, g the elevation alone), rows from the far side like the
        // look's texture, linear filtered: sampled at uv as height() &
        // elevation() at that point. Uploaded by update(); 0 before the
        // first one.
        inline GLuint getHeightTexture() const noexcept { return _height_texture; };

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
        // The scuffed patch (see Scuff): set (or moved, the old one gone),
        // cleared
        void setScuff(Scuff const& scuff);
        void clearScuff();
        inline bool hasScuff() const noexcept { return _has_scuff; };
        inline Scuff const& getScuff() const noexcept { return _scuff; };
        // An image for the scuff instead of its grain (its alpha thins the
        // patch out): tile > 0 tiled every tile meters, else stretched over
        // the patch (turned by its angle). nullptr: back to the grain.
        void setScuffTexture(SSS::GL::Texture::Shared texture, float tile);

    private:
        struct Cell {
            std::array<uint8_t, MaterialCount> w{};
            // Marks (craters), healing
            float height{ 0.f };
            float disturb{ 0.f };
            // Relief, lasting
            float elevation{ 0.f };
            // Display-only dents & their disturbance (see stampCrater)
            float fresh{ 0.f };
            float fresh_disturb{ 0.f };
            float total() const noexcept { return elevation + height; };
            float shown() const noexcept { return elevation + height + fresh; };
        };
        // The look's queries: with the display-only dents
        glm::vec2 _displayGradient(float x, float y) const;
        float _displayDisturbance(float x, float y) const;
        int _cells_x, _cells_y;
        float _size_x, _size_y;
        int _scale;
        uint32_t _revision{ 0 };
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
        // Heights texture, uploaded when a height may have changed
        GLuint _height_texture{ 0 };
        bool _heights_dirty{ true };
        std::vector<glm::vec2> _heights;
        void _uploadHeights();
        glm::vec2 _elevation_range{ 0.f };
        void _elevationChanged();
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

        Scuff _scuff;
        bool _has_scuff{ false };
        Swatch _scuff_swatch;
        // Half the side of the square the scuff can reach (meters)
        float _scuffReach() const noexcept;
        // The scuff's body at (dx, dy) from its center (0-1: the frayed
        // disc, before its holes), its edge & distance (in radii) out
        float _scuffBody(float dx, float dy, float& edge, float& d) const;
        void _markScuffDirty();
        // color with the scuff over it at (x, y) (fine & smooth: the texel's grain noises)
        glm::vec3 _applyScuff(float x, float y, float fine, float smooth, glm::vec3 const& color) const;

        Cell& _cell(int i, int j) { return _cells[static_cast<size_t>(j) * _cells_x + i]; };
        Cell const& _cell(int i, int j) const { return _cells[static_cast<size_t>(j) * _cells_x + i]; };
        // Cell coordinates (continuous, cell centers at integers + 0.5) of a point
        glm::vec2 _toCell(float x, float y) const;
        // Bilinear corners & weights of a point
        struct Bilinear { int i0, j0, i1, j1; float fx, fy; };
        Bilinear _bilinear(float x, float y) const;
    };

    struct TerrainMap::Snapshot {
        std::vector<Cell> cells;
        uint32_t revision{ 0 };
        int dirty_x0{ 0 }, dirty_y0{ 0 }, dirty_x1{ 0 }, dirty_y1{ 0 };
        bool heights_dirty{ false };
    };
}
