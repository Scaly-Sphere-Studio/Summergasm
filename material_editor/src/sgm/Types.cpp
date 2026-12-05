#include "sgm/Types.hpp"

namespace sgm {

int width(Type type) noexcept
{
    switch (type) {
    case Type::Bool:
    case Type::Int:
    case Type::Float: return 1;
    case Type::Vec2:  return 2;
    case Type::Vec3:  return 3;
    case Type::Vec4:  return 4;
    default:          return 0;
    }
}

Type vecType(int width) noexcept
{
    switch (width) {
    case 1:  return Type::Float;
    case 2:  return Type::Vec2;
    case 3:  return Type::Vec3;
    case 4:  return Type::Vec4;
    default: return Type::Error;
    }
}

bool isNumeric(Type type) noexcept
{
    return type == Type::Int || isFloatLike(type);
}

bool isFloatLike(Type type) noexcept
{
    return type == Type::Float || type == Type::Vec2 || type == Type::Vec3 || type == Type::Vec4;
}

char const* glslName(Type type) noexcept
{
    switch (type) {
    case Type::Void:    return "void";
    case Type::Bool:    return "bool";
    case Type::Int:     return "int";
    case Type::Float:   return "float";
    case Type::Vec2:    return "vec2";
    case Type::Vec3:    return "vec3";
    case Type::Vec4:    return "vec4";
    case Type::Texture: return "sampler2DArray";
    default:            return "<error>";
    }
}

char const* typeName(Type type) noexcept
{
    switch (type) {
    case Type::Void:    return "void";
    case Type::Bool:    return "bool";
    case Type::Int:     return "int";
    case Type::Float:   return "float";
    case Type::Vec2:    return "vec2";
    case Type::Vec3:    return "vec3";
    case Type::Vec4:    return "vec4";
    case Type::Texture: return "texture";
    default:            return "<error>";
    }
}

bool parseType(std::string const& name, Type& type) noexcept
{
    if (name == "float")        type = Type::Float;
    else if (name == "int")     type = Type::Int;
    else if (name == "bool")    type = Type::Bool;
    else if (name == "vec2")    type = Type::Vec2;
    else if (name == "vec3")    type = Type::Vec3;
    else if (name == "color")   type = Type::Vec3;
    else if (name == "vec4")    type = Type::Vec4;
    else if (name == "rgba")    type = Type::Vec4;
    else if (name == "texture") type = Type::Texture;
    else return false;
    return true;
}

std::string Diagnostic::format() const
{
    std::string s = file;
    if (loc.line > 0)
        s += ":" + std::to_string(loc.line) + ":" + std::to_string(loc.col);
    s += warning ? ": warning: " : ": error: ";
    s += message;
    if (!chain.empty()) {
        s += " (imported from ";
        for (size_t i = 0; i < chain.size(); ++i)
            s += (i ? " <- " : "") + chain[i];
        s += ")";
    }
    return s;
}

} // namespace sgm
