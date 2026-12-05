#pragma once

// Preview geometry: built-in meshes & models loaded with Assimp.

#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace editor {

// Interleaved vertex: position(3) normal(3) uv(2) tangent(3)
constexpr int vertex_floats = 11;

struct MeshData {
    std::vector<float> vertices;
    std::vector<uint32_t> indices;
    bool has_uv{ true };

    size_t vertexCount() const noexcept { return vertices.size() / vertex_floats; }
    void addVertex(float px, float py, float pz, float nx, float ny, float nz, float u, float v,
        float tx = 1.f, float ty = 0.f, float tz = 0.f);
};

// Quad facing +Z, 'aspect' = width / height, height 1.6
MeshData makeCard(float aspect);
MeshData makeSphere(int segments = 64, int rings = 32);
MeshData makeCube();

// Loads any format supported by Assimp (obj, fbx, gltf, glb, dae, ...).
// The model is centered & scaled to fit [-1, 1]. Missing UVs are projected
// spherically, missing tangents computed. Returns false with 'error' set.
bool loadModel(std::filesystem::path const& path, MeshData& out, std::string& error);

// Recomputes tangents from positions & UVs
void computeTangents(MeshData& mesh);

// Mesh uploaded to the current OpenGL context (VAOs aren't shared between contexts)
class GpuMesh {
public:
    GpuMesh() = default;
    ~GpuMesh();
    GpuMesh(GpuMesh const&) = delete;
    GpuMesh& operator=(GpuMesh const&) = delete;

    void upload(MeshData const& data);
    void draw() const;
    void release();
    bool valid() const noexcept { return _vao != 0; }

private:
    unsigned _vao{ 0 }, _vbo{ 0 }, _ibo{ 0 };
    int _count{ 0 };
};

} // namespace editor
