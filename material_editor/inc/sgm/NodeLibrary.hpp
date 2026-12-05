#pragma once

// Built-in nodes of the language (Geometry.*, Noise.*, Color.*, Math.*, ...),
// ported from Blender's shader nodes & Unity's Shader Graph.

#include "sgm/Ast.hpp"
#include "sgm/Types.hpp"

#include <functional>
#include <map>
#include <string>
#include <vector>

namespace sgm {

// Typed GLSL expression
struct Value {
    Type type{ Type::Error };
    std::string code;
    bool trivial{ false };      // Identifier or literal: can be repeated freely
    bool literal{ false };      // Numeric literal (num holds its value)
    double num{ 0.0 };
};

// Services of the compiler offered to the node emitters
class EmitContext {
public:
    virtual ~EmitContext() = default;
    // Requests a helper of the GLSL library
    virtual void require(std::string const& helper) = 0;
    // Adds a generated helper (deduplicated by name)
    virtual void defineHelper(std::string const& name, std::string const& code,
        std::vector<std::string> const& deps) = 0;
    // Stores a value in a temporary variable when it is not trivial
    virtual Value hoist(Value const& value) = 0;
    virtual void error(std::string const& message) = 0;
};

enum class InputKind {
    Fixed,      // Exact type (after implicit conversion)
    Gen,        // Generic float/vecN: all Gen inputs of a node share one width
    Ramp,       // Color ramp literal [pos: color, ...]
};

struct NodeInput {
    std::string name;
    InputKind kind{ InputKind::Fixed };
    Type type{ Type::Float };
    std::string def_text;       // Default value (language expression), or ""
    ExprPtr def;
};

struct NodeOption {
    std::string name;
    std::vector<std::string> values;    // First one is the default
};

// Arguments given to an emitter, converted to the input types
struct EmitArgs {
    std::vector<Value> in;              // One per input, in declaration order
    std::vector<std::string> opt;       // One per option: chosen value
    std::vector<int> opt_index;         // Index of the chosen value
    Type gen{ Type::Float };            // Resolved generic type
    std::vector<std::pair<Value, Value>> ramp;  // Ramp stops (position, color)
    Type ramp_type{ Type::Vec3 };
};

struct NodeDef;
using Emitter = std::function<Value(NodeDef const&, EmitArgs&, EmitContext&)>;

struct NodeDef {
    std::string name;           // Qualified: "Noise.simplex"
    std::string signature;      // As written in the library (documentation)
    std::vector<NodeInput> inputs;
    std::vector<NodeOption> options;
    int gen_min{ 1 };
    int gen_max{ 4 };
    bool out_gen{ false };      // Output is the generic type
    Type out{ Type::Float };
    std::string tmpl;           // GLSL template, see expandTemplate()
    std::vector<std::string> helpers;
    Emitter emit;               // Custom emitter, instead of tmpl
    std::string doc;
    std::string equivalent;     // Blender / Unity node
    std::string example;        // Valid call, used by the self test & the docs

    int inputIndex(std::string const& n) const;
    int optionIndex(std::string const& n) const;
};

class NodeLibrary {
public:
    static NodeLibrary const& get();
    NodeDef const* find(std::string const& name) const;
    bool hasNamespace(std::string const& ns) const;
    std::vector<NodeDef> const& all() const noexcept { return _nodes; }
    // Closest node name, for "did you mean" hints ("" if none is close)
    std::string suggest(std::string const& name) const;
    // Errors in the library itself (defaults that don't parse): should be empty
    std::vector<Diagnostic> const& selfErrors() const noexcept { return _self_errors; }
    // Markdown reference of all the nodes
    std::string markdown() const;

private:
    NodeLibrary();
    std::vector<NodeDef> _nodes;
    std::map<std::string, size_t> _index;
    std::vector<Diagnostic> _self_errors;
    std::vector<std::string> _namespaces;

    NodeDef& _add(std::string const& name, std::string const& sig, std::string const& out,
        std::string const& tmpl, std::vector<std::string> helpers = {});
    void _geometry();
    void _texture();
    void _noise();
    void _color();
    void _math();
    void _vector();
    void _uv();
    void _shapes();
    void _utility();
    void _aliases();
};

// Replaces {input}, {T} (generic GLSL type), {N} (generic width),
// {@option} (option value), {#option} (option index) and
// {?option:alt0|alt1|...} (alternative chosen by the option) in a template.
// Inputs used more than once are hoisted to temporaries.
// Uses node.tmpl unless another template is given.
Value expandTemplate(NodeDef const& node, EmitArgs& args, EmitContext& ctx,
    std::string const* tmpl = nullptr);

// GLSL float literal ("1.0", "0.25")
std::string floatLiteral(double v);

} // namespace sgm
