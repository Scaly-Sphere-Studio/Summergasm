#include "CameraLens.hpp"

#include <glm/gtc/matrix_transform.hpp>
#include <unordered_map>

// Keyed by address: a camera without an entry has no shift. Entries are
// dropped when their shift goes back to zero.
static std::unordered_map<SSS::GL::Camera const*, glm::vec2>& shifts()
{
    static std::unordered_map<SSS::GL::Camera const*, glm::vec2> map;
    return map;
}

void setLensShift(SSS::GL::Camera const& camera, glm::vec2 shift)
{
    if (shift == glm::vec2(0.f))
        shifts().erase(&camera);
    else
        shifts()[&camera] = shift;
}

glm::vec2 getLensShift(SSS::GL::Camera const& camera)
{
    auto const it = shifts().find(&camera);
    return it == shifts().cend() ? glm::vec2(0.f) : it->second;
}

static float target_aspect = 0.f;

void setLensTargetAspect(float aspect)
{
    target_aspect = aspect > 0.f ? aspect : 0.f;
}

float getLensTargetAspect()
{
    return target_aspect;
}

glm::mat4 lensProjection(SSS::GL::Camera const& camera)
{
    glm::mat4 proj = camera.getProjection();
    if (target_aspect > 0.f && g && g->window) {
        // Computed for the window's ratio: x rescaled to the target's (clip
        // space, works for perspective & ortho alike). Wider target: more seen.
        float const window_ratio = g->window->getRatio();
        if (window_ratio > 0.f)
            proj = glm::scale(glm::mat4(1.f), glm::vec3(window_ratio / target_aspect, 1.f, 1.f)) * proj;
    }
    glm::vec2 const shift = getLensShift(camera);
    if (shift == glm::vec2(0.f))
        return proj;
    // Translated in clip space (scaled by w): a constant NDC offset, depth
    // untouched. The scene moves down for the view to move up.
    return glm::translate(glm::mat4(1.f), glm::vec3(-shift, 0.f)) * proj;
}

glm::mat4 lensVP(SSS::GL::Camera const& camera)
{
    return lensProjection(camera) * camera.getView();
}
