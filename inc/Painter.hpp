#pragma once

#include "includes.hpp"

// Paint-to-reveal on a target texture (e.g. the pottery's hands or pot).
// The target starts hidden under a dark night tint. Each point pushed is a
// brush stamp (brush.png, its dark part) stored in an SSBO with a direction, a
// jittered color, a brush variant and an age (0: just drawn, 1: faded). Every
// frame all the points are restamped in order, so the strokes dim with age
// down to the floor and never disappear. A reveal mask (max of the stamps)
// keeps what was painted visible.
// The source of the points is free: a user stroke (see stroke) or a generator
// (see pushPoint & pushSegment), so each Painter instance is one path.
// The result is a texture (see getTexture) to show on a plane, the same size
// as the target, its alpha being the target's.
// Coordinates: uv on the target, v = 0 at the top, the same as a plane's
// texture (see setSurface).
class Painter
{
private:
    Painter(SSS::GL::Texture::Shared target, SSS::GL::Texture::Shared brush, int size,
        glm::vec3 color, float lifetime, float floor);

public:
    using Shared = std::shared_ptr<Painter>;
    // size: pixels of the target (square), lifetime: seconds until a stroke
    // reaches the floor, floor: intensity (0-1) strokes keep once faded
    static Shared create(SSS::GL::Texture::Shared target, SSS::GL::Texture::Shared brush, int size,
        glm::vec3 color, float lifetime, float floor = 0.35f);
    ~Painter();

    // Shown result: the target under the night tint, the strokes on top
    inline SSS::GL::Texture::Shared getTexture() const noexcept { return _shown; };

    // Stroke's base color (sRGB, 0-1), the jitter is applied per point
    void setColor(glm::vec3 color) noexcept { _color = color; };
    inline glm::vec3 getColor() const noexcept { return _color; };
    // Night tint of the hidden part (0-1 per channel)
    void setNightTint(glm::vec3 tint) noexcept { _night = tint; };
    // Opacity of the hidden part (0-1): 1 shows it under the night tint
    // (default), 0 makes it transparent, only the painted part showing (a
    // layer painted over what's under the plane, e.g. foam on a dish)
    void setHiddenAlpha(float alpha) noexcept { _hidden_alpha = std::clamp(alpha, 0.f, 1.f); };
    inline float getHiddenAlpha() const noexcept { return _hidden_alpha; };
    // How much the strokes' ink shows over the revealed target (0-1): 1
    // (default) the colored strokes, 0 only the target where painted (the
    // strokes just reveal it, e.g. a layer of foam)
    void setInkOpacity(float opacity) noexcept { _ink_opacity = std::clamp(opacity, 0.f, 1.f); };
    inline float getInkOpacity() const noexcept { return _ink_opacity; };
    // Silhouette clipping everything (strokes & result): where the mask's
    // alpha is over a small threshold (a see-through dish keeps its whole
    // shape). nullptr: none, the target's alpha limits the strokes.
    void setMask(SSS::GL::Texture::Shared mask) noexcept { _mask = std::move(mask); };
    // Pen state: the stamps pushed from now on erase (hide again what was
    // revealed, or what starts revealed), with the erase brush if one is
    // set (else the brush)
    void setStampErase(bool erase) noexcept { _stamp_erase = erase; };
    inline bool getStampErase() const noexcept { return _stamp_erase; };
    void setEraseBrush(SSS::GL::Texture::Shared brush) noexcept { _erase_brush = std::move(brush); };
    // Starts fully revealed (the strokes can only erase it), false by default
    void setRevealed(bool revealed) noexcept { _revealed = revealed; };
    inline bool getRevealed() const noexcept { return _revealed; };

    // Size of a stamp, in uv (fraction of the target's width)
    void setRadius(float radius) noexcept { _radius = radius; };
    inline float getRadius() const noexcept { return _radius; };
    // Distance between two stamps of a stroke, in uv
    void setSpacing(float spacing) noexcept { _spacing = spacing; };

    // Pen state, for the stamps pushed from now on (the ones already pushed
    // keep theirs), e.g. a stroke tapering off: its size (times the radius)
    // and its strength (0-1: how much it paints, ink & reveal alike). Both 1
    // by default.
    void setStampScale(float scale) noexcept { _stamp_scale = scale; };
    inline float getStampScale() const noexcept { return _stamp_scale; };
    void setStampStrength(float strength) noexcept { _stamp_strength = strength; };
    inline float getStampStrength() const noexcept { return _stamp_strength; };

    // Where the target lies in the scene: the plane's translation & scaling,
    // used to map the cursor to uv
    void setSurface(glm::vec3 translation, glm::vec3 scaling) noexcept;
    // The plane's rotation (degrees, same order as the planes': x, y then
    // z), none by default
    void setSurfaceRotation(glm::vec3 angles) noexcept;

    // Adds a stamp at uv, dir: the stroke's direction (normalized) for the
    // brush's rotation
    void pushPoint(glm::vec2 uv, glm::vec2 dir);
    // Adds stamps from a to b, spaced by setSpacing, the stroke's direction
    // being a -> b
    void pushSegment(glm::vec2 a, glm::vec2 b);
    // User input: while down, the cursor (window pixels, Y down) paints on
    // the surface seen by camera, continuing the stroke from the last frame
    void stroke(SSS::GL::Camera::Shared const& camera, int cursor_x, int cursor_y, int window_w, int window_h, bool down);
    // Ends the current stroke: the next one starts apart
    void lift() noexcept { _last_uv.reset(); };

    // Ages the points, restamps every point and composes the result. Needs
    // the GL context.
    void update(float dt);
    // Removes every point and clears the reveal
    void reset();
    inline size_t getPointCount() const noexcept { return _points.size(); };

    // Live points, restamped every frame. Faded ones (at the floor, they no
    // longer change) are baked into a kept ink layer, and so are the oldest
    // beyond max_points: strokes never disappear.
    static constexpr size_t max_points = 8192;

private:
    // Points upload layout, std430 (see painter_stamp.vert)
    struct BrushPoint {
        glm::vec2 uv;
        glm::vec2 dir;
        glm::vec4 color;        // a: the stamp's strength
        uint32_t brush_index;
        float scale;            // The stamp's size, times the radius
        float age;
        float seed;
    };
    static_assert(sizeof(BrushPoint) == 48, "BrushPoint must match the std430 layout");

    SSS::GL::Texture::Shared _target;
    SSS::GL::Texture::Shared _brush;
    SSS::GL::Texture::Shared _erase_brush;  // Erasing stamps' brush, nullptr: _brush
    SSS::GL::Texture::Shared _mask;         // Silhouette, nullptr: none
    SSS::GL::Texture::Shared _ink;      // Premultiplied strokes, redrawn each frame
    SSS::GL::Texture::Shared _reveal;   // Max of the stamps, kept: r revealing, g erasing
    SSS::GL::Texture::Shared _baked;    // Premultiplied faded strokes, kept: the ink starts from it
    SSS::GL::Texture::Shared _shown;    // Composed result
    int _size;

    glm::vec3 _color;
    glm::vec3 _night{ 0.09f, 0.11f, 0.2f };
    float _hidden_alpha{ 1.f };
    float _ink_opacity{ 1.f };
    bool _stamp_erase{ false };
    bool _revealed{ false };
    float _lifetime;
    float _floor;
    float _radius{ 0.06f };
    float _spacing{ 0.02f };
    float _stamp_scale{ 1.f };
    float _stamp_strength{ 1.f };
    glm::vec3 _surface_translation{ 0.f };
    glm::vec2 _surface_scaling{ 1.f };
    glm::mat3 _surface_rotation{ 1.f };
    std::optional<glm::vec2> _last_uv;

    float _time{ 0.f };
    uint32_t _rng{ 2463534242u };
    std::vector<BrushPoint> _points;
    std::vector<float> _born;           // Time each point was pushed, parallel to _points

    SSS::GL::Shaders::Shared _stamp_shader;
    SSS::GL::Shaders::Shared _compose_shader;
    GLuint _ink_fbo{ 0 };
    GLuint _compose_fbo{ 0 };
    GLuint _baked_fbo{ 0 };
    GLuint _ssbo{ 0 };
    GLuint _vao{ 0 };

    uint32_t _nextRandom();
    float _nextFloat();
    void _bakeOldest(size_t count);
    void _drawStamps(size_t count);
    void _stampAll();
    void _compose();
    void _uploadPoints();
};
