#include "editor/SgmHighlight.hpp"
#include <imgui.h>
#include <imgui_internal.h>
#include <algorithm>
#include <cctype>
#include <cfloat>
#include <cmath>
#include <cstring>

namespace editor {

namespace {

bool isIdStart(char c) { return std::isalpha(static_cast<unsigned char>(c)) || c == '_'; }
bool isId(char c) { return std::isalnum(static_cast<unsigned char>(c)) || c == '_'; }
bool isDigit(char c) { return std::isdigit(static_cast<unsigned char>(c)) != 0; }
bool isHex(char c) { return std::isxdigit(static_cast<unsigned char>(c)) != 0; }

template <size_t N>
bool oneOf(std::string_view w, std::string_view const (&list)[N])
{
    return std::find(std::begin(list), std::end(list), w) != std::end(list);
}

constexpr std::string_view kKeywords[] = {
    "material", "module", "import", "use", "as", "settings", "return", "range",
    "if", "else", "for", "while", "do", "break", "continue", "discard", "in", "out", "inout", "uniform",
};
constexpr std::string_view kStorage[] = { "fn", "template", "param", "let", "const", "export", "texture", "glsl" };
constexpr std::string_view kTypes[] = {
    "float", "int", "bool", "vec2", "vec3", "vec4", "color", "rgba", "void",
    "mat2", "mat3", "mat4", "ivec2", "ivec3", "ivec4", "sampler2DArray",
};
constexpr std::string_view kCategories[] = { "Geometry", "Texture", "Noise", "Color", "Math", "Vector", "UV", "Shapes", "Utility" };

// What the next identifier is, from the previous tokens
enum class Expect { None, Member, Node, OutputMember, FnName, Decl, ParamType, GlslType, Option };

} // namespace

std::vector<HlSpan> highlightSgm(std::string_view s)
{
    std::vector<HlSpan> out;
    int const n = static_cast<int>(s.size());
    int i = 0;
    Expect expect = Expect::None;
    bool glsl_pending = false;  // 'glsl' seen, waiting for 'fn'
    char prev = 0;              // previous significant char ('a' for identifiers & numbers)
    Hl prev_kind = Hl::Text;

    auto push = [&](int b, int e, Hl k) {
        if (k != Hl::Text)
            out.push_back({ b, e, k });
        prev_kind = k;
    };
    auto skipBlanks = [&](int j) {
        while (j < n && (s[j] == ' ' || s[j] == '\t'))
            ++j;
        return j;
    };

    while (i < n) {
        char const c = s[i];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
            ++i;
            continue;
        }
        // Comments
        if (c == '/' && i + 1 < n && s[i + 1] == '/') {
            size_t e = s.find('\n', i);
            int const end = e == std::string_view::npos ? n : static_cast<int>(e);
            out.push_back({ i, end, Hl::Comment });
            i = end;
            continue;
        }
        if (c == '/' && i + 1 < n && s[i + 1] == '*') {
            size_t e = s.find("*/", i + 2);
            int const end = e == std::string_view::npos ? n : static_cast<int>(e) + 2;
            out.push_back({ i, end, Hl::Comment });
            i = end;
            continue;
        }
        // Strings
        if (c == '"') {
            int j = i + 1;
            while (j < n && s[j] != '"' && s[j] != '\n')
                j += s[j] == '\\' ? 2 : 1;
            if (j < n && s[j] == '"')
                ++j;
            j = std::min(j, n);
            push(i, j, Hl::String);
            prev = 'a';
            expect = Expect::None;
            i = j;
            continue;
        }
        // Hex colors
        if (c == '#') {
            int j = i + 1;
            while (j < n && isHex(s[j]))
                ++j;
            int const len = j - i - 1;
            bool const ok = (len == 3 || len == 4 || len == 6 || len == 8) && !(j < n && isId(s[j]));
            push(i, j, ok ? Hl::HexColor : Hl::Punct);
            prev = 'a';
            expect = Expect::None;
            i = std::max(j, i + 1);
            continue;
        }
        // Numbers
        if (isDigit(c) || (c == '.' && i + 1 < n && isDigit(s[i + 1]))) {
            int j = i;
            while (j < n && (isDigit(s[j]) || s[j] == '.'))
                ++j;
            if (j < n && (s[j] == 'e' || s[j] == 'E')) {
                int k = j + 1;
                if (k < n && (s[k] == '+' || s[k] == '-'))
                    ++k;
                if (k < n && isDigit(s[k])) {
                    j = k;
                    while (j < n && isDigit(s[j]))
                        ++j;
                }
            }
            push(i, j, Hl::Number);
            prev = 'a';
            expect = Expect::None;
            i = j;
            continue;
        }
        // Identifiers
        if (isIdStart(c)) {
            int j = i;
            while (j < n && isId(s[j]))
                ++j;
            std::string_view const w = s.substr(i, j - i);
            int const k = skipBlanks(j);
            char const nc = k < n ? s[k] : 0;
            bool const named = nc == ':' && prev != '?';
            Expect next = Expect::None;
            Hl kind = Hl::Text;

            if (expect == Expect::Node)
                kind = Hl::Node;
            else if (expect == Expect::OutputMember)
                kind = Hl::Output;
            else if (expect == Expect::FnName)
                kind = Hl::Function;
            else if (expect == Expect::Decl)
                kind = Hl::Decl;
            else if (expect == Expect::ParamType)
                kind = Hl::Type, next = Expect::Decl;
            else if (expect == Expect::GlslType)
                kind = Hl::Type, next = Expect::FnName;
            else if (expect == Expect::Member)
                kind = nc == '(' ? Hl::Function : Hl::Text;
            else if (named)
                kind = Hl::NamedArg;
            else if (expect == Expect::Option && nc != '(' && nc != '.')
                kind = Hl::Option;
            else if (nc == '.' && oneOf(w, kCategories))
                kind = Hl::Category, next = Expect::Node;
            else if (w == "output" && nc == '.')
                kind = Hl::Keyword, next = Expect::OutputMember;
            else if (w == "true" || w == "false")
                kind = Hl::Number;
            else if (w == "fn") {
                kind = Hl::Storage;
                next = glsl_pending ? Expect::GlslType : Expect::FnName;
            }
            else if (w == "template")
                kind = Hl::Storage, next = Expect::FnName;
            else if (w == "param")
                kind = Hl::Storage, next = Expect::ParamType;
            else if (w == "let" || w == "const" || w == "texture")
                kind = Hl::Storage, next = Expect::Decl;
            else if (oneOf(w, kStorage))
                kind = Hl::Storage;
            else if (w == "as")
                kind = Hl::Keyword, next = Expect::Decl;
            else if (oneOf(w, kKeywords) && (w != "range" || nc == '('))
                kind = Hl::Keyword;
            else if (oneOf(w, kTypes))
                kind = Hl::Type;
            else if (nc == '(')
                kind = Hl::Function;

            glsl_pending = w == "glsl";
            push(i, j, kind);
            prev = 'a';
            expect = next;
            i = j;
            continue;
        }
        // Punctuation & operators
        if (c == '.') {
            // Keep Node / OutputMember set by the identifier before the dot
            if (expect != Expect::Node && expect != Expect::OutputMember)
                expect = Expect::Member;
        }
        else if (c == ':') {
            expect = prev_kind == Hl::NamedArg ? Expect::Option : Expect::None;
        }
        else if (c == '-' && i + 1 < n && s[i + 1] == '>') {
            push(i, i + 2, Hl::Punct);
            prev = '>';
            expect = Expect::None;
            i += 2;
            continue;
        }
        else {
            expect = Expect::None;
        }
        push(i, i + 1, Hl::Punct);
        prev = c;
        ++i;
    }
    return out;
}

uint32_t hlColor(Hl kind)
{
    switch (kind) {
    case Hl::Comment:  return IM_COL32(106, 153, 85, 255);   // #6a9955
    case Hl::Keyword:  return IM_COL32(197, 134, 192, 255);  // #c586c0
    case Hl::Storage:  return IM_COL32(86, 156, 214, 255);   // #569cd6
    case Hl::Type:     return IM_COL32(78, 201, 176, 255);   // #4ec9b0
    case Hl::Number:   return IM_COL32(181, 206, 168, 255);  // #b5cea8
    case Hl::String:   return IM_COL32(206, 145, 120, 255);  // #ce9178
    case Hl::HexColor: return IM_COL32(206, 145, 120, 255);
    case Hl::Function: return IM_COL32(220, 220, 170, 255);  // #dcdcaa
    case Hl::Category: return IM_COL32(78, 201, 176, 255);
    case Hl::Node:     return IM_COL32(220, 220, 170, 255);
    case Hl::NamedArg: return IM_COL32(156, 220, 254, 255);  // #9cdcfe
    case Hl::Option:   return IM_COL32(79, 193, 255, 255);   // #4fc1ff
    case Hl::Output:   return IM_COL32(255, 160, 90, 255);
    case Hl::Decl:     return IM_COL32(156, 220, 254, 255);
    case Hl::Punct:    return IM_COL32(180, 180, 180, 255);
    default:           return IM_COL32(212, 212, 212, 255);  // #d4d4d4
    }
}

bool parseHexColor(std::string_view hex, uint32_t& out)
{
    if (!hex.empty() && hex[0] == '#')
        hex.remove_prefix(1);
    auto nib = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    int r, g, b;
    if (hex.size() == 3 || hex.size() == 4) {
        r = nib(hex[0]) * 17, g = nib(hex[1]) * 17, b = nib(hex[2]) * 17;
    }
    else if (hex.size() == 6 || hex.size() == 8) {
        r = nib(hex[0]) * 16 + nib(hex[1]);
        g = nib(hex[2]) * 16 + nib(hex[3]);
        b = nib(hex[4]) * 16 + nib(hex[5]);
    }
    else {
        return false;
    }
    if (r < 0 || g < 0 || b < 0)
        return false;
    out = IM_COL32(r, g, b, 255);
    return true;
}

bool drawHighlightedInput(char const* label, std::string const& text)
{
    ImGuiContext& g = *GImGui;
    ImGuiWindow* parent = ImGui::GetCurrentWindow();
    ImGuiID const id = ImGui::GetItemID();
    if (!parent || id == 0)
        return false;

    // InputTextMultiline draws in a child window named "<parent>/<label>_<id hex>"
    char suffix[512];
    ImFormatString(suffix, sizeof(suffix), "/%s_%08X", label, id);
    size_t const suffix_len = std::strlen(suffix);
    ImGuiWindow* child = nullptr;
    for (ImGuiWindow* w : g.Windows) {
        if (!w || !w->Name || w->ParentWindow != parent || w->LastFrameActive != g.FrameCount)
            continue;
        size_t const len = std::strlen(w->Name);
        if (w->ChildId == id || (len >= suffix_len && std::strcmp(w->Name + len - suffix_len, suffix) == 0)) {
            child = w;
            break;
        }
    }
    if (!child || !child->DrawList)
        return false;

    ImFont* const font = ImGui::GetFont();
    float const fs = ImGui::GetFontSize();
    if (!font || fs <= 0.f)
        return false;

    // Same origin as ImGui: child pos + frame padding - scroll (horizontal scroll only while editing)
    float scroll_x = 0.f;
    if (g.ActiveId == id)
        if (ImGuiInputTextState* st = ImGui::GetInputTextState(id))
            scroll_x = st->Scroll.x;
    ImVec2 const origin(child->Pos.x + g.Style.FramePadding.x - scroll_x,
                        child->Pos.y + g.Style.FramePadding.y - child->Scroll.y);

    ImRect const clip = child->InnerClipRect;
    int const first_line = std::max(0, static_cast<int>(std::floor((clip.Min.y - origin.y) / fs)) - 1);
    int const last_line = static_cast<int>(std::ceil((clip.Max.y - origin.y) / fs)) + 1;

    std::vector<HlSpan> const spans = highlightSgm(text);
    ImDrawList* dl = child->DrawList;
    dl->PushClipRect(clip.Min, clip.Max, true);

    char const* const base = text.c_str();
    int const n = static_cast<int>(text.size());
    size_t si = 0;
    int line = 0;
    int ls = 0;
    while (ls <= n && line <= last_line) {
        int le = ls;
        while (le < n && text[le] != '\n')
            ++le;
        if (line >= first_line) {
            float x = origin.x;
            float const y = origin.y + line * fs;
            int p = ls;
            while (p < le) {
                while (si < spans.size() && spans[si].end <= p)
                    ++si;
                Hl kind = Hl::Text;
                int seg_end = le;
                if (si < spans.size() && spans[si].begin <= p) {
                    kind = spans[si].kind;
                    seg_end = std::min(le, spans[si].end);
                }
                else if (si < spans.size()) {
                    seg_end = std::min(le, spans[si].begin);
                }
                float const w = font->CalcTextSizeA(fs, FLT_MAX, 0.f, base + p, base + seg_end).x;
                if (x + w >= clip.Min.x && x <= clip.Max.x) {
                    dl->AddText(font, fs, ImVec2(x, y), hlColor(kind), base + p, base + seg_end);
                    uint32_t swatch;
                    if (kind == Hl::HexColor && parseHexColor(std::string_view(base + p, seg_end - p), swatch))
                        dl->AddRectFilled(ImVec2(x, y + fs - 1.f), ImVec2(x + w, y + fs + 1.f), swatch);
                }
                x += w;
                p = seg_end;
            }
        }
        ls = le + 1;
        ++line;
    }

    dl->PopClipRect();
    return true;
}

} // namespace editor
