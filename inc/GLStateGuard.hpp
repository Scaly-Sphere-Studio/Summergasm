#pragma once

#include "includes.hpp"

// Restores the GL state an offscreen pass changes (framebuffer, viewport,
// program, VAO, depth/cull, blending of the 2 draw buffers) when leaving the
// scope: the scene renders right after the Lua callbacks run. Disables the
// depth test & culling on entry. Used by Painter & MaterialTexture.
class GLStateGuard
{
public:
    GLStateGuard()
    {
        glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &_fbo);
        glGetIntegerv(GL_CURRENT_PROGRAM, &_program);
        glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &_vao);
        glGetIntegerv(GL_VIEWPORT, _viewport);
        _depth = glIsEnabled(GL_DEPTH_TEST);
        _cull = glIsEnabled(GL_CULL_FACE);
        for (GLuint i = 0; i < 2; ++i) {
            _blend_enabled[i] = glIsEnabledi(GL_BLEND, i);
            glGetIntegeri_v(GL_BLEND_SRC_RGB, i, &_src_rgb[i]);
            glGetIntegeri_v(GL_BLEND_DST_RGB, i, &_dst_rgb[i]);
            glGetIntegeri_v(GL_BLEND_SRC_ALPHA, i, &_src_alpha[i]);
            glGetIntegeri_v(GL_BLEND_DST_ALPHA, i, &_dst_alpha[i]);
            glGetIntegeri_v(GL_BLEND_EQUATION_RGB, i, &_eq_rgb[i]);
            glGetIntegeri_v(GL_BLEND_EQUATION_ALPHA, i, &_eq_alpha[i]);
        }
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_CULL_FACE);
    }

    ~GLStateGuard()
    {
        glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(_fbo));
        glUseProgram(static_cast<GLuint>(_program));
        glBindVertexArray(static_cast<GLuint>(_vao));
        glViewport(_viewport[0], _viewport[1], _viewport[2], _viewport[3]);
        if (_depth) glEnable(GL_DEPTH_TEST); else glDisable(GL_DEPTH_TEST);
        if (_cull) glEnable(GL_CULL_FACE); else glDisable(GL_CULL_FACE);
        for (GLuint i = 0; i < 2; ++i) {
            if (_blend_enabled[i]) glEnablei(GL_BLEND, i); else glDisablei(GL_BLEND, i);
            glBlendFuncSeparatei(i, static_cast<GLenum>(_src_rgb[i]), static_cast<GLenum>(_dst_rgb[i]),
                static_cast<GLenum>(_src_alpha[i]), static_cast<GLenum>(_dst_alpha[i]));
            glBlendEquationSeparatei(i, static_cast<GLenum>(_eq_rgb[i]), static_cast<GLenum>(_eq_alpha[i]));
        }
    }

    GLStateGuard(GLStateGuard const&) = delete;
    GLStateGuard& operator=(GLStateGuard const&) = delete;

private:
    GLint _fbo{ 0 }, _program{ 0 }, _vao{ 0 };
    GLint _viewport[4]{};
    GLboolean _depth{ GL_FALSE }, _cull{ GL_FALSE };
    GLboolean _blend_enabled[2]{};
    GLint _src_rgb[2]{}, _dst_rgb[2]{}, _src_alpha[2]{}, _dst_alpha[2]{};
    GLint _eq_rgb[2]{}, _eq_alpha[2]{};
};
