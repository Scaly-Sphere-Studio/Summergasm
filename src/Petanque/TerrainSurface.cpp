#include "Petanque/TerrainSurface.hpp"

#include <algorithm>
#include <fstream>

namespace Petanque {

    namespace {
        std::string read_file(std::filesystem::path const& path)
        {
            std::ifstream ifs(path, std::ios::binary);
            return std::string(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
        }
    }

    TerrainSurface::TerrainSurface(TerrainMap::Shared terrain)
        : _terrain(std::move(terrain))
    {
    }

    TerrainSurface::Shared TerrainSurface::create(TerrainMap::Shared terrain)
    {
        if (!terrain)
            return nullptr;
        return Shared(new TerrainSurface(std::move(terrain)));
    }

    TerrainSurface::~TerrainSurface()
    {
        if (_ibo != 0)
            glDeleteBuffers(1, &_ibo);
        if (_vbo != 0)
            glDeleteBuffers(1, &_vbo);
        if (_vao != 0)
            glDeleteVertexArrays(1, &_vao);
    }

    void TerrainSurface::attach(SceneRenderer& renderer)
    {
        renderer.addDrawable(shared_from_this());
    }

    void TerrainSurface::detach(SceneRenderer& renderer)
    {
        renderer.removeDrawable(shared_from_this());
    }

    void TerrainSurface::_buildMesh()
    {
        // A vertex per cell corner (court x, y): the cells' heights, linear
        // between their centers, are sampled at the corners
        TerrainMap const& t = *_terrain;
        int const nx = t.getCellsX() + 1, ny = t.getCellsY() + 1;
        float const L = t.getSizeX(), W = t.getSizeY();
        std::vector<glm::vec2> vertices;
        vertices.reserve(static_cast<size_t>(nx) * ny);
        for (int j = 0; j < ny; ++j)
            for (int i = 0; i < nx; ++i)
                vertices.emplace_back(L * i / (nx - 1), W * 0.5f - W * j / (ny - 1));
        std::vector<uint32_t> indices;
        indices.reserve(static_cast<size_t>(nx - 1) * (ny - 1) * 6);
        for (int j = 0; j + 1 < ny; ++j) {
            for (int i = 0; i + 1 < nx; ++i) {
                uint32_t const a = static_cast<uint32_t>(j * nx + i), b = a + 1;
                uint32_t const c = a + static_cast<uint32_t>(nx), d = c + 1;
                indices.insert(indices.end(), { a, c, b, b, c, d });
            }
        }
        glGenVertexArrays(1, &_vao);
        glGenBuffers(1, &_vbo);
        glGenBuffers(1, &_ibo);
        glBindVertexArray(_vao);
        glBindBuffer(GL_ARRAY_BUFFER, _vbo);
        glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(vertices.size() * sizeof(glm::vec2)),
            vertices.data(), GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, sizeof(glm::vec2), nullptr);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, _ibo);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER, static_cast<GLsizeiptr>(indices.size() * sizeof(uint32_t)),
            indices.data(), GL_STATIC_DRAW);
        glBindVertexArray(0);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
        _index_count = static_cast<GLsizei>(indices.size());
    }

    bool TerrainSurface::_updateShaders()
    {
        auto const now = std::chrono::steady_clock::now();
        if (_shaders && now - _last_check < std::chrono::milliseconds(500))
            return true;
        _last_check = now;
        std::filesystem::path const vert = SceneRenderer::shaders_folder + "petanque_ground.vert";
        std::filesystem::path const frag = SceneRenderer::shaders_folder + "petanque_ground.frag";
        std::error_code ec_v, ec_f;
        auto const vt = std::filesystem::last_write_time(vert, ec_v);
        auto const ft = std::filesystem::last_write_time(frag, ec_f);
        if (ec_v || ec_f)
            return _shaders != nullptr;
        if (vt != _vert_time || ft != _frag_time) {
            _vert_time = vt;
            _frag_time = ft;
            auto shaders = SSS::GL::Shaders::create();
            shaders->loadFromStrings(read_file(vert), read_file(frag));
            // Failed programs have no uniform: keep the previous one
            if (shaders->getUniformLocation("u_VP") == -1) {
                LOG_ERR("TerrainSurface: petanque_ground shaders failed to load");
            }
            else {
                _shaders = std::move(shaders);
            }
        }
        return _shaders != nullptr;
    }

    void TerrainSurface::drawScene(glm::mat4 const& vp, glm::mat4 const& view, glm::ivec4 const& viewport)
    {
        (void)view;
        (void)viewport;
        GLuint const heights = _terrain->getHeightTexture();
        auto const ground = _terrain->getTexture();
        if (!visible || heights == 0 || !ground || !_updateShaders())
            return;
        if (_vao == 0)
            _buildMesh();

        TerrainMap const& t = *_terrain;
        SSS::GL::Shaders& s = *_shaders;
        s.use();
        float const L = t.getSizeX(), W = t.getSizeY(), S = world_scale;
        float const time = std::chrono::duration<float>(std::chrono::steady_clock::now() - _start).count();
        glUniformMatrix4fv(s.getUniformLocation("u_VP"), 1, GL_FALSE, &vp[0][0]);
        glUniform4f(s.getUniformLocation("u_Court"), L, W, S, time);
        glUniform2f(s.getUniformLocation("u_Cells"), static_cast<float>(t.getCellsX()), static_cast<float>(t.getCellsY()));

        Relief const& r = relief;
        float const view_amount = std::clamp(relief_view, 0.f, 1.f);
        glUniform1f(s.getUniformLocation("u_View"), view_amount);
        if (view_amount > 0.f) {
            // Farthest corner from the origin: the spread's full reach
            glm::vec2 const o = relief_origin;
            float const reach = std::max(std::hypot(std::max(o.x, L - o.x), std::max(W * 0.5f - o.y, W * 0.5f + o.y)), 0.1f);
            glm::vec2 const range = t.getElevationRange();
            glUniform4f(s.getUniformLocation("u_Reveal"), o.x, o.y, reach, std::max(r.reveal_edge, 0.01f));
            glUniform2f(s.getUniformLocation("u_Range"), range.x, std::max(range.y, range.x + 1e-4f));
            glUniform3fv(s.getUniformLocation("u_Ramp"), 5, &r.colors[0].x);
            glUniform4f(s.getUniformLocation("u_Look"), r.ground_mix, std::max(r.contour, 1e-4f), r.contour_dark, 0.f);
            glUniform4f(s.getUniformLocation("u_Grid"), std::max(r.grid, 0.01f), r.grid_width, r.grid_alpha, 0.f);
            glUniform3fv(s.getUniformLocation("u_GridColor"), 1, &r.grid_color.x);
            glUniform4f(s.getUniformLocation("u_Flow"), r.flow_gain, r.flow_max, std::max(r.flow_period, 0.05f), r.flat_slope);
        }

        glUniform1i(s.getUniformLocation("u_Ground"), 0);
        glUniform1i(s.getUniformLocation("u_Height"), 1);
        glActiveTexture(GL_TEXTURE0);
        ground->bind();
        glActiveTexture(GL_TEXTURE1);
        glBindTexture(GL_TEXTURE_2D, heights);

        GLboolean const cull = glIsEnabled(GL_CULL_FACE);
        if (cull)
            glDisable(GL_CULL_FACE);
        glDisable(GL_BLEND);
        glBindVertexArray(_vao);
        glDrawElements(GL_TRIANGLES, _index_count, GL_UNSIGNED_INT, nullptr);
        glBindVertexArray(0);
        if (cull)
            glEnable(GL_CULL_FACE);
        glBindTexture(GL_TEXTURE_2D, 0);
        glActiveTexture(GL_TEXTURE0);
    }
}
