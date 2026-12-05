#include "sgm/Ast.hpp"

#include <cctype>
#include <cstdlib>

namespace sgm {

// ================================================================ Lexer

Lexer::Lexer(std::string const& source) : _src(source) {}

void Lexer::_advance(int n)
{
    for (int i = 0; i < n && _pos < static_cast<int>(_src.size()); ++i) {
        if (_src[_pos] == '\n') {
            ++_line;
            _col = 1;
        }
        else {
            ++_col;
        }
        ++_pos;
    }
}

void Lexer::seek(int offset)
{
    _pos = 0;
    _line = 1;
    _col = 1;
    _advance(offset);
}

void Lexer::_skipSpace()
{
    int const size = static_cast<int>(_src.size());
    while (_pos < size) {
        char const c = _src[_pos];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
            _advance();
        }
        else if (c == '/' && _pos + 1 < size && _src[_pos + 1] == '/') {
            while (_pos < size && _src[_pos] != '\n')
                _advance();
        }
        else if (c == '/' && _pos + 1 < size && _src[_pos + 1] == '*') {
            _advance(2);
            while (_pos < size && !(_src[_pos] == '*' && _pos + 1 < size && _src[_pos + 1] == '/'))
                _advance();
            _advance(2);
        }
        else {
            break;
        }
    }
}

static bool isIdentStart(char c) { return std::isalpha(static_cast<unsigned char>(c)) || c == '_'; }
static bool isIdentChar(char c) { return std::isalnum(static_cast<unsigned char>(c)) || c == '_'; }
static bool isDigit(char c) { return c >= '0' && c <= '9'; }
static bool isHex(char c) { return std::isxdigit(static_cast<unsigned char>(c)) != 0; }

Token Lexer::next()
{
    _skipSpace();
    Token tok;
    tok.loc = { _line, _col, _pos };
    int const size = static_cast<int>(_src.size());
    if (_pos >= size) {
        tok.kind = Tok::End;
        tok.end = _pos;
        return tok;
    }

    char const c = _src[_pos];
    char const n = _pos + 1 < size ? _src[_pos + 1] : '\0';

    if (isIdentStart(c)) {
        int start = _pos;
        while (_pos < size && isIdentChar(_src[_pos]))
            _advance();
        tok.kind = Tok::Ident;
        tok.text = _src.substr(start, _pos - start);
    }
    else if (isDigit(c) || (c == '.' && isDigit(n))) {
        int start = _pos;
        bool is_int = true;
        while (_pos < size && isDigit(_src[_pos]))
            _advance();
        if (_pos < size && _src[_pos] == '.') {
            is_int = false;
            _advance();
            while (_pos < size && isDigit(_src[_pos]))
                _advance();
        }
        if (_pos < size && (_src[_pos] == 'e' || _src[_pos] == 'E')) {
            int save = _pos;
            _advance();
            if (_pos < size && (_src[_pos] == '+' || _src[_pos] == '-'))
                _advance();
            if (_pos < size && isDigit(_src[_pos])) {
                is_int = false;
                while (_pos < size && isDigit(_src[_pos]))
                    _advance();
            }
            else {
                seek(save);
            }
        }
        tok.kind = Tok::Number;
        tok.text = _src.substr(start, _pos - start);
        tok.number = std::strtod(tok.text.c_str(), nullptr);
        tok.is_int = is_int;
    }
    else if (c == '#') {
        _advance();
        int start = _pos;
        while (_pos < size && isHex(_src[_pos]))
            _advance();
        tok.text = _src.substr(start, _pos - start);
        size_t const len = tok.text.size();
        if (len == 3 || len == 4 || len == 6 || len == 8) {
            tok.kind = Tok::Color;
        }
        else {
            tok.kind = Tok::Error;
            tok.text = "invalid color literal '#" + tok.text + "' (use #rgb, #rgba, #rrggbb or #rrggbbaa)";
        }
    }
    else if (c == '"') {
        _advance();
        std::string text;
        bool closed = false;
        while (_pos < size) {
            char const d = _src[_pos];
            if (d == '\n')
                break;
            if (d == '"') {
                _advance();
                closed = true;
                break;
            }
            if (d == '\\' && _pos + 1 < size) {
                _advance();
                char const e = _src[_pos];
                text += e == 'n' ? '\n' : e == 't' ? '\t' : e;
                _advance();
                continue;
            }
            text += d;
            _advance();
        }
        if (closed) {
            tok.kind = Tok::String;
            tok.text = text;
        }
        else {
            tok.kind = Tok::Error;
            tok.text = "unterminated string";
        }
    }
    else {
        static char const* const two[] = { "<=", ">=", "==", "!=", "&&", "||", "->" };
        for (char const* p : two) {
            if (c == p[0] && n == p[1]) {
                tok.kind = Tok::Punct;
                tok.text = p;
                _advance(2);
                tok.end = _pos;
                return tok;
            }
        }
        static std::string const one = "(){}[],:;.=+-*/%<>!?";
        if (one.find(c) != std::string::npos) {
            tok.kind = Tok::Punct;
            tok.text = std::string(1, c);
        }
        else {
            tok.kind = Tok::Error;
            tok.text = std::string("unexpected character '") + c + "'";
        }
        _advance();
    }
    tok.end = _pos;
    return tok;
}

bool Lexer::rawBlock(int offset, std::string& text, int& end)
{
    int const size = static_cast<int>(_src.size());
    if (offset >= size || _src[offset] != '{')
        return false;
    int depth = 0;
    int i = offset;
    while (i < size) {
        char const c = _src[i];
        if (c == '/' && i + 1 < size && _src[i + 1] == '/') {
            while (i < size && _src[i] != '\n') ++i;
            continue;
        }
        if (c == '/' && i + 1 < size && _src[i + 1] == '*') {
            i += 2;
            while (i + 1 < size && !(_src[i] == '*' && _src[i + 1] == '/')) ++i;
            i += 2;
            continue;
        }
        if (c == '{') {
            ++depth;
        }
        else if (c == '}') {
            if (--depth == 0) {
                text = _src.substr(offset + 1, i - offset - 1);
                end = i + 1;
                seek(end);
                return true;
            }
        }
        ++i;
    }
    return false;
}

// ================================================================ Parser

Parser::Parser(std::string const& source, std::string const& display_name,
    std::vector<Diagnostic>& diags)
    : _lex(source), _file(display_name), _diags(diags)
{
}

Token const& Parser::_peek(size_t k)
{
    while (_la.size() <= k) {
        Token tok = _lex.next();
        if (tok.kind == Tok::Error) {
            _error(tok.loc, tok.text);
            continue;
        }
        _la.push_back(std::move(tok));
    }
    return _la[k];
}

Token Parser::_take()
{
    _peek();
    Token tok = std::move(_la.front());
    _la.pop_front();
    return tok;
}

bool Parser::_accept(char const* punct)
{
    if (_peek().is(punct)) {
        _take();
        return true;
    }
    return false;
}

bool Parser::_acceptWord(char const* word)
{
    if (_peek().isWord(word)) {
        _take();
        return true;
    }
    return false;
}

static std::string describe(Token const& tok)
{
    switch (tok.kind) {
    case Tok::End:    return "end of file";
    case Tok::Ident:  return "'" + tok.text + "'";
    case Tok::Number: return "number " + tok.text;
    case Tok::String: return "string \"" + tok.text + "\"";
    case Tok::Color:  return "color #" + tok.text;
    case Tok::Punct:  return "'" + tok.text + "'";
    default:          return "invalid token";
    }
}

bool Parser::_expect(char const* punct, char const* context)
{
    if (_accept(punct))
        return true;
    _error(_peek().loc, std::string("expected '") + punct + "' " + context + ", found " + describe(_peek()));
    return false;
}

bool Parser::_expectIdent(std::string& out, char const* context)
{
    if (_peek().kind == Tok::Ident) {
        out = _take().text;
        return true;
    }
    _error(_peek().loc, std::string("expected a name ") + context + ", found " + describe(_peek()));
    return false;
}

void Parser::_error(SourceLoc loc, std::string const& msg)
{
    // One error per line: the following ones are usually consequences
    if (loc.line == _errors_at_line)
        return;
    _errors_at_line = loc.line;
    Diagnostic d;
    d.file = _file;
    d.loc = loc;
    d.message = msg;
    _diags.push_back(std::move(d));
}

static bool isStatementKeyword(std::string const& word)
{
    static char const* const words[] = {
        "import", "settings", "param", "texture", "const", "let", "export", "output",
        "fn", "glsl", "template", "use", "return", "material", "module"
    };
    for (char const* w : words)
        if (word == w)
            return true;
    return false;
}

bool Parser::_atStatementStart()
{
    Token const& tok = _peek();
    return tok.kind == Tok::Ident && isStatementKeyword(tok.text);
}

void Parser::_syncToStatement()
{
    // Skip at least one token, then up to the next statement keyword / block end
    int depth = 0;
    bool first = true;
    while (_peek().kind != Tok::End) {
        Token const& tok = _peek();
        if (!first && depth == 0 && (tok.is("}") || _atStatementStart()))
            return;
        if (tok.is("(") || tok.is("[") || tok.is("{")) ++depth;
        if (tok.is(")") || tok.is("]") || tok.is("}")) {
            if (depth == 0 && first) {
                return;
            }
            --depth;
        }
        _take();
        first = false;
    }
}

FileAst Parser::parseFile()
{
    FileAst file;
    if (_peek().isWord("material") || _peek().isWord("module")) {
        Token head = _take();
        file.header = head.text;
        file.header_loc = head.loc;
        _expectIdent(file.name, ("after '" + head.text + "'").c_str());
        _accept(";");
    }
    while (_peek().kind != Tok::End) {
        if (_peek().is("}")) {
            _error(_peek().loc, "unexpected '}'");
            _take();
            continue;
        }
        if (StmtPtr stmt = _statement(false, false))
            file.stmts.push_back(stmt);
    }
    return file;
}

ExprPtr Parser::parseLoneExpression()
{
    ExprPtr e = _expr();
    if (_peek().kind != Tok::End)
        _error(_peek().loc, "unexpected " + describe(_peek()) + " after the expression");
    return e;
}

StmtPtr Parser::_statement(bool in_fn, bool in_template)
{
    Token const& tok = _peek();
    SourceLoc const loc = tok.loc;
    StmtPtr stmt;
    if (tok.kind != Tok::Ident) {
        _error(loc, "expected a statement (let, output, param, ...), found " + describe(tok));
        _syncToStatement();
        return nullptr;
    }
    std::string const word = tok.text;
    if (word == "material" || word == "module") {
        _error(loc, "'" + word + "' must be the first line of the file");
        _syncToStatement();
        return nullptr;
    }
    if (in_fn && word != "let" && word != "return" && word != "const") {
        _error(loc, "only 'let', 'const' and 'return' are allowed in a function body");
        _syncToStatement();
        return nullptr;
    }
    _take();
    if (word == "import")        stmt = _import(loc);
    else if (word == "settings") stmt = _settings(loc);
    else if (word == "param")    stmt = _param(loc);
    else if (word == "texture")  stmt = _texture(loc);
    else if (word == "const")    stmt = _const(loc);
    else if (word == "let")      stmt = _let(loc, false);
    else if (word == "export") {
        if (!_acceptWord("let")) {
            _error(_peek().loc, "expected 'let' after 'export'");
            _syncToStatement();
            return nullptr;
        }
        stmt = _let(loc, true);
    }
    else if (word == "output")   stmt = _output(loc);
    else if (word == "fn")       stmt = _fn(loc);
    else if (word == "glsl")     stmt = _glslFn(loc);
    else if (word == "template") stmt = _template(loc);
    else if (word == "use")      stmt = _use(loc);
    else if (word == "return") {
        stmt = std::make_shared<Stmt>();
        stmt->kind = Stmt::Kind::Return;
        stmt->loc = loc;
        stmt->value = _expr();
    }
    else {
        _error(loc, "unknown statement '" + word + "' (expected let, output, param, texture, import, fn, ...)");
        _syncToStatement();
        return nullptr;
    }
    (void)in_template;
    _accept(";");
    return stmt;
}

StmtPtr Parser::_import(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Import;
    s->loc = loc;
    if (_peek().kind != Tok::String) {
        _error(_peek().loc, "expected a quoted module path after 'import', e.g. import \"dissolve\"");
        _syncToStatement();
        return nullptr;
    }
    s->path = _take().text;
    if (_acceptWord("as"))
        _expectIdent(s->alias, "after 'as'");
    // "use *" only: a 'use' statement may follow on the next line
    if (_peek().isWord("use") && _peek(1).is("*")) {
        _take();
        _take();
        s->use_all = true;
    }
    return s;
}

StmtPtr Parser::_settings(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Settings;
    s->loc = loc;
    if (!_expect("{", "after 'settings'")) {
        _syncToStatement();
        return nullptr;
    }
    while (!_peek().is("}") && _peek().kind != Tok::End) {
        std::string key;
        if (!_expectIdent(key, "in settings")) {
            _syncToStatement();
            return s;
        }
        _expect(":", "after the setting name");
        s->settings.emplace_back(key, _expr());
        if (!_accept(","))
            break;
    }
    _expect("}", "to close 'settings'");
    return s;
}

StmtPtr Parser::_param(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Param;
    s->loc = loc;
    if (!_expectIdent(s->type, "(the param type) after 'param'") || !_expectIdent(s->name, "for the param")) {
        _syncToStatement();
        return nullptr;
    }
    if (_accept("="))
        s->value = _expr();
    if (_acceptWord("range")) {
        _expect("(", "after 'range'");
        s->range_min = _expr();
        _expect(",", "between the range bounds");
        s->range_max = _expr();
        _expect(")", "to close 'range'");
    }
    return s;
}

StmtPtr Parser::_texture(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Texture;
    s->loc = loc;
    if (!_expectIdent(s->name, "after 'texture'")) {
        _syncToStatement();
        return nullptr;
    }
    if (_accept("=")) {
        if (_peek().kind == Tok::String)
            s->path = _take().text;
        else
            _error(_peek().loc, "expected a quoted file name, e.g. texture albedo = \"card.png\"");
    }
    return s;
}

StmtPtr Parser::_const(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Const;
    s->loc = loc;
    std::string first;
    if (!_expectIdent(first, "after 'const'")) {
        _syncToStatement();
        return nullptr;
    }
    if (_peek().kind == Tok::Ident) {
        s->type = first;
        s->name = _take().text;
    }
    else {
        s->name = first;
    }
    if (_expect("=", "after the const name"))
        s->value = _expr();
    return s;
}

StmtPtr Parser::_let(SourceLoc loc, bool exported)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Let;
    s->loc = loc;
    s->exported = exported;
    if (!_expectIdent(s->name, "after 'let'")) {
        _syncToStatement();
        return nullptr;
    }
    if (!_expect("=", "after the variable name")) {
        _syncToStatement();
        return nullptr;
    }
    s->value = _expr();
    return s;
}

StmtPtr Parser::_output(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Output;
    s->loc = loc;
    if (!_expect(".", "after 'output' (e.g. output.color = ...)") || !_expectIdent(s->name, "after 'output.'")) {
        _syncToStatement();
        return nullptr;
    }
    if (!_expect("=", "after the output name")) {
        _syncToStatement();
        return nullptr;
    }
    s->value = _expr();
    return s;
}

bool Parser::_fnParams(std::vector<FnParam>& params, bool allow_defaults)
{
    if (!_expect("(", "to open the parameter list"))
        return false;
    while (!_peek().is(")") && _peek().kind != Tok::End) {
        FnParam p;
        p.loc = _peek().loc;
        if (!_expectIdent(p.type, "(the parameter type)") || !_expectIdent(p.name, "(the parameter name)"))
            return false;
        if (_accept("=")) {
            if (!allow_defaults)
                _error(p.loc, "parameters of a glsl function can't have default values");
            p.def = _expr();
        }
        params.push_back(std::move(p));
        if (!_accept(","))
            break;
    }
    return _expect(")", "to close the parameter list");
}

StmtPtr Parser::_fn(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Fn;
    s->loc = loc;
    if (!_expectIdent(s->name, "after 'fn'") || !_fnParams(s->params, true)) {
        _syncToStatement();
        return nullptr;
    }
    if (!_expect("->", "before the return type (fn name(...) -> float { ... })") ||
        !_expectIdent(s->type, "(the return type)") ||
        !_expect("{", "to open the function body")) {
        _syncToStatement();
        return nullptr;
    }
    while (!_peek().is("}") && _peek().kind != Tok::End) {
        if (StmtPtr b = _statement(true, false))
            s->body.push_back(b);
    }
    _expect("}", "to close the function body");
    return s;
}

StmtPtr Parser::_glslFn(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::GlslFn;
    s->loc = loc;
    if (!_acceptWord("fn")) {
        _error(_peek().loc, "expected 'fn' after 'glsl' (glsl fn float name(vec2 p) { ... })");
        _syncToStatement();
        return nullptr;
    }
    if (!_expectIdent(s->type, "(the return type)") || !_expectIdent(s->name, "(the function name)") ||
        !_fnParams(s->params, false)) {
        _syncToStatement();
        return nullptr;
    }
    // The body is raw GLSL: read it from the source, not as tokens
    Token const& open = _peek();
    if (!open.is("{")) {
        _error(open.loc, "expected '{' to open the GLSL body");
        _syncToStatement();
        return nullptr;
    }
    s->raw_loc = open.loc;
    int const offset = open.loc.offset;
    _la.clear();
    int end = 0;
    if (!_lex.rawBlock(offset, s->raw, end)) {
        _error(s->raw_loc, "unbalanced braces in the GLSL body");
        _lex.seek(static_cast<int>(_lex.source().size()));
        return nullptr;
    }
    return s;
}

StmtPtr Parser::_template(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Template;
    s->loc = loc;
    if (!_expectIdent(s->name, "after 'template'")) {
        _syncToStatement();
        return nullptr;
    }
    // Optional empty parentheses: template burn() { ... }
    if (_accept("("))
        _expect(")", "(template inputs are declared with 'param' and 'texture' in the body)");
    if (!_expect("{", "to open the template body")) {
        _syncToStatement();
        return nullptr;
    }
    while (!_peek().is("}") && _peek().kind != Tok::End) {
        if (StmtPtr b = _statement(false, true))
            s->body.push_back(b);
    }
    _expect("}", "to close the template body");
    return s;
}

StmtPtr Parser::_use(SourceLoc loc)
{
    auto s = std::make_shared<Stmt>();
    s->kind = Stmt::Kind::Use;
    s->loc = loc;
    s->value = _postfix();
    if (_acceptWord("as"))
        _expectIdent(s->alias, "after 'as'");
    return s;
}

// ---------------------------------------------------------------- Expressions

static ExprPtr makeExpr(Expr::Kind kind, SourceLoc loc)
{
    auto e = std::make_shared<Expr>();
    e->kind = kind;
    e->loc = loc;
    return e;
}

ExprPtr Parser::_expr()
{
    return _ternary();
}

ExprPtr Parser::_ternary()
{
    ExprPtr cond = _binary(0);
    if (_peek().is("?")) {
        SourceLoc loc = _take().loc;
        auto e = makeExpr(Expr::Kind::Ternary, loc);
        e->kids.push_back(cond);
        e->kids.push_back(_ternary());
        _expect(":", "in the conditional expression (a ? b : c)");
        e->kids.push_back(_ternary());
        return e;
    }
    return cond;
}

ExprPtr Parser::_binary(int level)
{
    static std::vector<std::vector<char const*>> const levels = {
        { "||" },
        { "&&" },
        { "==", "!=" },
        { "<", ">", "<=", ">=" },
        { "+", "-" },
        { "*", "/", "%" },
    };
    if (level >= static_cast<int>(levels.size()))
        return _unary();
    ExprPtr lhs = _binary(level + 1);
    for (;;) {
        Token const& tok = _peek();
        char const* matched = nullptr;
        for (char const* op : levels[level])
            if (tok.is(op))
                matched = op;
        if (!matched)
            return lhs;
        SourceLoc loc = _take().loc;
        auto e = makeExpr(Expr::Kind::Binary, loc);
        e->text = matched;
        e->kids.push_back(lhs);
        e->kids.push_back(_binary(level + 1));
        lhs = e;
    }
}

ExprPtr Parser::_unary()
{
    Token const& tok = _peek();
    if (tok.is("-") || tok.is("!") || tok.is("+")) {
        Token op = _take();
        ExprPtr operand = _unary();
        if (op.text == "+")
            return operand;
        // Fold negative literals
        if (op.text == "-" && operand && operand->kind == Expr::Kind::Number) {
            operand->num = -operand->num;
            operand->loc = op.loc;
            return operand;
        }
        auto e = makeExpr(Expr::Kind::Unary, op.loc);
        e->text = op.text;
        e->kids.push_back(operand);
        return e;
    }
    return _postfix();
}

ExprPtr Parser::_postfix()
{
    ExprPtr e = _primary();
    for (;;) {
        if (_peek().is(".")) {
            SourceLoc loc = _take().loc;
            auto m = makeExpr(Expr::Kind::Member, loc);
            if (!_expectIdent(m->text, "after '.'"))
                return e;
            m->kids.push_back(e);
            e = m;
        }
        else if (_peek().is("(")) {
            SourceLoc loc = _take().loc;
            auto c = makeExpr(Expr::Kind::Call, e ? e->loc : loc);
            c->kids.push_back(e);
            while (!_peek().is(")") && _peek().kind != Tok::End) {
                std::string name;
                if (_peek().kind == Tok::Ident && _peek(1).is(":")) {
                    name = _take().text;
                    _take();
                }
                c->arg_names.push_back(name);
                c->kids.push_back(_expr());
                if (!_accept(","))
                    break;
            }
            _expect(")", "to close the argument list");
            e = c;
        }
        else {
            return e;
        }
    }
}

static float hexComponent(std::string const& hex, size_t i, bool short_form)
{
    auto digit = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return 0;
    };
    int v = short_form ? digit(hex[i]) * 17 : digit(hex[2 * i]) * 16 + digit(hex[2 * i + 1]);
    return static_cast<float>(v) / 255.f;
}

ExprPtr Parser::_primary()
{
    Token const& tok = _peek();
    SourceLoc const loc = tok.loc;
    switch (tok.kind) {
    case Tok::Number: {
        Token t = _take();
        auto e = makeExpr(Expr::Kind::Number, loc);
        e->num = t.number;
        e->is_int = t.is_int;
        return e;
    }
    case Tok::String: {
        auto e = makeExpr(Expr::Kind::String, loc);
        e->text = _take().text;
        return e;
    }
    case Tok::Color: {
        std::string hex = _take().text;
        auto e = makeExpr(Expr::Kind::Color, loc);
        bool const short_form = hex.size() <= 4;
        size_t const count = short_form ? hex.size() : hex.size() / 2;
        for (size_t i = 0; i < count; ++i)
            e->rgba[i] = hexComponent(hex, i, short_form);
        e->components = static_cast<int>(count);
        return e;
    }
    case Tok::Ident: {
        Token t = _take();
        if (t.text == "true" || t.text == "false") {
            auto e = makeExpr(Expr::Kind::Bool, loc);
            e->num = t.text == "true" ? 1.0 : 0.0;
            return e;
        }
        auto e = makeExpr(Expr::Kind::Ident, loc);
        e->text = t.text;
        return e;
    }
    case Tok::Punct:
        if (tok.is("(")) {
            _take();
            ExprPtr inner = _expr();
            _expect(")", "to close the parenthesis");
            return inner;
        }
        if (tok.is("[")) {
            _take();
            auto e = makeExpr(Expr::Kind::Ramp, loc);
            while (!_peek().is("]") && _peek().kind != Tok::End) {
                ExprPtr pos = _ternary();
                _expect(":", "between the stop position and its color ([0.0: #000000, 1.0: #ffffff])");
                ExprPtr color = _ternary();
                e->stops.emplace_back(pos, color);
                if (!_accept(","))
                    break;
            }
            _expect("]", "to close the ramp");
            return e;
        }
        break;
    default:
        break;
    }
    _error(loc, "expected a value, found " + describe(tok));
    // Return a dummy number so that parsing goes on
    auto e = makeExpr(Expr::Kind::Number, loc);
    if (tok.kind != Tok::End && !tok.is(")") && !tok.is("}") && !tok.is("]") && !tok.is(","))
        _take();
    return e;
}

} // namespace sgm
