#pragma once

#include "includes.hpp"

// A scene drawn into a texture instead of the window, to be shown inside
// other scenes (e.g. the kettle, see kettle.lua), clipped by a mask.
// Renderers are added here instead of to the window: each render() draws
// them, in order, into an offscreen target of the subscene's size (cameras
// rescaled to its aspect, see setLensTargetAspect), then the mask cuts it:
// the result is texture, its alpha being the mask's.
// Mask: white & opaque shows the scene, black or transparent hides it (its
// luminance times its alpha), stretched over the whole subscene.
// Lit SceneRenderers get the target aspect through CameraLens; plain
// PlaneRenderers keep the window's (they use the camera's own matrices).
class SubScene
{
private:
    SubScene(int width, int height);

public:
    using Shared = std::shared_ptr<SubScene>;
    static Shared create(int width, int height);
    ~SubScene();

    SubScene(SubScene const&) = delete;
    SubScene& operator=(SubScene const&) = delete;

    // The masked result, e.g. GL.Plane.new(subscene.texture). Kept when resized.
    inline SSS::GL::Texture::Shared getTexture() const noexcept { return _texture; };

    // Pixels of the target. Resizing keeps the texture (planes showing it follow).
    void resize(int width, int height);
    inline int getWidth() const noexcept { return _width; };
    inline int getHeight() const noexcept { return _height; };

    void addRenderer(std::shared_ptr<SSS::GL::RendererBase> renderer);
    void removeRenderer(std::shared_ptr<SSS::GL::RendererBase> const& renderer);
    void clearRenderers() noexcept { _renderers.clear(); };
    inline size_t getRendererCount() const noexcept { return _renderers.size(); };

    // nullptr: no mask, the whole target shows
    void setMask(SSS::GL::Texture::Shared mask) { _mask = std::move(mask); };
    inline SSS::GL::Texture::Shared getMask() const noexcept { return _mask; };
    // Shows what the mask hides instead
    bool mask_invert{ false };
    // The scene covers the whole target: the result is opaque (else
    // see-through planes lower its alpha, darkening it where it's shown)
    bool opaque{ false };

    // Cleared to before drawing (straight alpha): transparent by default
    glm::vec4 clear_color{ 0.f };

    // Draws the renderers & applies the mask. Needs the GL context; call it
    // once per frame (e.g. from the scene's script), before the window draws.
    void render();

private:
    int _width;
    int _height;
    std::vector<std::shared_ptr<SSS::GL::RendererBase>> _renderers;
    SSS::GL::Texture::Shared _texture;      // Masked result
    SSS::GL::Texture::Shared _mask;

    GLuint _scene_tex{ 0 };                 // Unmasked scene
    GLuint _scene_depth{ 0 };
    GLuint _scene_fbo{ 0 };
    GLuint _out_fbo{ 0 };
    GLuint _program{ 0 };
    GLuint _vao{ 0 };

    void _allocate();
};
