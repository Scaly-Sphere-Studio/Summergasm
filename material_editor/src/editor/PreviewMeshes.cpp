#include "editor/PreviewMeshes.hpp"

#include <SSS/GL/Window.hpp>   // glad (OpenGL functions)

#include <assimp/Importer.hpp>
#include <assimp/postprocess.h>
#include <assimp/scene.h>

#include <algorithm>
#include <cmath>
#include <limits>

namespace editor {

namespace {
constexpr float pi = 3.14159265358979f;
}

void MeshData::addVertex(float px, float py, float pz, float nx, float ny, float nz, float u, float v,
    float tx, float ty, float tz)
{
    vertices.insert(vertices.end(), { px, py, pz, nx, ny, nz, u, v, tx, ty, tz });
}

MeshData makeCard(float aspect)
{
    MeshData m;
    float const h = 0.8f;
    float const w = h * std::clamp(aspect, 0.1f, 10.f);
    m.addVertex(-w, -h, 0.f, 0.f, 0.f, 1.f, 0.f, 0.f);
    m.addVertex( w, -h, 0.f, 0.f, 0.f, 1.f, 1.f, 0.f);
    m.addVertex( w,  h, 0.f, 0.f, 0.f, 1.f, 1.f, 1.f);
    m.addVertex(-w,  h, 0.f, 0.f, 0.f, 1.f, 0.f, 1.f);
    m.indices = { 0, 1, 2, 0, 2, 3 };
    return m;
}

MeshData makeSphere(int segments, int rings)
{
    MeshData m;
    for (int r = 0; r <= rings; ++r) {
        float const v = static_cast<float>(r) / rings;
        float const theta = v * pi;             // 0 at the bottom pole
        float const y = -std::cos(theta);
        float const ring = std::sin(theta);
        for (int s = 0; s <= segments; ++s) {
            float const u = static_cast<float>(s) / segments;
            float const phi = u * 2.f * pi;
            float const x = ring * std::sin(phi);
            float const z = ring * std::cos(phi);
            m.addVertex(x, y, z, x, y, z, u, v, std::cos(phi), 0.f, -std::sin(phi));
        }
    }
    int const stride = segments + 1;
    for (int r = 0; r < rings; ++r) {
        for (int s = 0; s < segments; ++s) {
            uint32_t const a = r * stride + s, b = a + 1, c = a + stride, d = c + 1;
            m.indices.insert(m.indices.end(), { a, b, d, a, d, c });
        }
    }
    return m;
}

MeshData makeCube()
{
    MeshData m;
    float const h = 0.8f;
    struct Face { float n[3], t[3], b[3]; };
    Face const faces[] = {
        { { 0, 0, 1 }, { 1, 0, 0 }, { 0, 1, 0 } },
        { { 0, 0, -1 }, { -1, 0, 0 }, { 0, 1, 0 } },
        { { 1, 0, 0 }, { 0, 0, -1 }, { 0, 1, 0 } },
        { { -1, 0, 0 }, { 0, 0, 1 }, { 0, 1, 0 } },
        { { 0, 1, 0 }, { 1, 0, 0 }, { 0, 0, -1 } },
        { { 0, -1, 0 }, { 1, 0, 0 }, { 0, 0, 1 } },
    };
    for (auto const& f : faces) {
        uint32_t const base = static_cast<uint32_t>(m.vertexCount());
        float const corners[4][2] = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } };
        for (auto const& c : corners) {
            float p[3];
            for (int i = 0; i < 3; ++i)
                p[i] = (f.n[i] + f.t[i] * c[0] + f.b[i] * c[1]) * h;
            m.addVertex(p[0], p[1], p[2], f.n[0], f.n[1], f.n[2], (c[0] + 1.f) * 0.5f, (c[1] + 1.f) * 0.5f,
                f.t[0], f.t[1], f.t[2]);
        }
        m.indices.insert(m.indices.end(), { base, base + 1, base + 2, base, base + 2, base + 3 });
    }
    return m;
}

void computeTangents(MeshData& m)
{
    size_t const n = m.vertexCount();
    std::vector<float> tan(n * 3, 0.f);
    float* v = m.vertices.data();
    for (size_t i = 0; i + 2 < m.indices.size(); i += 3) {
        uint32_t const ia = m.indices[i], ib = m.indices[i + 1], ic = m.indices[i + 2];
        float const* a = v + ia * vertex_floats;
        float const* b = v + ib * vertex_floats;
        float const* c = v + ic * vertex_floats;
        float const e1[3] = { b[0] - a[0], b[1] - a[1], b[2] - a[2] };
        float const e2[3] = { c[0] - a[0], c[1] - a[1], c[2] - a[2] };
        float const du1 = b[6] - a[6], dv1 = b[7] - a[7];
        float const du2 = c[6] - a[6], dv2 = c[7] - a[7];
        float const det = du1 * dv2 - du2 * dv1;
        if (std::abs(det) < 1e-12f)
            continue;
        float const r = 1.f / det;
        float const t[3] = { (e1[0] * dv2 - e2[0] * dv1) * r, (e1[1] * dv2 - e2[1] * dv1) * r, (e1[2] * dv2 - e2[2] * dv1) * r };
        for (uint32_t idx : { ia, ib, ic })
            for (int k = 0; k < 3; ++k)
                tan[idx * 3 + k] += t[k];
    }
    for (size_t i = 0; i < n; ++i) {
        float* vert = v + i * vertex_floats;
        float* t = &tan[i * 3];
        float const* nrm = vert + 3;
        // Gram-Schmidt against the normal
        float const d = t[0] * nrm[0] + t[1] * nrm[1] + t[2] * nrm[2];
        float o[3] = { t[0] - nrm[0] * d, t[1] - nrm[1] * d, t[2] - nrm[2] * d };
        float len = std::sqrt(o[0] * o[0] + o[1] * o[1] + o[2] * o[2]);
        if (len < 1e-8f) {
            // Any vector orthogonal to the normal
            float const up[3] = { std::abs(nrm[1]) < 0.99f ? 0.f : 1.f, std::abs(nrm[1]) < 0.99f ? 1.f : 0.f, 0.f };
            o[0] = up[1] * nrm[2] - up[2] * nrm[1];
            o[1] = up[2] * nrm[0] - up[0] * nrm[2];
            o[2] = up[0] * nrm[1] - up[1] * nrm[0];
            len = std::sqrt(o[0] * o[0] + o[1] * o[1] + o[2] * o[2]);
        }
        for (int k = 0; k < 3; ++k)
            vert[8 + k] = o[k] / std::max(len, 1e-8f);
    }
}

bool loadModel(std::filesystem::path const& path, MeshData& out, std::string& error)
{
    Assimp::Importer importer;
    unsigned const flags = aiProcess_Triangulate | aiProcess_GenSmoothNormals | aiProcess_CalcTangentSpace |
        aiProcess_JoinIdenticalVertices | aiProcess_PreTransformVertices | aiProcess_GenUVCoords |
        aiProcess_ImproveCacheLocality | aiProcess_SortByPType;
    aiScene const* scene = importer.ReadFile(path.string(), flags);
    if (!scene || !scene->mRootNode || scene->mNumMeshes == 0) {
        error = "Assimp: " + std::string(importer.GetErrorString());
        if (scene && scene->mNumMeshes == 0)
            error = "no mesh in " + path.filename().string();
        return false;
    }

    MeshData m;
    bool all_uv = true, all_tangents = true;
    for (unsigned mi = 0; mi < scene->mNumMeshes; ++mi) {
        aiMesh const* mesh = scene->mMeshes[mi];
        if (!(mesh->mPrimitiveTypes & aiPrimitiveType_TRIANGLE))
            continue;
        uint32_t const base = static_cast<uint32_t>(m.vertexCount());
        bool const uv = mesh->HasTextureCoords(0);
        bool const tangents = mesh->HasTangentsAndBitangents();
        all_uv = all_uv && uv;
        all_tangents = all_tangents && tangents;
        for (unsigned i = 0; i < mesh->mNumVertices; ++i) {
            aiVector3D const p = mesh->mVertices[i];
            aiVector3D const n = mesh->HasNormals() ? mesh->mNormals[i] : aiVector3D(0, 1, 0);
            aiVector3D const t = uv ? mesh->mTextureCoords[0][i] : aiVector3D(0, 0, 0);
            aiVector3D const tg = tangents ? mesh->mTangents[i] : aiVector3D(1, 0, 0);
            m.addVertex(p.x, p.y, p.z, n.x, n.y, n.z, t.x, t.y, tg.x, tg.y, tg.z);
        }
        for (unsigned f = 0; f < mesh->mNumFaces; ++f) {
            aiFace const& face = mesh->mFaces[f];
            if (face.mNumIndices != 3)
                continue;
            for (unsigned k = 0; k < 3; ++k)
                m.indices.push_back(base + face.mIndices[k]);
        }
    }
    if (m.indices.empty()) {
        error = "no triangle in " + path.filename().string();
        return false;
    }

    // Center & fit in [-1, 1]
    float lo[3], hi[3];
    for (int k = 0; k < 3; ++k) {
        lo[k] = std::numeric_limits<float>::max();
        hi[k] = std::numeric_limits<float>::lowest();
    }
    for (size_t i = 0; i < m.vertexCount(); ++i) {
        float const* p = &m.vertices[i * vertex_floats];
        for (int k = 0; k < 3; ++k) {
            lo[k] = std::min(lo[k], p[k]);
            hi[k] = std::max(hi[k], p[k]);
        }
    }
    float const extent = std::max({ hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2], 1e-6f });
    float const scale = 2.f / extent;
    float const center[3] = { (lo[0] + hi[0]) * 0.5f, (lo[1] + hi[1]) * 0.5f, (lo[2] + hi[2]) * 0.5f };
    for (size_t i = 0; i < m.vertexCount(); ++i) {
        float* p = &m.vertices[i * vertex_floats];
        for (int k = 0; k < 3; ++k)
            p[k] = (p[k] - center[k]) * scale;
        if (!all_uv) {
            // Spherical projection
            float const len = std::max(std::sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]), 1e-6f);
            p[6] = 0.5f + std::atan2(p[0], p[2]) / (2.f * pi);
            p[7] = 0.5f + std::asin(std::clamp(p[1] / len, -1.f, 1.f)) / pi;
        }
    }
    m.has_uv = all_uv;
    if (!all_uv || !all_tangents)
        computeTangents(m);
    out = std::move(m);
    return true;
}

// ---------------------------------------------------------------- GpuMesh

GpuMesh::~GpuMesh()
{
    release();
}

void GpuMesh::release()
{
    if (_vao) glDeleteVertexArrays(1, &_vao);
    if (_vbo) glDeleteBuffers(1, &_vbo);
    if (_ibo) glDeleteBuffers(1, &_ibo);
    _vao = _vbo = _ibo = 0;
    _count = 0;
}

void GpuMesh::upload(MeshData const& data)
{
    release();
    glGenVertexArrays(1, &_vao);
    glGenBuffers(1, &_vbo);
    glGenBuffers(1, &_ibo);
    glBindVertexArray(_vao);
    glBindBuffer(GL_ARRAY_BUFFER, _vbo);
    glBufferData(GL_ARRAY_BUFFER, data.vertices.size() * sizeof(float), data.vertices.data(), GL_STATIC_DRAW);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, _ibo);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, data.indices.size() * sizeof(uint32_t), data.indices.data(), GL_STATIC_DRAW);
    GLsizei const stride = vertex_floats * sizeof(float);
    int const sizes[4] = { 3, 3, 2, 3 };
    size_t offset = 0;
    for (GLuint i = 0; i < 4; ++i) {
        glEnableVertexAttribArray(i);
        glVertexAttribPointer(i, sizes[i], GL_FLOAT, GL_FALSE, stride, reinterpret_cast<void*>(offset));
        offset += sizes[i] * sizeof(float);
    }
    glBindVertexArray(0);
    _count = static_cast<int>(data.indices.size());
}

void GpuMesh::draw() const
{
    if (!_vao)
        return;
    glBindVertexArray(_vao);
    glDrawElements(GL_TRIANGLES, _count, GL_UNSIGNED_INT, nullptr);
    glBindVertexArray(0);
}

} // namespace editor
