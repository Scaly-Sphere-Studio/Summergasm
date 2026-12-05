#include "sgm/Compiler.hpp"
#include "sgm/Ast.hpp"
#include "sgm/GlslLibrary.hpp"
#include "sgm/NodeLibrary.hpp"

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <fstream>
#include <list>
#include <map>
#include <memory>
#include <set>
#include <sstream>

namespace fs = std::filesystem;

namespace sgm {

std::string Result::diagnosticsText() const
{
    std::string s;
    for (auto const& d : diagnostics)
        s += d.format() + "\n";
    return s;
}

size_t Result::errorCount() const
{
    return static_cast<size_t>(std::count_if(diagnostics.begin(), diagnostics.end(),
        [](Diagnostic const& d) { return !d.warning; }));
}

std::string const& vertexShader()
{
    static std::string const vs = vertex_shader;
    return vs;
}

std::string nodeReference()
{
    return NodeLibrary::get().markdown();
}

namespace {

// ================================================================ Internal structures

struct Module;
struct FnInfo;

struct Unit {
    std::set<std::string> helpers;
    std::vector<FnInfo*> fns;

    void addFn(FnInfo* f)
    {
        if (std::find(fns.begin(), fns.end(), f) == fns.end())
            fns.push_back(f);
    }
    void merge(Unit const& other)
    {
        helpers.insert(other.helpers.begin(), other.helpers.end());
        for (FnInfo* f : other.fns)
            addFn(f);
    }
};

struct FnInfo {
    std::string name;
    std::string glsl_name;
    Module* module{ nullptr };
    std::vector<Type> ptypes;
    std::vector<std::string> pnames;
    std::vector<ExprPtr> pdefs;
    Type ret{ Type::Error };
    std::string code;
    Unit unit;
    bool glsl{ false };
};

struct ConstInfo {
    Value value;
    Unit unit;
};

struct TemplateInfo {
    Stmt const* stmt{ nullptr };
    Module* module{ nullptr };
};

struct Scope;

struct Symbol {
    enum class Kind { Value, Const, Fn, Template, Module, Namespace };
    Kind kind{ Kind::Value };
    Value value;
    ConstInfo* cst{ nullptr };
    FnInfo* fn{ nullptr };
    TemplateInfo* tmpl{ nullptr };
    Module* module{ nullptr };
    std::shared_ptr<Scope> ns;
};

struct Scope {
    Scope* parent{ nullptr };
    std::map<std::string, Symbol> names;

    Symbol const* find(std::string const& n) const
    {
        for (Scope const* s = this; s; s = s->parent) {
            auto it = s->names.find(n);
            if (it != s->names.end())
                return &it->second;
        }
        return nullptr;
    }
    Symbol const* findLocal(std::string const& n) const
    {
        auto it = names.find(n);
        return it == names.end() ? nullptr : &it->second;
    }
};

struct Module {
    fs::path path;
    fs::path dir;
    std::string display;
    std::string name;
    std::string prefix;
    std::string source;
    FileAst ast;
    Scope scope;
    std::map<std::string, Symbol> exports;
    std::list<FnInfo> fns;
    std::list<ConstInfo> consts;
    std::list<TemplateInfo> templates;
    std::vector<std::string> chain;
    bool is_root{ false };
    bool is_module{ false };
};

struct Ctx {
    Module* module{ nullptr };
    Scope* scope{ nullptr };
    Unit* unit{ nullptr };
    std::string* pre{ nullptr };    // Temporaries of the current statement (null: no hoisting)
    std::string indent{ "    " };
    bool in_body{ false };          // output.* can be read
    SourceLoc loc;
};

// Environment of a material or template body
struct BodyEnv {
    Module* module{ nullptr };
    Scope* scope{ nullptr };        // Where lets go
    Scope* decl_scope{ nullptr };   // Where params & textures go
    std::string prefix;             // GLSL name prefix ("burn_")
    std::string display_prefix;     // UI name prefix ("burn.")
    struct Arg { Value value; SourceLoc loc; bool used{ false }; };
    std::map<std::string, Arg>* args{ nullptr };
    Scope* exports{ nullptr };
    int depth{ 0 };
};

std::string sanitize(std::string const& s)
{
    std::string out;
    for (char c : s) {
        unsigned char const u = static_cast<unsigned char>(c);
        out += std::isalnum(u) ? static_cast<char>(std::tolower(u)) : '_';
    }
    if (out.empty() || std::isdigit(static_cast<unsigned char>(out[0])))
        out = "m" + out;
    return out;
}

std::string join(std::vector<std::string> const& parts, size_t count, char const* sep = ".")
{
    std::string s;
    for (size_t i = 0; i < count && i < parts.size(); ++i) {
        if (i) s += sep;
        s += parts[i];
    }
    return s;
}

// Ident or Member chain of identifiers ("Noise.simplex", "burn.edge.x")
bool qualifiedPath(Expr const& e, std::vector<std::string>& path)
{
    if (e.kind == Expr::Kind::Ident) {
        path.push_back(e.text);
        return true;
    }
    if (e.kind == Expr::Kind::Member && e.kids.size() == 1 && e.kids[0]) {
        if (!qualifiedPath(*e.kids[0], path))
            return false;
        path.push_back(e.text);
        return true;
    }
    return false;
}

bool readDisk(fs::path const& p, std::string& out)
{
    std::ifstream f(p, std::ios::binary);
    if (!f)
        return false;
    std::ostringstream ss;
    ss << f.rdbuf();
    out = ss.str();
    return true;
}

struct OutputField { char const* name; Type type; };
OutputField const output_fields[] = {
    { "color", Type::Vec3 }, { "alpha", Type::Float }, { "emission", Type::Vec3 },
    { "normal", Type::Vec3 }, { "roughness", Type::Float }, { "metallic", Type::Float },
};

Type outputType(std::string const& name)
{
    for (auto const& f : output_fields)
        if (name == f.name)
            return f.type;
    return Type::Error;
}

// ================================================================ Compiler

class Compiler : public EmitContext {
public:
    explicit Compiler(CompileOptions const& opts) : _opts(opts) {}
    Result run(std::string const& source, fs::path const& path);

    // EmitContext
    void require(std::string const& helper) override;
    void defineHelper(std::string const& name, std::string const& code, std::vector<std::string> const& deps) override;
    Value hoist(Value const& value) override;
    void error(std::string const& message) override;

private:
    CompileOptions const& _opts;
    Result _r;
    std::list<Module> _modules;
    std::map<std::string, Module*> _by_path;
    std::vector<Module*> _loading;
    std::set<std::string> _prefixes;
    std::vector<FnInfo*> _fn_order;
    std::map<std::string, GlslHelper> _dyn_helpers;
    std::string _body;
    std::string _uniforms;
    std::set<std::string> _uniform_names;
    std::set<std::string> _param_names;
    Unit _root_unit;
    Scope _library_scope;
    Ctx* _ctx{ nullptr };
    int _temps{ 0 };
    fs::path _root_dir;

    void _error(Module const* m, SourceLoc loc, std::string const& msg, bool warning = false);
    bool _read(fs::path const& p, std::string& out);
    std::string _display(fs::path const& p) const;
    void _setPrefix(Module& m);

    void _processModule(Module& m);
    void _import(Module& m, Stmt const& s);
    void _declareFn(Module& m, Stmt const& s);
    void _declareGlslFn(Module& m, Stmt const& s);
    ConstInfo* _declareConst(Module& m, Stmt const& s, Scope& scope, Unit* user);
    void _declareTemplate(Module& m, Stmt const& s);
    bool _checkFree(Module& m, Scope& scope, std::string const& name, SourceLoc loc);

    void _bodyStmt(Stmt const& s, BodyEnv& env);
    void _param(Stmt const& s, BodyEnv& env, Ctx& c);
    void _texture(Stmt const& s, BodyEnv& env);
    void _use(Stmt const& s, BodyEnv& env, Ctx& c);
    void _settings(Module& m, Stmt const& s);

    Value _expr(ExprPtr const& e, Ctx& c);
    Value _resolve(std::vector<std::string> const& path, SourceLoc loc, Ctx& c);
    Value _call(Expr const& e, Ctx& c);
    Value _callNode(NodeDef const& node, Expr const* call, SourceLoc loc, Ctx& c);
    Value _callFn(FnInfo& f, Expr const& call, Ctx& c);
    Value _construct(std::string const& name, Expr const& call, Ctx& c);
    Value _binary(Expr const& e, Ctx& c);
    Value _swizzle(Value v, std::string const& s, SourceLoc loc, Ctx& c);
    Value _convert(Value const& v, Type to, SourceLoc loc, Ctx& c, std::string const& what);
    Symbol const* _lookupQualified(std::vector<std::string> const& path, size_t& used, Ctx& c);

    bool _constEval(ExprPtr const& e, float out[4], int& comps);
    std::string _assemble(Module& root);
    void _emitHelper(std::string const& name, std::set<std::string>& done, std::string& out, Module& root);
};

// ---------------------------------------------------------------- Diagnostics & files

void Compiler::_error(Module const* m, SourceLoc loc, std::string const& msg, bool warning)
{
    Diagnostic d;
    d.file = m ? m->display : "";
    d.loc = loc;
    d.message = msg;
    d.warning = warning;
    if (m)
        d.chain = m->chain;
    _r.diagnostics.push_back(std::move(d));
}

bool Compiler::_read(fs::path const& p, std::string& out)
{
    if (_opts.read_file && _opts.read_file(p, out))
        return true;
    return readDisk(p, out);
}

std::string Compiler::_display(fs::path const& p) const
{
    if (p.empty())
        return "<unsaved>";
    std::error_code ec;
    if (!_root_dir.empty()) {
        fs::path rel = p.lexically_relative(_root_dir);
        std::string s = rel.generic_string();
        if (!s.empty() && s.rfind("..", 0) != 0)
            return s;
    }
    return p.filename().generic_string();
}

void Compiler::_setPrefix(Module& m)
{
    std::string base = sanitize(m.name);
    std::string p = base;
    for (int i = 2; _prefixes.count(p); ++i)
        p = base + std::to_string(i);
    _prefixes.insert(p);
    m.prefix = p;
}

// ---------------------------------------------------------------- EmitContext

void Compiler::require(std::string const& helper)
{
    if (_ctx && _ctx->unit)
        _ctx->unit->helpers.insert(helper);
}

void Compiler::defineHelper(std::string const& name, std::string const& code, std::vector<std::string> const& deps)
{
    if (!_dyn_helpers.count(name))
        _dyn_helpers[name] = { code, deps };
    require(name);
}

Value Compiler::hoist(Value const& v)
{
    if (v.trivial || v.type == Type::Texture || v.type == Type::Error || !_ctx || !_ctx->pre)
        return v;
    std::string const name = "_t" + std::to_string(_temps++);
    *_ctx->pre += _ctx->indent + glslName(v.type) + " " + name + " = " + v.code + ";\n";
    Value out = v;
    out.code = name;
    out.trivial = true;
    out.literal = false;
    return out;
}

void Compiler::error(std::string const& message)
{
    _error(_ctx ? _ctx->module : nullptr, _ctx ? _ctx->loc : SourceLoc{}, message);
}

// ---------------------------------------------------------------- Modules

bool Compiler::_checkFree(Module& m, Scope& scope, std::string const& name, SourceLoc loc)
{
    if (scope.findLocal(name)) {
        _error(&m, loc, "'" + name + "' is already defined");
        return false;
    }
    if (name == "output" || name == "true" || name == "false") {
        _error(&m, loc, "'" + name + "' is a reserved name");
        return false;
    }
    return true;
}

void Compiler::_processModule(Module& m)
{
    // Body of the root material: lets & outputs go to sgm_material()
    Scope body_scope;
    body_scope.parent = &m.scope;
    BodyEnv env;
    env.module = &m;
    env.scope = &body_scope;
    env.decl_scope = &m.scope;

    for (StmtPtr const& sp : m.ast.stmts) {
        if (!sp)
            continue;
        Stmt const& s = *sp;
        switch (s.kind) {
        case Stmt::Kind::Import:
            _import(m, s);
            break;
        case Stmt::Kind::Fn:
            _declareFn(m, s);
            break;
        case Stmt::Kind::GlslFn:
            _declareGlslFn(m, s);
            break;
        case Stmt::Kind::Template:
            _declareTemplate(m, s);
            break;
        case Stmt::Kind::Const:
            if (_checkFree(m, m.scope, s.name, s.loc)) {
                ConstInfo* ci = _declareConst(m, s, m.scope, nullptr);
                Symbol sym;
                sym.kind = Symbol::Kind::Const;
                sym.cst = ci;
                m.scope.names[s.name] = sym;
                m.exports[s.name] = sym;
            }
            break;
        case Stmt::Kind::Settings:
            if (m.is_module)
                _error(&m, s.loc, "'settings' is only allowed in a material");
            else
                _settings(m, s);
            break;
        case Stmt::Kind::Return:
            _error(&m, s.loc, "'return' is only allowed in a function");
            break;
        default:
            if (m.is_module) {
                _error(&m, s.loc, "only fn, glsl fn, const, template & import are allowed in a module: "
                    "put material statements in a template");
                break;
            }
            _bodyStmt(s, env);
            break;
        }
    }
}

void Compiler::_import(Module& m, Stmt const& s)
{
    fs::path rel = s.path;
    if (!rel.has_extension())
        rel += ".sgm";
    std::vector<fs::path> candidates;
    candidates.push_back(m.dir / rel);
    for (auto const& dir : _opts.module_paths)
        candidates.push_back(dir / rel);
    // On failure, the alias still exists as an error value: no cascade of errors
    auto poison = [&]() {
        std::string const alias = !s.alias.empty() ? s.alias : fs::path(s.path).stem().string();
        if (!m.scope.findLocal(alias)) {
            Symbol sym;
            sym.value.type = Type::Error;
            m.scope.names[alias] = sym;
        }
    };
    fs::path found;
    std::error_code ec;
    for (auto const& c : candidates) {
        if (fs::is_regular_file(c, ec)) {
            fs::path const canon = fs::weakly_canonical(c, ec);
            // A file never imports itself: "dissolve.sgm" importing "dissolve" means the module
            if (!m.path.empty() && canon == m.path)
                continue;
            found = canon;
            break;
        }
    }
    if (found.empty()) {
        std::string searched;
        for (auto const& c : candidates)
            searched += "\n    " + c.lexically_normal().generic_string();
        _error(&m, s.loc, "module \"" + s.path + "\" not found, searched:" + searched);
        poison();
        return;
    }
    std::string const key = found.generic_string();

    for (Module* l : _loading) {
        if (l->path.generic_string() == key) {
            std::string cycle;
            bool in = false;
            for (Module* x : _loading) {
                if (x == l) in = true;
                if (in) cycle += x->display + " -> ";
            }
            cycle += l->display;
            _error(&m, s.loc, "import cycle: " + cycle);
            poison();
            return;
        }
    }

    Module* mod = nullptr;
    auto it = _by_path.find(key);
    if (it != _by_path.end()) {
        mod = it->second;
    }
    else {
        Module& nm = _modules.emplace_back();
        mod = &nm;
        nm.path = found;
        nm.dir = found.parent_path();
        nm.display = _display(found);
        nm.chain.push_back(m.display + ":" + std::to_string(s.loc.line));
        nm.chain.insert(nm.chain.end(), m.chain.begin(), m.chain.end());
        nm.is_module = true;
        _by_path[key] = mod;
        _r.dependencies.push_back(found);
        if (!_read(found, nm.source)) {
            _error(&m, s.loc, "can't read module \"" + key + "\"");
            poison();
            return;
        }
        size_t const first = _r.diagnostics.size();
        Parser parser(nm.source, nm.display, _r.diagnostics);
        nm.ast = parser.parseFile();
        for (size_t i = first; i < _r.diagnostics.size(); ++i)
            _r.diagnostics[i].chain = nm.chain;
        if (nm.ast.header == "material") {
            _error(&m, s.loc, "\"" + s.path + "\" is a material: only modules can be imported");
            poison();
            return;
        }
        nm.name = nm.ast.name.empty() ? found.stem().string() : nm.ast.name;
        _setPrefix(nm);
        _loading.push_back(mod);
        _processModule(nm);
        _loading.pop_back();
    }

    std::string const alias = s.alias.empty() ? mod->name : s.alias;
    if (_checkFree(m, m.scope, alias, s.loc)) {
        Symbol sym;
        sym.kind = Symbol::Kind::Module;
        sym.module = mod;
        m.scope.names[alias] = sym;
    }
    if (s.use_all) {
        for (auto const& [name, sym] : mod->exports) {
            if (m.scope.findLocal(name))
                _error(&m, s.loc, "'" + name + "' from \"" + s.path + "\" is hidden by an existing name", true);
            else
                m.scope.names[name] = sym;
        }
    }
}

void Compiler::_declareFn(Module& m, Stmt const& s)
{
    if (!_checkFree(m, m.scope, s.name, s.loc))
        return;
    FnInfo& f = m.fns.emplace_back();
    f.name = s.name;
    f.glsl_name = "sgm_" + m.prefix + "_" + sanitize(s.name);
    f.module = &m;

    Scope fscope;
    fscope.parent = &m.scope;
    std::string sig;
    for (auto const& p : s.params) {
        Type t;
        if (!parseType(p.type, t)) {
            _error(&m, p.loc, "unknown type '" + p.type + "' (float, int, bool, vec2, vec3, vec4, color, texture)");
            t = Type::Error;
        }
        if (fscope.findLocal(p.name))
            _error(&m, p.loc, "parameter '" + p.name + "' is already defined");
        f.ptypes.push_back(t);
        f.pnames.push_back(p.name);
        f.pdefs.push_back(p.def);
        Symbol sym;
        sym.value.type = t;
        sym.value.code = "p_" + p.name;
        sym.value.trivial = true;
        fscope.names[p.name] = sym;
        if (!sig.empty()) sig += ", ";
        sig += std::string(glslName(t)) + " p_" + p.name;
    }
    if (!parseType(s.type, f.ret) || f.ret == Type::Texture) {
        _error(&m, s.loc, "invalid return type '" + s.type + "'");
        f.ret = Type::Error;
    }

    std::string code = std::string(glslName(f.ret)) + " " + f.glsl_name + "(" + sig + ")\n{\n";
    Ctx c;
    c.module = &m;
    c.scope = &fscope;
    c.unit = &f.unit;
    bool returned = false;
    for (size_t i = 0; i < s.body.size(); ++i) {
        Stmt const& b = *s.body[i];
        std::string pre;
        c.pre = &pre;
        c.loc = b.loc;
        if (returned) {
            _error(&m, b.loc, "statement after 'return'");
            break;
        }
        if (b.kind == Stmt::Kind::Let) {
            if (!_checkFree(m, fscope, b.name, b.loc))
                continue;
            Value v = _expr(b.value, c);
            Symbol sym;
            if (v.type == Type::Texture) {
                sym.value = v;
            }
            else {
                sym.value.type = v.type;
                sym.value.code = "l_" + b.name;
                sym.value.trivial = true;
                if (v.type != Type::Error)
                    code += pre + "    " + glslName(v.type) + " l_" + b.name + " = " + v.code + ";\n";
            }
            fscope.names[b.name] = sym;
        }
        else if (b.kind == Stmt::Kind::Const) {
            if (_checkFree(m, fscope, b.name, b.loc)) {
                Symbol sym;
                sym.kind = Symbol::Kind::Const;
                sym.cst = _declareConst(m, b, fscope, nullptr);
                fscope.names[b.name] = sym;
            }
        }
        else if (b.kind == Stmt::Kind::Return) {
            Value v = _convert(_expr(b.value, c), f.ret, b.loc, c, "return value of '" + s.name + "'");
            code += pre + "    return " + v.code + ";\n";
            returned = true;
        }
    }
    if (!returned)
        _error(&m, s.loc, "function '" + s.name + "' must end with 'return'");
    f.code = code + "}\n";
    _fn_order.push_back(&f);

    Symbol sym;
    sym.kind = Symbol::Kind::Fn;
    sym.fn = &f;
    m.scope.names[s.name] = sym;
    m.exports[s.name] = sym;
}

void Compiler::_declareGlslFn(Module& m, Stmt const& s)
{
    if (!_checkFree(m, m.scope, s.name, s.loc))
        return;
    FnInfo& f = m.fns.emplace_back();
    f.name = s.name;
    f.glsl_name = s.name;
    f.module = &m;
    f.glsl = true;
    std::string sig;
    for (auto const& p : s.params) {
        Type t;
        if (!parseType(p.type, t)) {
            _error(&m, p.loc, "unknown type '" + p.type + "'");
            t = Type::Error;
        }
        f.ptypes.push_back(t);
        f.pnames.push_back(p.name);
        f.pdefs.push_back(nullptr);
        if (!sig.empty()) sig += ", ";
        sig += std::string(glslName(t)) + " " + p.name;
    }
    if (!parseType(s.type, f.ret) || f.ret == Type::Texture) {
        _error(&m, s.loc, "invalid return type '" + s.type + "'");
        f.ret = Type::Error;
    }
    f.code = std::string(glslName(f.ret)) + " " + s.name + "(" + sig + ")\n{" + s.raw + "}\n";
    _fn_order.push_back(&f);
    Symbol sym;
    sym.kind = Symbol::Kind::Fn;
    sym.fn = &f;
    m.scope.names[s.name] = sym;
    m.exports[s.name] = sym;
}

ConstInfo* Compiler::_declareConst(Module& m, Stmt const& s, Scope& scope, Unit*)
{
    ConstInfo& ci = m.consts.emplace_back();
    Ctx c;
    c.module = &m;
    c.scope = &scope;
    c.unit = &ci.unit;
    c.pre = nullptr;
    c.loc = s.loc;
    Value v = _expr(s.value, c);
    if (!s.type.empty()) {
        Type t;
        if (!parseType(s.type, t))
            _error(&m, s.loc, "unknown type '" + s.type + "'");
        else
            v = _convert(v, t, s.loc, c, "const '" + s.name + "'");
    }
    ci.value = v;
    return &ci;
}

void Compiler::_declareTemplate(Module& m, Stmt const& s)
{
    if (!_checkFree(m, m.scope, s.name, s.loc))
        return;
    TemplateInfo& t = m.templates.emplace_back();
    t.stmt = &s;
    t.module = &m;
    Symbol sym;
    sym.kind = Symbol::Kind::Template;
    sym.tmpl = &t;
    m.scope.names[s.name] = sym;
    m.exports[s.name] = sym;
}

void Compiler::_settings(Module& m, Stmt const& s)
{
    for (auto const& [key, e] : s.settings) {
        auto ident = [&]() -> std::string {
            if (e && (e->kind == Expr::Kind::Ident || e->kind == Expr::Kind::String))
                return e->text;
            // Unquoted file names: teapot.obj
            std::vector<std::string> path;
            if (e && qualifiedPath(*e, path))
                return join(path, path.size());
            return "";
        };
        auto bad = [&](char const* allowed) {
            _error(&m, e ? e->loc : s.loc, "invalid value for '" + key + "' (expected " + allowed + ")");
        };
        if (key == "blend") {
            std::string v = ident();
            if (v == "opaque") _r.settings.blend = Blend::Opaque;
            else if (v == "alpha") _r.settings.blend = Blend::Alpha;
            else if (v == "alpha_clip") _r.settings.blend = Blend::AlphaClip;
            else if (v == "additive") _r.settings.blend = Blend::Additive;
            else bad("opaque, alpha, alpha_clip or additive");
        }
        else if (key == "lighting") {
            std::string v = ident();
            if (v == "lit") _r.settings.lit = true;
            else if (v == "unlit") _r.settings.lit = false;
            else bad("lit or unlit");
        }
        else if (key == "cull") {
            std::string v = ident();
            if (v == "back") _r.settings.cull_back = true;
            else if (v == "none") _r.settings.cull_back = false;
            else bad("back or none");
        }
        else if (key == "alpha_clip_threshold") {
            float vals[4];
            int comps = 0;
            if (_constEval(e, vals, comps) && comps == 1)
                _r.settings.alpha_clip = vals[0];
            else
                bad("a number");
        }
        else if (key == "preview") {
            std::string v = ident();
            if (v.empty()) bad("card, sphere, cube or a model file name");
            else _r.settings.preview = v;
        }
        else {
            _error(&m, s.loc, "unknown setting '" + key + "' (blend, lighting, cull, alpha_clip_threshold, preview)", true);
        }
    }
}

// ---------------------------------------------------------------- Bodies (material & templates)

void Compiler::_bodyStmt(Stmt const& s, BodyEnv& env)
{
    Module& m = *env.module;
    std::string pre;
    Ctx c;
    c.module = &m;
    c.scope = env.scope;
    c.unit = &_root_unit;
    c.pre = &pre;
    c.in_body = true;
    c.loc = s.loc;

    switch (s.kind) {
    case Stmt::Kind::Param:
        _param(s, env, c);
        break;
    case Stmt::Kind::Texture:
        _texture(s, env);
        break;
    case Stmt::Kind::Let: {
        if (!_checkFree(m, *env.scope, s.name, s.loc))
            break;
        Value v = _expr(s.value, c);
        Symbol sym;
        if (v.type == Type::Texture) {
            sym.value = v;
        }
        else {
            std::string const local = "l_" + env.prefix + s.name;
            sym.value.type = v.type;
            sym.value.code = local;
            sym.value.trivial = true;
            if (v.type != Type::Error)
                _body += pre + "    " + glslName(v.type) + " " + local + " = " + v.code + ";\n";
        }
        env.scope->names[s.name] = sym;
        if (s.exported) {
            if (env.exports)
                env.exports->names[s.name] = sym;
            else
                _error(&m, s.loc, "'export' is only meaningful in a template", true);
        }
        break;
    }
    case Stmt::Kind::Output: {
        Type const t = outputType(s.name);
        if (t == Type::Error) {
            _error(&m, s.loc, "unknown output '" + s.name + "' (color, alpha, emission, normal, roughness, metallic)");
            break;
        }
        Value v = _convert(_expr(s.value, c), t, s.loc, c, "output." + s.name);
        if (v.type != Type::Error)
            _body += pre + "    o." + s.name + " = " + v.code + ";\n";
        break;
    }
    case Stmt::Kind::Use:
        _use(s, env, c);
        break;
    case Stmt::Kind::Const:
        if (_checkFree(m, *env.scope, s.name, s.loc)) {
            Symbol sym;
            sym.kind = Symbol::Kind::Const;
            sym.cst = _declareConst(m, s, *env.scope, nullptr);
            env.scope->names[s.name] = sym;
        }
        break;
    default:
        _error(&m, s.loc, "this statement is not allowed here");
        break;
    }
}

void Compiler::_param(Stmt const& s, BodyEnv& env, Ctx& c)
{
    Module& m = *env.module;
    Type t;
    if (!parseType(s.type, t) || t == Type::Texture) {
        _error(&m, s.loc, "unknown param type '" + s.type + "' (float, int, bool, vec2, vec3, vec4, color, rgba; "
            "use 'texture' for textures)");
        return;
    }
    if (!_checkFree(m, *env.decl_scope, s.name, s.loc))
        return;

    // Bound by a template argument
    if (env.args) {
        auto it = env.args->find(s.name);
        if (it != env.args->end()) {
            it->second.used = true;
            Value v = _convert(it->second.value, t, it->second.loc, c, "argument '" + s.name + "'");
            std::string const local = "l_" + env.prefix + s.name;
            if (v.type != Type::Error)
                _body += *c.pre + "    " + glslName(t) + " " + local + " = " + v.code + ";\n";
            c.pre->clear();
            Symbol sym;
            sym.value.type = t;
            sym.value.code = local;
            sym.value.trivial = true;
            env.decl_scope->names[s.name] = sym;
            return;
        }
    }

    ParamInfo p;
    p.name = env.display_prefix + s.name;
    p.uniform = "u_" + env.prefix + s.name;
    p.type = t;
    p.is_color = s.type == "color" || s.type == "rgba";
    if (p.is_color)
        p.def[0] = p.def[1] = p.def[2] = p.def[3] = 1.f;
    if (s.value) {
        float vals[4]{};
        int comps = 0;
        if (!_constEval(s.value, vals, comps)) {
            _error(&m, s.value->loc, "the default value of a param must be a constant (number, color, vec3(...))");
        }
        else if (comps != 1 && comps != width(t) && !(t == Type::Vec4 && comps == 3)) {
            _error(&m, s.value->loc, "default value of '" + s.name + "' has " + std::to_string(comps) +
                " components, expected " + std::to_string(width(t)));
        }
        else {
            for (int i = 0; i < 4; ++i)
                p.def[i] = comps == 1 ? vals[0] : (i < comps ? vals[i] : 1.f);
        }
    }
    if (s.range_min && s.range_max) {
        float a[4], b[4];
        int ca = 0, cb = 0;
        if (_constEval(s.range_min, a, ca) && _constEval(s.range_max, b, cb) && ca == 1 && cb == 1) {
            p.min = a[0];
            p.max = b[0];
            p.has_range = true;
        }
        else {
            _error(&m, s.loc, "range bounds must be numbers");
        }
    }
    else if (t == Type::Int) {
        p.min = 0.f;
        p.max = 10.f;
    }
    if (_uniform_names.count(p.uniform)) {
        _error(&m, s.loc, "a param named '" + p.name + "' already exists");
        return;
    }
    _uniform_names.insert(p.uniform);
    _uniforms += std::string("uniform ") + glslName(t) + " " + p.uniform + ";\n";
    _r.params.push_back(p);

    Symbol sym;
    sym.value.type = t;
    sym.value.code = p.uniform;
    sym.value.trivial = true;
    env.decl_scope->names[s.name] = sym;
}

void Compiler::_texture(Stmt const& s, BodyEnv& env)
{
    Module& m = *env.module;
    if (!_checkFree(m, *env.decl_scope, s.name, s.loc))
        return;
    if (env.args) {
        auto it = env.args->find(s.name);
        if (it != env.args->end()) {
            it->second.used = true;
            Symbol sym;
            if (it->second.value.type != Type::Texture && it->second.value.type != Type::Error) {
                _error(&m, it->second.loc, "argument '" + s.name + "' must be a texture");
                sym.value.type = Type::Error;
            }
            else {
                sym.value = it->second.value;
            }
            env.decl_scope->names[s.name] = sym;
            return;
        }
    }
    TextureInfo t;
    t.name = env.display_prefix + s.name;
    t.uniform = "t_" + env.prefix + s.name;
    t.file = s.path;
    t.base_dir = m.dir;
    if (_uniform_names.count(t.uniform)) {
        _error(&m, s.loc, "a texture named '" + t.name + "' already exists");
        return;
    }
    _uniform_names.insert(t.uniform);
    _uniforms += "uniform sampler2DArray " + t.uniform + ";\n";
    _r.textures.push_back(t);
    Symbol sym;
    sym.value.type = Type::Texture;
    sym.value.code = t.uniform;
    sym.value.trivial = true;
    env.decl_scope->names[s.name] = sym;
}

void Compiler::_use(Stmt const& s, BodyEnv& env, Ctx& c)
{
    Module& m = *env.module;
    if (!s.value)
        return;
    Expr const* callee = s.value.get();
    Expr const* call = nullptr;
    if (s.value->kind == Expr::Kind::Call) {
        call = s.value.get();
        callee = call->kids[0].get();
    }
    std::vector<std::string> path;
    if (!callee || !qualifiedPath(*callee, path)) {
        _error(&m, s.loc, "expected a template name after 'use'");
        return;
    }
    size_t used = 0;
    Symbol const* sym = _lookupQualified(path, used, c);
    if (sym && sym->kind == Symbol::Kind::Value && sym->value.type == Type::Error)
        return;     // Failed import, already reported
    if (!sym || sym->kind != Symbol::Kind::Template || used != path.size()) {
        _error(&m, s.loc, "'" + join(path, path.size()) + "' is not a template");
        return;
    }
    if (env.depth > 16) {
        _error(&m, s.loc, "templates are nested too deeply (recursive 'use'?)");
        return;
    }
    TemplateInfo const& tmpl = *sym->tmpl;
    std::string const alias = s.alias.empty() ? tmpl.stmt->name : s.alias;
    if (!_checkFree(m, *env.scope, alias, s.loc))
        return;

    // Arguments, evaluated in the caller's scope
    std::map<std::string, BodyEnv::Arg> args;
    if (call) {
        for (size_t i = 1; i < call->kids.size(); ++i) {
            std::string const& name = call->arg_names[i - 1];
            if (name.empty()) {
                _error(&m, call->kids[i]->loc, "template arguments must be named (use " + alias + "(name: value))");
                continue;
            }
            if (args.count(name)) {
                _error(&m, call->kids[i]->loc, "argument '" + name + "' is given twice");
                continue;
            }
            Value v = _expr(call->kids[i], c);
            if (v.type != Type::Texture)
                v = hoist(v);
            args[name] = { v, call->kids[i]->loc, false };
        }
    }
    _body += *c.pre;
    c.pre->clear();
    _body += "    // use " + join(path, path.size()) + " as " + alias + "\n";

    auto tscope = std::make_shared<Scope>();
    tscope->parent = &tmpl.module->scope;
    auto ns = std::make_shared<Scope>();
    BodyEnv te;
    te.module = tmpl.module;
    te.scope = tscope.get();
    te.decl_scope = tscope.get();
    te.prefix = env.prefix + sanitize(alias) + "_";
    te.display_prefix = env.display_prefix + alias + ".";
    te.args = &args;
    te.exports = ns.get();
    te.depth = env.depth + 1;
    for (StmtPtr const& b : tmpl.stmt->body) {
        if (!b)
            continue;
        if (b->kind == Stmt::Kind::Settings || b->kind == Stmt::Kind::Import ||
            b->kind == Stmt::Kind::Fn || b->kind == Stmt::Kind::GlslFn || b->kind == Stmt::Kind::Template) {
            _error(tmpl.module, b->loc, "not allowed in a template (declare it at the module level)");
            continue;
        }
        _bodyStmt(*b, te);
    }
    for (auto const& [name, arg] : args) {
        if (!arg.used)
            _error(&m, arg.loc, "template '" + tmpl.stmt->name + "' has no param or texture named '" + name + "'");
    }
    Symbol nsym;
    nsym.kind = Symbol::Kind::Namespace;
    nsym.ns = ns;
    env.scope->names[alias] = nsym;
}

// ---------------------------------------------------------------- Expressions

bool Compiler::_constEval(ExprPtr const& e, float out[4], int& comps)
{
    if (!e)
        return false;
    switch (e->kind) {
    case Expr::Kind::Number:
    case Expr::Kind::Bool:
        out[0] = static_cast<float>(e->num);
        comps = 1;
        return true;
    case Expr::Kind::Color:
        for (int i = 0; i < 4; ++i)
            out[i] = e->rgba[i];
        comps = e->components;
        return true;
    case Expr::Kind::Unary:
        if (e->text == "-" && _constEval(e->kids[0], out, comps)) {
            for (int i = 0; i < comps; ++i)
                out[i] = -out[i];
            return true;
        }
        return false;
    case Expr::Kind::Binary: {
        float a[4], b[4];
        int ca = 0, cb = 0;
        if (!_constEval(e->kids[0], a, ca) || !_constEval(e->kids[1], b, cb) || ca != 1 || cb != 1)
            return false;
        comps = 1;
        if (e->text == "+") out[0] = a[0] + b[0];
        else if (e->text == "-") out[0] = a[0] - b[0];
        else if (e->text == "*") out[0] = a[0] * b[0];
        else if (e->text == "/" && b[0] != 0.f) out[0] = a[0] / b[0];
        else return false;
        return true;
    }
    case Expr::Kind::Call: {
        std::vector<std::string> path;
        if (!e->kids[0] || !qualifiedPath(*e->kids[0], path) || path.size() != 1)
            return false;
        std::string const& n = path[0];
        int target = n == "vec2" ? 2 : (n == "vec3" || n == "color") ? 3 : (n == "vec4" || n == "rgba") ? 4 :
            (n == "float" || n == "int") ? 1 : 0;
        if (!target)
            return false;
        comps = 0;
        for (size_t i = 1; i < e->kids.size(); ++i) {
            float v[4];
            int c = 0;
            if (!_constEval(e->kids[i], v, c))
                return false;
            for (int k = 0; k < c && comps < 4; ++k)
                out[comps++] = v[k];
        }
        if (comps == 1 && target > 1) {
            for (int k = 1; k < target; ++k)
                out[k] = out[0];
            comps = target;
        }
        return comps == target;
    }
    default:
        return false;
    }
}

Value Compiler::_expr(ExprPtr const& ep, Ctx& c)
{
    Value err;
    if (!ep)
        return err;
    Expr const& e = *ep;
    SourceLoc const saved = c.loc;
    c.loc = e.loc;
    Value v;
    switch (e.kind) {
    case Expr::Kind::Number:
        v.literal = true;
        v.trivial = true;
        v.num = e.num;
        if (e.is_int) {
            v.type = Type::Int;
            long long const n = static_cast<long long>(e.num);
            v.code = n < 0 ? "(" + std::to_string(n) + ")" : std::to_string(n);
        }
        else {
            v.type = Type::Float;
            v.code = floatLiteral(e.num);
        }
        break;
    case Expr::Kind::Bool:
        v.type = Type::Bool;
        v.code = e.num != 0.0 ? "true" : "false";
        v.trivial = true;
        break;
    case Expr::Kind::Color: {
        v.type = e.components == 4 ? Type::Vec4 : Type::Vec3;
        v.code = e.components == 4 ? "vec4(" : "vec3(";
        for (int i = 0; i < e.components; ++i) {
            char buf[32];
            std::snprintf(buf, sizeof(buf), "%s%.4f", i ? ", " : "", e.rgba[i]);
            v.code += buf;
        }
        v.code += ")";
        v.trivial = true;
        break;
    }
    case Expr::Kind::String:
        _error(c.module, e.loc, "a string is only allowed as a file name (texture, import)");
        break;
    case Expr::Kind::Ident:
    case Expr::Kind::Member: {
        std::vector<std::string> path;
        if (qualifiedPath(e, path)) {
            v = _resolve(path, e.loc, c);
        }
        else {
            Value base = _expr(e.kids[0], c);
            v = _swizzle(base, e.text, e.loc, c);
        }
        break;
    }
    case Expr::Kind::Call:
        v = _call(e, c);
        break;
    case Expr::Kind::Unary: {
        Value a = _expr(e.kids[0], c);
        if (a.type == Type::Error)
            break;
        if (e.text == "-") {
            if (!isNumeric(a.type))
                _error(c.module, e.loc, std::string("can't negate a ") + typeName(a.type));
            else
                v = { a.type, "(-" + a.code + ")" };
        }
        else {
            if (a.type != Type::Bool)
                _error(c.module, e.loc, std::string("'!' needs a bool, got ") + typeName(a.type));
            else
                v = { Type::Bool, "(!" + a.code + ")" };
        }
        break;
    }
    case Expr::Kind::Binary:
        v = _binary(e, c);
        break;
    case Expr::Kind::Ternary: {
        Value cond = _expr(e.kids[0], c);
        Value a = _expr(e.kids[1], c);
        Value b = _expr(e.kids[2], c);
        if (cond.type == Type::Error || a.type == Type::Error || b.type == Type::Error)
            break;
        if (cond.type != Type::Bool) {
            _error(c.module, e.loc, std::string("the condition of '?' must be a bool (e.g. x > 0.5), got ") +
                typeName(cond.type));
            break;
        }
        Type t = a.type;
        if (a.type != b.type) {
            if (isNumeric(a.type) && isNumeric(b.type)) {
                int const w = std::max(width(a.type), width(b.type));
                if (width(a.type) > 1 && width(b.type) > 1) {
                    _error(c.module, e.loc, std::string("the branches of '?' have different types: ") +
                        typeName(a.type) + " and " + typeName(b.type));
                    break;
                }
                t = vecType(w);
            }
            else {
                _error(c.module, e.loc, std::string("the branches of '?' have different types: ") +
                    typeName(a.type) + " and " + typeName(b.type));
                break;
            }
        }
        if (t == Type::Texture) {
            _error(c.module, e.loc, "'?' can't choose between textures");
            break;
        }
        a = _convert(a, t, e.loc, c, "'?' branch");
        b = _convert(b, t, e.loc, c, "'?' branch");
        v = { t, "(" + cond.code + " ? " + a.code + " : " + b.code + ")" };
        break;
    }
    case Expr::Kind::Ramp:
        _error(c.module, e.loc, "a ramp [pos: color, ...] is only valid as the 'stops' of Color.ramp");
        break;
    }
    c.loc = saved;
    return v;
}

Symbol const* Compiler::_lookupQualified(std::vector<std::string> const& path, size_t& used, Ctx& c)
{
    used = 0;
    if (path.empty())
        return nullptr;
    Symbol const* s = c.scope->find(path[0]);
    if (!s)
        return nullptr;
    used = 1;
    if ((s->kind == Symbol::Kind::Module || s->kind == Symbol::Kind::Namespace) && path.size() > 1) {
        Symbol const* inner = nullptr;
        if (s->kind == Symbol::Kind::Module) {
            auto it = s->module->exports.find(path[1]);
            if (it != s->module->exports.end())
                inner = &it->second;
        }
        else {
            inner = s->ns->findLocal(path[1]);
        }
        if (!inner) {
            used = 0;
            return s;   // used == 0 with a symbol: unknown member
        }
        used = 2;
        return inner;
    }
    return s;
}

Value Compiler::_resolve(std::vector<std::string> const& path, SourceLoc loc, Ctx& c)
{
    Value v;
    size_t used = 0;
    Symbol const* s = _lookupQualified(path, used, c);

    if (s && used == 0) {
        std::string what = s->kind == Symbol::Kind::Module ? "module" : "template use";
        _error(c.module, loc, "'" + path[1] + "' is not defined in " + what + " '" + path[0] + "'");
        return v;
    }
    if (s) {
        switch (s->kind) {
        case Symbol::Kind::Value:
            v = s->value;
            break;
        case Symbol::Kind::Const:
            v = s->cst->value;
            if (c.unit)
                c.unit->merge(s->cst->unit);
            break;
        case Symbol::Kind::Fn:
            _error(c.module, loc, "'" + join(path, used) + "' is a function: call it with (...)");
            return v;
        case Symbol::Kind::Template:
            _error(c.module, loc, "'" + join(path, used) + "' is a template: expand it with 'use'");
            return v;
        case Symbol::Kind::Module:
        case Symbol::Kind::Namespace:
            _error(c.module, loc, "'" + path[0] + "' is a " +
                (s->kind == Symbol::Kind::Module ? "module" : "template use") + ", not a value");
            return v;
        }
        for (size_t i = used; i < path.size(); ++i)
            v = _swizzle(v, path[i], loc, c);
        return v;
    }

    // output.color (read back the current value)
    if (path[0] == "output") {
        if (!c.in_body || path.size() < 2) {
            _error(c.module, loc, "'output.x' can only be read in a material or template body");
            return v;
        }
        Type const t = outputType(path[1]);
        if (t == Type::Error) {
            _error(c.module, loc, "unknown output '" + path[1] + "'");
            return v;
        }
        v = { t, "o." + path[1], true };
        for (size_t i = 2; i < path.size(); ++i)
            v = _swizzle(v, path[i], loc, c);
        return v;
    }

    // Node used without arguments (Geometry.uv)
    NodeLibrary const& lib = NodeLibrary::get();
    for (size_t k = path.size(); k >= 1; --k) {
        if (NodeDef const* node = lib.find(join(path, k))) {
            v = _callNode(*node, nullptr, loc, c);
            for (size_t i = k; i < path.size(); ++i)
                v = _swizzle(v, path[i], loc, c);
            return v;
        }
    }

    std::string const name = join(path, path.size() >= 2 ? 2 : 1);
    std::string const hint = lib.suggest(name);
    if (path.size() >= 2 && lib.hasNamespace(path[0]))
        _error(c.module, loc, "unknown node '" + name + "'" + (hint.empty() ? "" : ", did you mean '" + hint + "'?"));
    else
        _error(c.module, loc, "unknown name '" + path[0] + "'" + (hint.empty() ? "" : " (did you mean '" + hint + "'?)"));
    return v;
}

Value Compiler::_call(Expr const& e, Ctx& c)
{
    Value v;
    std::vector<std::string> path;
    if (!e.kids[0] || !qualifiedPath(*e.kids[0], path)) {
        _error(c.module, e.loc, "this expression can't be called");
        return v;
    }
    static char const* const ctors[] = { "vec2", "vec3", "vec4", "float", "int", "bool", "color", "rgba" };
    if (path.size() == 1)
        for (char const* ct : ctors)
            if (path[0] == ct)
                return _construct(path[0], e, c);

    size_t used = 0;
    Symbol const* s = _lookupQualified(path, used, c);
    if (s && s->kind == Symbol::Kind::Value && s->value.type == Type::Error)
        return v;   // Failed import, already reported
    if (s && used == path.size()) {
        if (s->kind == Symbol::Kind::Fn)
            return _callFn(*s->fn, e, c);
        if (s->kind == Symbol::Kind::Template)
            _error(c.module, e.loc, "'" + join(path, used) + "' is a template: expand it with 'use " + join(path, used) + "(...)'");
        else
            _error(c.module, e.loc, "'" + join(path, used) + "' is not a function");
        return v;
    }
    if (s && used == 0) {
        _error(c.module, e.loc, "'" + path[1] + "' is not defined in '" + path[0] + "'");
        return v;
    }
    if (s) {
        _error(c.module, e.loc, "'" + join(path, path.size()) + "' is not a function");
        return v;
    }
    NodeLibrary const& lib = NodeLibrary::get();
    std::string const name = join(path, path.size());
    if (NodeDef const* node = lib.find(name))
        return _callNode(*node, &e, e.loc, c);
    std::string const hint = lib.suggest(name);
    _error(c.module, e.loc, "unknown function '" + name + "'" + (hint.empty() ? "" : ", did you mean '" + hint + "'?"));
    return v;
}

Value Compiler::_callNode(NodeDef const& node, Expr const* call, SourceLoc loc, Ctx& c)
{
    Value err;
    size_t const n_in = node.inputs.size();
    std::vector<ExprPtr> given(n_in);
    EmitArgs a;
    a.opt.resize(node.options.size());
    a.opt_index.resize(node.options.size(), 0);
    for (size_t i = 0; i < node.options.size(); ++i)
        a.opt[i] = node.options[i].values[0];

    auto signature = [&]() {
        std::string s = node.name + "(";
        for (size_t i = 0; i < n_in; ++i)
            s += (i ? ", " : "") + node.inputs[i].name;
        for (auto const& o : node.options)
            s += ", " + o.name + ":";
        return s + ")";
    };

    bool failed = false;
    if (call) {
        size_t pos = 0;
        bool named_seen = false;
        for (size_t i = 1; i < call->kids.size(); ++i) {
            ExprPtr const& arg = call->kids[i];
            std::string const& name = call->arg_names[i - 1];
            if (name.empty()) {
                if (named_seen) {
                    _error(c.module, arg->loc, "positional argument after named ones in " + node.name);
                    failed = true;
                    continue;
                }
                while (pos < n_in && given[pos]) ++pos;
                if (pos >= n_in) {
                    _error(c.module, arg->loc, "too many arguments for " + signature());
                    failed = true;
                    continue;
                }
                given[pos++] = arg;
                continue;
            }
            named_seen = true;
            int const ii = node.inputIndex(name);
            if (ii >= 0) {
                if (given[ii]) {
                    _error(c.module, arg->loc, "input '" + name + "' is given twice");
                    failed = true;
                }
                given[ii] = arg;
                continue;
            }
            int const oi = node.optionIndex(name);
            if (oi >= 0) {
                auto const& vals = node.options[oi].values;
                std::string const chosen = (arg->kind == Expr::Kind::Ident || arg->kind == Expr::Kind::String) ? arg->text : "";
                auto it = std::find(vals.begin(), vals.end(), chosen);
                if (it == vals.end()) {
                    std::string list;
                    for (auto const& v : vals) list += (list.empty() ? "" : ", ") + v;
                    _error(c.module, arg->loc, "invalid " + name + " for " + node.name + ": expected one of " + list);
                    failed = true;
                }
                else {
                    a.opt[oi] = chosen;
                    a.opt_index[oi] = static_cast<int>(it - vals.begin());
                }
                continue;
            }
            std::string list;
            for (auto const& in : node.inputs) list += (list.empty() ? "" : ", ") + in.name;
            for (auto const& o : node.options) list += (list.empty() ? "" : ", ") + o.name;
            _error(c.module, arg->loc, node.name + " has no input or option named '" + name + "' (" + list + ")");
            failed = true;
        }
    }

    // Evaluate the inputs
    std::vector<Value> vals(n_in);
    std::vector<bool> is_explicit(n_in, false);
    for (size_t i = 0; i < n_in; ++i) {
        NodeInput const& in = node.inputs[i];
        if (in.kind == InputKind::Ramp)
            continue;
        if (given[i]) {
            vals[i] = _expr(given[i], c);
            is_explicit[i] = true;
        }
        else if (in.def) {
            Ctx dc = c;
            dc.scope = &_library_scope;
            dc.in_body = false;
            dc.loc = loc;
            vals[i] = _expr(in.def, dc);
        }
        else {
            _error(c.module, loc, "missing input '" + in.name + "' of " + signature());
            failed = true;
        }
        if (vals[i].type == Type::Error)
            failed = true;
    }

    // Generic width: from the explicit arguments, else from the defaults
    int w = 0;
    bool any_explicit_gen = false;
    for (size_t i = 0; i < n_in; ++i)
        if (node.inputs[i].kind == InputKind::Gen && is_explicit[i])
            any_explicit_gen = true;
    for (size_t i = 0; i < n_in; ++i) {
        if (node.inputs[i].kind != InputKind::Gen || vals[i].type == Type::Error)
            continue;
        if (any_explicit_gen && !is_explicit[i])
            continue;
        if (!isNumeric(vals[i].type)) {
            _error(c.module, given[i] ? given[i]->loc : loc, "input '" + node.inputs[i].name + "' of " + node.name +
                " must be a number or a vector, got " + typeName(vals[i].type));
            failed = true;
            continue;
        }
        int const vw = width(vals[i].type);
        if (vw > 1 && w > 1 && vw != w) {
            _error(c.module, given[i] ? given[i]->loc : loc, "mismatched vector sizes in " + node.name + ": vec" +
                std::to_string(w) + " and vec" + std::to_string(vw));
            failed = true;
        }
        w = std::max(w, vw);
    }
    if (w == 0)
        w = node.gen_min;
    if (w < node.gen_min || w > node.gen_max) {
        std::string expected = node.gen_min == node.gen_max ? "vec" + std::to_string(node.gen_min) :
            (node.gen_min == 1 ? std::string("float") : "vec" + std::to_string(node.gen_min)) + " to vec" + std::to_string(node.gen_max);
        _error(c.module, loc, node.name + " expects " + expected + ", got " + typeName(vecType(w)));
        failed = true;
        w = node.gen_min;
    }
    a.gen = vecType(w);

    // Conversions
    a.in.resize(n_in);
    for (size_t i = 0; i < n_in; ++i) {
        NodeInput const& in = node.inputs[i];
        if (in.kind == InputKind::Ramp)
            continue;
        Type const target = in.kind == InputKind::Gen ? a.gen : in.type;
        a.in[i] = _convert(vals[i], target, given[i] ? given[i]->loc : loc, c,
            "input '" + in.name + "' of " + node.name);
        if (a.in[i].type == Type::Error)
            failed = true;
    }

    // Ramp stops
    for (size_t i = 0; i < n_in; ++i) {
        if (node.inputs[i].kind != InputKind::Ramp)
            continue;
        if (!given[i] || given[i]->kind != Expr::Kind::Ramp) {
            _error(c.module, given[i] ? given[i]->loc : loc, "input '" + node.inputs[i].name + "' of " + node.name +
                " must be a ramp: [0.0: #000000, 1.0: #ffffff]");
            failed = true;
            continue;
        }
        Expr const& r = *given[i];
        if (r.stops.empty()) {
            _error(c.module, r.loc, "a ramp needs at least one stop");
            failed = true;
            continue;
        }
        std::vector<std::pair<Value, Value>> stops;
        int rw = 1;
        bool all_literal = true;
        for (auto const& [pe, ce] : r.stops) {
            Value p = _convert(_expr(pe, c), Type::Float, pe->loc, c, "ramp position");
            Value col = _expr(ce, c);
            if (p.type == Type::Error || col.type == Type::Error) {
                failed = true;
                continue;
            }
            if (!isNumeric(col.type)) {
                _error(c.module, ce->loc, "ramp stops must be colors or numbers");
                failed = true;
                continue;
            }
            if (width(col.type) == 2) {
                _error(c.module, ce->loc, "ramp stops can't be vec2");
                failed = true;
                continue;
            }
            all_literal = all_literal && p.literal;
            rw = std::max(rw, width(col.type));
            stops.emplace_back(p, col);
        }
        a.ramp_type = vecType(rw);
        for (auto& [p, col] : stops)
            col = _convert(col, a.ramp_type, r.loc, c, "ramp stop");
        if (all_literal)
            std::stable_sort(stops.begin(), stops.end(),
                [](auto const& x, auto const& y) { return x.first.num < y.first.num; });
        a.ramp = std::move(stops);
    }

    if (failed)
        return err;

    Ctx* const saved = _ctx;
    _ctx = &c;
    SourceLoc const saved_loc = c.loc;
    c.loc = loc;
    Value v = node.emit ? node.emit(node, a, *this) : expandTemplate(node, a, *this);
    c.loc = saved_loc;
    _ctx = saved;
    return v;
}

Value Compiler::_callFn(FnInfo& f, Expr const& call, Ctx& c)
{
    Value err;
    size_t const n = f.pnames.size();
    std::vector<ExprPtr> given(n);
    bool failed = false;
    size_t pos = 0;
    bool named_seen = false;
    for (size_t i = 1; i < call.kids.size(); ++i) {
        ExprPtr const& arg = call.kids[i];
        std::string const& name = call.arg_names[i - 1];
        if (name.empty()) {
            if (named_seen) {
                _error(c.module, arg->loc, "positional argument after named ones");
                failed = true;
                continue;
            }
            while (pos < n && given[pos]) ++pos;
            if (pos >= n) {
                _error(c.module, arg->loc, "too many arguments for '" + f.name + "'");
                failed = true;
                continue;
            }
            given[pos++] = arg;
            continue;
        }
        named_seen = true;
        auto it = std::find(f.pnames.begin(), f.pnames.end(), name);
        if (it == f.pnames.end()) {
            _error(c.module, arg->loc, "'" + f.name + "' has no parameter named '" + name + "'");
            failed = true;
            continue;
        }
        given[it - f.pnames.begin()] = arg;
    }
    std::string code = f.glsl_name + "(";
    for (size_t i = 0; i < n; ++i) {
        Value v;
        if (given[i]) {
            v = _expr(given[i], c);
        }
        else if (f.pdefs[i]) {
            Ctx dc = c;
            dc.module = f.module;
            dc.scope = &f.module->scope;
            dc.in_body = false;
            v = _expr(f.pdefs[i], dc);
        }
        else {
            _error(c.module, call.loc, "missing argument '" + f.pnames[i] + "' of '" + f.name + "'");
            failed = true;
            continue;
        }
        v = _convert(v, f.ptypes[i], given[i] ? given[i]->loc : call.loc, c,
            "argument '" + f.pnames[i] + "' of '" + f.name + "'");
        if (v.type == Type::Error)
            failed = true;
        code += (i ? ", " : "") + v.code;
    }
    code += ")";
    if (failed)
        return err;
    if (c.unit)
        c.unit->addFn(&f);
    return { f.ret, code };
}

Value Compiler::_construct(std::string const& name, Expr const& call, Ctx& c)
{
    Value err;
    Type t = Type::Error;
    parseType(name, t);
    for (size_t i = 0; i < call.arg_names.size(); ++i) {
        if (!call.arg_names[i].empty()) {
            _error(c.module, call.kids[i + 1]->loc, name + "(...) takes positional arguments only");
            return err;
        }
    }
    std::vector<Value> args;
    for (size_t i = 1; i < call.kids.size(); ++i) {
        Value v = _expr(call.kids[i], c);
        if (v.type == Type::Error)
            return err;
        args.push_back(v);
    }
    if (args.empty()) {
        _error(c.module, call.loc, name + "(...) needs arguments");
        return err;
    }
    if (t == Type::Float || t == Type::Int || t == Type::Bool) {
        if (args.size() != 1 || width(args[0].type) != 1) {
            _error(c.module, call.loc, name + "(...) takes one scalar");
            return err;
        }
        if (args[0].type == t)
            return args[0];
        if (t == Type::Float && args[0].literal)
            return _convert(args[0], t, call.loc, c, name);
        return { t, std::string(glslName(t)) + "(" + args[0].code + ")" };
    }
    int const n = width(t);
    int total = 0;
    bool all_trivial = true;
    std::string code = std::string(glslName(t)) + "(";
    for (size_t i = 0; i < args.size(); ++i) {
        Value v = args[i];
        if (!isNumeric(v.type)) {
            _error(c.module, call.kids[i + 1]->loc, name + "(...) arguments must be numbers or vectors");
            return err;
        }
        if (v.type == Type::Int)
            v = _convert(v, Type::Float, call.loc, c, name);
        total += width(v.type);
        all_trivial = all_trivial && v.trivial;
        code += (i ? ", " : "") + v.code;
    }
    code += ")";
    if (!(args.size() == 1 && total == 1) && total != n) {
        _error(c.module, call.loc, name + "(...) needs " + std::to_string(n) + " components, got " + std::to_string(total));
        return err;
    }
    Value v{ t, code };
    v.trivial = all_trivial && args.size() <= 4;
    return v;
}

Value Compiler::_binary(Expr const& e, Ctx& c)
{
    Value err;
    Value a = _expr(e.kids[0], c);
    Value b = _expr(e.kids[1], c);
    if (a.type == Type::Error || b.type == Type::Error)
        return err;
    std::string const& op = e.text;

    if (op == "&&" || op == "||") {
        if (a.type != Type::Bool || b.type != Type::Bool) {
            _error(c.module, e.loc, "'" + op + "' needs bools");
            return err;
        }
        return { Type::Bool, "(" + a.code + " " + op + " " + b.code + ")" };
    }
    if (!isNumeric(a.type) || !isNumeric(b.type)) {
        if ((op == "==" || op == "!=") && a.type == b.type && a.type == Type::Bool)
            return { Type::Bool, "(" + a.code + " " + op + " " + b.code + ")" };
        _error(c.module, e.loc, "operator '" + op + "' needs numbers, got " + typeName(a.type) + " and " + typeName(b.type));
        return err;
    }
    int const wa = width(a.type), wb = width(b.type);
    bool const ints = a.type == Type::Int && b.type == Type::Int;

    if (op == "<" || op == ">" || op == "<=" || op == ">=" || op == "==" || op == "!=") {
        if ((wa != 1 || wb != 1) && !(op == "==" || op == "!=")) {
            _error(c.module, e.loc, "comparisons need scalars (use Math.step or Math.compare on vectors)");
            return err;
        }
        if (!ints) {
            int const w = std::max(wa, wb);
            if (wa > 1 && wb > 1 && wa != wb) {
                _error(c.module, e.loc, "can't compare different vector sizes");
                return err;
            }
            a = _convert(a, vecType(w), e.loc, c, "operand");
            b = _convert(b, vecType(w), e.loc, c, "operand");
        }
        return { Type::Bool, "(" + a.code + " " + op + " " + b.code + ")" };
    }

    // Arithmetic
    if (ints && op != "/")
        return { Type::Int, "(" + a.code + " " + op + " " + b.code + ")" };
    if (wa > 1 && wb > 1 && wa != wb) {
        _error(c.module, e.loc, std::string("can't combine ") + typeName(a.type) + " and " + typeName(b.type) +
            " with '" + op + "' (use a swizzle like .xy or .rgb)");
        return err;
    }
    int const w = std::max(wa, wb);
    if (a.type == Type::Int) a = _convert(a, Type::Float, e.loc, c, "operand");
    if (b.type == Type::Int) b = _convert(b, Type::Float, e.loc, c, "operand");
    if (op == "%") {
        if (wa == 1 && w > 1)
            a = _convert(a, vecType(w), e.loc, c, "operand");
        return { vecType(w), "mod(" + a.code + ", " + b.code + ")" };
    }
    return { vecType(w), "(" + a.code + " " + op + " " + b.code + ")" };
}

Value Compiler::_swizzle(Value v, std::string const& s, SourceLoc loc, Ctx& c)
{
    Value err;
    if (v.type == Type::Error)
        return err;
    if (v.type == Type::Int)
        v = _convert(v, Type::Float, loc, c, "swizzle");
    if (!isFloatLike(v.type)) {
        _error(c.module, loc, std::string("can't take '.") + s + "' of a " + typeName(v.type));
        return err;
    }
    static char const* const sets[] = { "xyzw", "rgba", "stpq" };
    char const* set = nullptr;
    for (char const* st : sets)
        if (!s.empty() && std::string(st).find(s[0]) != std::string::npos)
            set = st;
    if (!set || s.size() > 4) {
        _error(c.module, loc, "'" + s + "' is not a valid component selection (x, y, z, w / r, g, b, a)");
        return err;
    }
    int const w = width(v.type);
    for (char ch : s) {
        size_t idx = std::string(set).find(ch);
        if (idx == std::string::npos) {
            _error(c.module, loc, "'" + s + "' mixes component sets (use xyzw or rgba)");
            return err;
        }
        if (static_cast<int>(idx) >= w) {
            _error(c.module, loc, std::string("'.") + ch + "' is out of range for a " + typeName(v.type));
            return err;
        }
    }
    Type const t = vecType(static_cast<int>(s.size()));
    if (w == 1)
        return s.size() == 1 ? v : Value{ t, std::string(glslName(t)) + "(" + v.code + ")" };
    Value out{ t, v.code + "." + s };
    out.trivial = v.trivial;
    return out;
}

Value Compiler::_convert(Value const& v, Type to, SourceLoc loc, Ctx& c, std::string const& what)
{
    if (v.type == Type::Error || to == Type::Error)
        return Value{ to == Type::Error ? Type::Error : (v.type == Type::Error ? Type::Error : to), v.code };
    if (v.type == to)
        return v;
    Value out;
    out.type = to;
    if (v.type == Type::Int && to == Type::Float) {
        if (v.literal) {
            out.code = floatLiteral(v.num);
            out.literal = true;
            out.num = v.num;
            out.trivial = true;
        }
        else {
            out.code = "float(" + v.code + ")";
        }
        return out;
    }
    if (v.type == Type::Float && to == Type::Int) {
        out.code = v.literal ? std::to_string(static_cast<long long>(v.num)) : "int(" + v.code + ")";
        if (v.literal && v.num < 0)
            out.code = "(" + out.code + ")";
        out.trivial = v.literal;
        out.literal = v.literal;
        out.num = v.num;
        return out;
    }
    if ((v.type == Type::Int || v.type == Type::Float) && width(to) > 1) {
        std::string const inner = v.type == Type::Int ? (v.literal ? floatLiteral(v.num) : "float(" + v.code + ")") : v.code;
        out.code = std::string(glslName(to)) + "(" + inner + ")";
        out.trivial = v.trivial;
        return out;
    }
    if (v.type == Type::Vec4 && to == Type::Vec3) {
        out.code = v.code + ".rgb";
        out.trivial = v.trivial;
        return out;
    }
    if (v.type == Type::Vec3 && to == Type::Vec4) {
        out.code = "vec4(" + v.code + ", 1.0)";
        return out;
    }
    std::string hint;
    if (width(v.type) > 1 && width(to) == 1)
        hint = " (take a component like .x, or use Color.luminance)";
    else if (width(v.type) > 1 && width(to) > 1)
        hint = " (use a swizzle like .xy, or a constructor like vec3(v, 0.0))";
    _error(c.module, loc, what + ": expected " + typeName(to) + ", got " + typeName(v.type) + hint);
    return Value{};
}

// ---------------------------------------------------------------- Assembly

void Compiler::_emitHelper(std::string const& name, std::set<std::string>& done, std::string& out, Module& root)
{
    if (done.count(name))
        return;
    done.insert(name);
    if (name == "fnl") {
        std::string src;
        if (_opts.fastnoise_path.empty() || !_read(_opts.fastnoise_path, src)) {
            _error(&root, {}, "FastNoiseLite.glsl not found (" + _opts.fastnoise_path.generic_string() +
                "): Noise nodes can't be compiled");
            return;
        }
        out += "\n// ---- FastNoiseLite (MIT, Jordan Peck) ----\n" + src + "\n// ---- end of FastNoiseLite ----\n";
        return;
    }
    GlslHelper const* h = nullptr;
    auto dyn = _dyn_helpers.find(name);
    if (dyn != _dyn_helpers.end()) {
        h = &dyn->second;
    }
    else {
        auto const& lib = glslHelpers();
        auto it = lib.find(name);
        if (it != lib.end())
            h = &it->second;
    }
    if (!h) {
        _error(&root, {}, "internal error: unknown GLSL helper '" + name + "'");
        return;
    }
    for (auto const& d : h->deps)
        _emitHelper(d, done, out, root);
    out += h->code;
    if (!out.empty() && out.back() != '\n')
        out += "\n";
}

std::string Compiler::_assemble(Module& root)
{
    // Functions reachable from the material, and every helper they need
    std::set<FnInfo*> reached;
    std::vector<FnInfo*> stack(_root_unit.fns.begin(), _root_unit.fns.end());
    Unit all = _root_unit;
    while (!stack.empty()) {
        FnInfo* f = stack.back();
        stack.pop_back();
        if (!reached.insert(f).second)
            continue;
        all.helpers.insert(f->unit.helpers.begin(), f->unit.helpers.end());
        for (FnInfo* g : f->unit.fns)
            stack.push_back(g);
    }

    std::string helpers;
    std::set<std::string> done;
    for (auto const& h : all.helpers)
        _emitHelper(h, done, helpers, root);

    std::string out = fragment_prelude;
    if (!_uniforms.empty())
        out += "\n// Parameters & textures\n" + _uniforms;
    if (!helpers.empty())
        out += "\n// Node helpers\n" + helpers;
    bool first = true;
    for (FnInfo* f : _fn_order) {
        if (!reached.count(f))
            continue;
        if (first) {
            out += "\n// Functions\n";
            first = false;
        }
        out += f->code + "\n";
    }

    char clip[32];
    std::snprintf(clip, sizeof(clip), "%.4f", _r.settings.alpha_clip);
    out += "\n// Material\nvoid sgm_material(inout SgmOut o)\n{\n" + _body + "}\n\n";
    out += "void main()\n{\n"
        "    SgmOut o;\n"
        "    o.color = vec3(0.8);\n"
        "    o.alpha = 1.0;\n"
        "    o.emission = vec3(0.0);\n"
        "    o.normal = sgm_geom_normal();\n"
        "    o.roughness = 0.5;\n"
        "    o.metallic = 0.0;\n"
        "    sgm_material(o);\n";
    if (_r.settings.blend == Blend::AlphaClip)
        out += std::string("    if (o.alpha < ") + clip + ")\n        discard;\n";
    out += "    vec3 c = o.color;\n";
    if (_r.settings.lit) {
        out += "    vec3 n = normalize(o.normal);\n"
            "    vec3 l = normalize(u_LightDir);\n"
            "    vec3 h = normalize(l + sgm_view_dir());\n"
            "    float ndl = max(dot(n, l), 0.0);\n"
            "    float r = clamp(o.roughness, 0.0, 1.0);\n"
            "    float spec = pow(max(dot(n, h), 0.0), mix(256.0, 4.0, r)) * (1.0 - r) * ndl;\n"
            "    vec3 spec_color = mix(vec3(0.04), o.color, o.metallic);\n"
            "    c = o.color * (1.0 - o.metallic) * (u_Ambient + u_LightColor * ndl) + spec_color * spec * u_LightColor;\n";
    }
    out += "    c += o.emission;\n";
    bool const alpha = _r.settings.blend == Blend::Alpha || _r.settings.blend == Blend::Additive;
    out += std::string("    o_FragColor = vec4(c, ") + (alpha ? "clamp(o.alpha, 0.0, 1.0)" : "1.0") + ");\n}\n";
    return out;
}

Result Compiler::run(std::string const& source, fs::path const& path)
{
    std::error_code ec;
    Module& root = _modules.emplace_back();
    root.is_root = true;
    if (!path.empty()) {
        root.path = fs::weakly_canonical(path, ec);
        if (ec) root.path = path;
        root.dir = root.path.parent_path();
        _root_dir = root.dir;
        _r.dependencies.push_back(root.path);
        _by_path[root.path.generic_string()] = &root;
    }
    else {
        root.dir = fs::current_path(ec);
    }
    root.display = _display(root.path);
    root.source = source;

    for (auto const& d : NodeLibrary::get().selfErrors())
        _r.diagnostics.push_back(d);

    Parser parser(root.source, root.display, _r.diagnostics);
    root.ast = parser.parseFile();
    root.is_module = root.ast.header == "module";
    root.name = !root.ast.name.empty() ? root.ast.name : (path.empty() ? "untitled" : path.stem().string());
    _setPrefix(root);
    _r.name = root.name;
    _r.is_module = root.is_module;

    _loading.push_back(&root);
    _processModule(root);
    _loading.pop_back();

    if (!root.is_module) {
        _r.fragment_source = _assemble(root);
        _r.vertex_source = vertex_shader;
    }
    _r.ok = _r.errorCount() == 0;
    return std::move(_r);
}

} // namespace

// ================================================================ API

Result compile(std::string const& source, fs::path const& path, CompileOptions const& options)
{
    Compiler compiler(options);
    return compiler.run(source, path);
}

Result compileFile(fs::path const& path, CompileOptions const& options)
{
    std::string source;
    bool const ok = options.read_file ? options.read_file(path, source) || readDisk(path, source) : readDisk(path, source);
    if (!ok) {
        Result r;
        Diagnostic d;
        d.file = path.generic_string();
        d.message = "can't read the file";
        r.diagnostics.push_back(d);
        return r;
    }
    return compile(source, path, options);
}

std::string selfTestSource()
{
    auto sample = [](NodeDef const& node, NodeInput const& in, bool three_d) -> std::string {
        if (in.kind == InputKind::Ramp)
            return "[0.0: #000000, 0.5: #ff8000, 1.0: #ffffff]";
        if (in.kind == InputKind::Gen) {
            if (node.gen_min >= 2)
                return three_d && node.gen_max >= 3 ? "vec3(Geometry.uv, 0.5)" : "Geometry.uv";
            return "0.5";
        }
        switch (in.type) {
        case Type::Int:     return "2";
        case Type::Bool:    return "true";
        case Type::Vec2:    return "Geometry.uv";
        case Type::Vec3:    return "vec3(Geometry.uv, 0.5)";
        case Type::Vec4:    return "vec4(0.5)";
        case Type::Texture: return "albedo";
        default:            return "0.5";
        }
    };
    std::string src = "material selftest\nsettings { blend: alpha_clip, lighting: lit }\ntexture albedo\n\n";
    int counter = 0;
    for (NodeDef const& node : NodeLibrary::get().all()) {
        bool const has3d = node.gen_min >= 2 && node.gen_max >= 3;
        for (int d = 0; d < (has3d ? 2 : 1); ++d) {
            std::string args;
            for (auto const& in : node.inputs) {
                bool const needed = in.def_text.empty() || (d == 1 && in.kind == InputKind::Gen);
                if (needed)
                    args += (args.empty() ? "" : ", ") + in.name + ": " + sample(node, in, d == 1);
            }
            // Default options, then each other option value
            src += "let n" + std::to_string(counter++) + " = " + node.name + "(" + args + ")\n";
            for (auto const& opt : node.options) {
                for (size_t k = 1; k < opt.values.size(); ++k) {
                    std::string const a = args + (args.empty() ? "" : ", ") + opt.name + ": " + opt.values[k];
                    src += "let n" + std::to_string(counter++) + " = " + node.name + "(" + a + ")\n";
                }
            }
        }
    }
    src += "let ramp_f = Color.ramp(0.5, [0.0: 0.0, 1.0: 1.0])\n";
    src += "let ramp_a = Color.ramp(0.5, [0.0: #00000000, 1.0: #ffffffff], interpolation: ease)\n";
    src += "output.color = vec3(0.5)\n";
    return src;
}

} // namespace sgm
