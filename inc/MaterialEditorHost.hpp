#pragma once

// Summergasm host of the material editor (material_editor/ folder).
// Lua: material_editor(name), material_editor_new(name, template),
//      material_editor_on_compiled(function(name, shader, uniforms) end)

namespace sol { class state; }

void material_editor_setup_lua(sol::state& lua);
// Frame of the editor window (nothing when closed). Once per main loop frame.
void material_editor_update();
// Before the game windows close
void material_editor_free();
