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

CursorRay cursorRay(SSS::GL::Camera const& camera, glm::vec2 cursor, glm::ivec2 window)
{
    glm::vec2 const size = glm::max(glm::vec2(window), glm::vec2(1.f));
    glm::vec2 const ndc{ 2.f * cursor.x / size.x - 1.f, 1.f - 2.f * cursor.y / size.y };
    glm::mat4 const inverse_vp = glm::inverse(lensVP(camera));
    // (not named near & far: windows.h defines them)
    glm::vec4 near_point = inverse_vp * glm::vec4(ndc, -1.f, 1.f);
    glm::vec4 far_point = inverse_vp * glm::vec4(ndc, 1.f, 1.f);
    near_point /= near_point.w;
    far_point /= far_point.w;
    return { glm::vec3(near_point), glm::vec3(far_point) - glm::vec3(near_point) };
}

std::optional<glm::vec3> cursorOnPlane(SSS::GL::Camera const& camera, glm::vec2 cursor,
    glm::ivec2 window, glm::vec3 point, glm::vec3 normal)
{
    if (window.x <= 0 || window.y <= 0)
        return std::nullopt;
    CursorRay const ray = cursorRay(camera, cursor, window);
    float const facing = glm::dot(ray.direction, normal);
    if (std::abs(facing) < 1e-6f)
        return std::nullopt;
    float const t = glm::dot(point - ray.origin, normal) / facing;
    if (t < 0.f)
        return std::nullopt;
    return ray.origin + ray.direction * t;
}

std::optional<glm::vec2> worldToScreen(SSS::GL::Camera const& camera, glm::vec3 point, glm::ivec2 window)
{
    glm::vec4 const clip = lensVP(camera) * glm::vec4(point, 1.f);
    if (clip.w <= 1e-6f)
        return std::nullopt;
    glm::vec2 const ndc = glm::vec2(clip) / clip.w;
    return glm::vec2((ndc.x + 1.f) * 0.5f * window.x, (1.f - ndc.y) * 0.5f * window.y);
}
