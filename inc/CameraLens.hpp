#pragma once

#include "includes.hpp"

// Lens shift of a camera (off-axis projection, like a tilt-shift lens): the
// image slides across the frustum instead of the camera turning. A level
// camera shifted up sees above it while vertical lines stay vertical and
// planes facing it stay undistorted. Pitching it up would make them converge
// instead (the back wall leaning away, the ceiling seeming to slope down).
// Not part of SSS::GL's Camera: kept per camera here, and applied by whoever
// reads its matrices (SceneRenderer, Painter) through the functions below.
//
// Shift in NDC (1 = half the screen), positive: the view moves up / right.
// A level camera shifted by tan(pitch) / tan(fov / 2) centers the view where
// a camera pitched up by `pitch` would.
void setLensShift(SSS::GL::Camera const& camera, glm::vec2 shift);
glm::vec2 getLensShift(SSS::GL::Camera const& camera);

// Aspect ratio (width / height) of the target being drawn, when it isn't the
// window (see SubScene): cameras compute their projection for the window, it
// is rescaled to this. 0: the window's (default). Set by whoever binds the
// target, for the time it draws.
void setLensTargetAspect(float aspect);
float getLensTargetAspect();

// The camera's projection / view projection with its lens shift (and the
// target's aspect, see above) applied
glm::mat4 lensProjection(SSS::GL::Camera const& camera);
glm::mat4 lensVP(SSS::GL::Camera const& camera);

// The world ray under a cursor (window pixels, y down), through lensVP: its
// origin on the near plane & its direction (to the far plane, not normalized)
struct CursorRay {
    glm::vec3 origin;
    glm::vec3 direction;
};
CursorRay cursorRay(SSS::GL::Camera const& camera, glm::vec2 cursor, glm::ivec2 window);
// Where the cursor's ray hits the plane through point, facing normal (world
// space). None when parallel, behind the camera, or the window is empty.
std::optional<glm::vec3> cursorOnPlane(SSS::GL::Camera const& camera, glm::vec2 cursor,
    glm::ivec2 window, glm::vec3 point, glm::vec3 normal);
// Window pixels (y down) of a world point, through lensVP. None behind the camera.
std::optional<glm::vec2> worldToScreen(SSS::GL::Camera const& camera, glm::vec3 point, glm::ivec2 window);
