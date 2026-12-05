#pragma once

#include "includes.hpp"

#include <filesystem>
#include <map>

// A material of the material editor (material_editor/materials/*.sgm) drawn
// into a texture, to show on a plane of a scene: e.g. the kettle's boiling
// water (kettle_boil) or its steam (kettle_steam).
// The material is compiled with the SGM compiler and drawn over the whole
// texture, Geometry.uv covering it like a card: (0, 0) bottom left,
// (1, 1) top right, so the texture's top is the material's top. The texture
// has the material's alpha (straight, not premultiplied).
// Params keep the values set from Lua, the others their default. The file
// and its imports are watched: saved changes are compiled at once (the last
// good version stays if the new one fails). Textures are searched like the
// editor does (next to the material, then in resources/assets/).
class MaterialTexture
{
private:
    MaterialTexture(std::filesystem::path path, int width, int height);

public:
    using Shared = std::shared_ptr<MaterialTexture>;
    // name: in material_editor/materials/ (".sgm" optional), or a path.
    // width & height: pixels of the texture.
    static Shared create(std::string const& name, int width, int height);
    ~MaterialTexture();

    MaterialTexture(MaterialTexture const&) = delete;
    MaterialTexture& operator=(MaterialTexture const&) = delete;

    inline SSS::GL::Texture::Shared getTexture() const noexcept { return _texture; };

    // A param, by its name in the material ("heat", "burn.progress"):
    // floats, ints & bools take x, vectors & colors their components.
    // false if the material has no such param (the value is kept anyway, it
    // applies once a reload adds it).
    bool setParam(std::string const& name, glm::vec4 value);
    // The current value (set or default), 0 if unknown
    glm::vec4 getParam(std::string const& name) const;
    bool hasParam(std::string const& name) const;
    // Names of the params, in the material's order
    std::vector<std::string> getParamNames() const;
    // Forget the value set: back to the material's default
    void resetParam(std::string const& name);

    // Replaces a texture of the material (nullptr: back to its file)
    bool setTextureOverride(std::string const& name, SSS::GL::Texture::Shared texture);

    // Geometry.time, in seconds. Advanced by update(dt) times the speed.
    float time{ 0.f };
    float speed{ 1.f };
    // Recompile when the material or one of its imports is saved
    bool auto_reload{ true };

    // Compiles the file again. false on errors (see getErrors), the previous
    // version is kept then.
    bool reload();
    // A version compiled and drawable
    inline bool isReady() const noexcept { return _program != 0; };
    // Errors of the last compile, empty if it succeeded
    inline std::string const& getErrors() const noexcept { return _errors; };
    inline std::filesystem::path const& getPath() const noexcept { return _path; };

    // Advances the time, reloads if needed, and draws. Needs the GL context.
    void update(float dt);
    // Draws with the current time & params, without advancing the time
    void render();

private:
    struct Param {
        std::string name;
        std::string uniform;
        int type{ 0 };          // sgm::Type
        glm::vec4 def{ 0.f };
    };
    struct BoundTexture {
        std::string name;
        std::string uniform;
        SSS::GL::Texture::Shared file_texture;
    };

    std::filesystem::path _path;
    int _width;
    int _height;
    SSS::GL::Texture::Shared _texture;
    GLuint _fbo{ 0 };
    GLuint _vao{ 0 };
    GLuint _program{ 0 };
    std::map<std::string, GLint> _locations;

    std::vector<Param> _params;
    std::map<std::string, glm::vec4> _values;      // Set from Lua, by name
    std::vector<BoundTexture> _textures;
    std::map<std::string, SSS::GL::Texture::Shared> _texture_overrides;
    std::string _errors;

    // Watched files & their last write times
    std::map<std::filesystem::path, std::filesystem::file_time_type> _watch;
    float _watch_timer{ 0.f };

    GLint _location(std::string const& name);
    void _watchFiles(float dt);
    SSS::GL::Texture::Shared _loadTexture(std::string const& file, std::filesystem::path const& base_dir);
};
