#pragma once

// Syntax highlighting of SGM scripts for the editor's script panel.
// The tokenizer has no ImGui dependency; drawHighlightedInput() paints the colored
// text over an ImGui::InputTextMultiline whose own text was drawn transparent.
// Mirrors material_editor/vscode-sgm (the VS Code grammar): keep both in sync.

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace editor {

enum class Hl : uint8_t {
    Text,       // identifiers, default
    Comment,
    Keyword,    // material module import use as settings return if ...
    Storage,    // fn template param let const export texture
    Type,       // float vec3 color ...
    Number,     // numbers, true, false
    String,
    HexColor,   // #ff5a00 (also underlined with its own color)
    Function,   // calls & fn / template names
    Category,   // Geometry Noise Color ... (before the '.')
    Node,       // simplex in Noise.simplex
    NamedArg,   // name in 'name: value', settings keys
    Option,     // fbm in 'fractal: fbm', settings values
    Output,     // output.color, output.alpha ...
    Decl,       // declared param / texture / let / const names
    Punct,      // operators & punctuation
    Count
};

struct HlSpan {
    int begin;  // byte offsets in the source
    int end;
    Hl kind;
};

// Spans in source order, not overlapping. Bytes outside every span are Hl::Text.
std::vector<HlSpan> highlightSgm(std::string_view src);

// RGBA (ImU32 layout: 0xAABBGGRR) of each kind, VS Code Dark+ like
uint32_t hlColor(Hl kind);

// Parses #rgb, #rgba, #rrggbb, #rrggbbaa to an ImU32 (alpha forced opaque)
bool parseHexColor(std::string_view hex, uint32_t& out);

// Call right after ImGui::InputTextMultiline(label, &text, ...), which must have been
// drawn with a transparent ImGuiCol_Text. Returns false if the widget's child window
// wasn't found (then nothing was drawn and the caller should show the plain text).
bool drawHighlightedInput(char const* label, std::string const& text);

} // namespace editor
