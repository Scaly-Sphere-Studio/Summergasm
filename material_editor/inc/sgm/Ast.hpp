#pragma once

// Tokens, syntax tree, lexer & parser of the SGM material language.

#include "sgm/Types.hpp"

#include <deque>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace sgm {

// ---------------------------------------------------------------- Tokens

enum class Tok {
    End,
    Ident,
    Number,
    String,
    Color,      // #rgb, #rgba, #rrggbb, #rrggbbaa
    Punct,      // ( ) { } [ ] , : ; . = + - * / % < > <= >= == != && || ! ? ->
    Error,
};

struct Token {
    Tok kind{ Tok::End };
    std::string text;       // Identifier, punctuation, string content, hex digits
    double number{ 0.0 };
    bool is_int{ false };   // Number written without '.' or exponent
    SourceLoc loc;
    int end{ 0 };           // Offset after the token

    bool is(char const* punct) const { return kind == Tok::Punct && text == punct; }
    bool isWord(char const* word) const { return kind == Tok::Ident && text == word; }
};

class Lexer {
public:
    explicit Lexer(std::string const& source);
    Token next();
    // Moves back (or forward) to an offset of the source. Lines are recomputed.
    void seek(int offset);
    // Raw text of a { } block starting at 'offset' (on the '{'), braces balanced,
    // comments skipped. Returns the inside text and moves after the '}'.
    bool rawBlock(int offset, std::string& text, int& end);
    std::string const& source() const noexcept { return _src; }

private:
    std::string const& _src;
    int _pos{ 0 };
    int _line{ 1 };
    int _col{ 1 };
    void _advance(int n = 1);
    void _skipSpace();
};

// ---------------------------------------------------------------- Syntax tree

struct Expr;
using ExprPtr = std::shared_ptr<Expr>;

struct Expr {
    enum class Kind {
        Number,     // num, is_int
        Bool,       // num (0/1)
        Color,      // rgba, components (3 or 4)
        String,     // text
        Ident,      // text
        Member,     // kids[0].text
        Call,       // kids[0](kids[1..]) with arg_names
        Unary,      // text kids[0]
        Binary,     // kids[0] text kids[1]
        Ternary,    // kids[0] ? kids[1] : kids[2]
        Ramp,       // stops
    };
    Kind kind{ Kind::Number };
    SourceLoc loc;
    std::string text;
    double num{ 0.0 };
    bool is_int{ false };
    float rgba[4]{ 0.f, 0.f, 0.f, 1.f };
    int components{ 3 };
    std::vector<ExprPtr> kids;
    std::vector<std::string> arg_names;     // Call: one per argument, "" when positional
    std::vector<std::pair<ExprPtr, ExprPtr>> stops; // Ramp: position, color
};

struct Stmt;
using StmtPtr = std::shared_ptr<Stmt>;

struct FnParam {
    std::string type;
    std::string name;
    ExprPtr def;            // Default value, or null
    SourceLoc loc;
};

struct Stmt {
    enum class Kind {
        Import,     // path, alias, use_all
        Settings,   // settings
        Param,      // type name = value range(range_min, range_max)
        Texture,    // name = path
        Const,      // type? name = value
        Let,        // exported, name = value
        Output,     // output.name = value
        Fn,         // name(params) -> type { body }
        GlslFn,     // glsl fn type name(params) { raw }
        Template,   // name { body }
        Use,        // use value (a Call or a name) as alias
        Return,     // return value
    };
    Kind kind{ Kind::Let };
    SourceLoc loc;
    std::string name;
    std::string type;
    std::string path;
    std::string alias;
    bool exported{ false };
    bool use_all{ false };
    ExprPtr value;
    ExprPtr range_min;
    ExprPtr range_max;
    std::vector<std::pair<std::string, ExprPtr>> settings;
    std::vector<FnParam> params;
    std::vector<StmtPtr> body;
    std::string raw;
    SourceLoc raw_loc;
};

struct FileAst {
    std::string header;     // "material", "module" or "" (no header)
    std::string name;
    SourceLoc header_loc;
    std::vector<StmtPtr> stmts;
};

// ---------------------------------------------------------------- Parser

class Parser {
public:
    Parser(std::string const& source, std::string const& display_name,
        std::vector<Diagnostic>& diags);
    FileAst parseFile();
    // Parses a lone expression (node defaults); errors go to the diagnostics
    ExprPtr parseLoneExpression();

private:
    Lexer _lex;
    std::string _file;
    std::vector<Diagnostic>& _diags;
    std::deque<Token> _la;
    int _errors_at_line{ -1 };

    Token const& _peek(size_t k = 0);
    Token _take();
    bool _accept(char const* punct);
    bool _acceptWord(char const* word);
    bool _expect(char const* punct, char const* context);
    bool _expectIdent(std::string& out, char const* context);
    void _error(SourceLoc loc, std::string const& msg);
    void _syncToStatement();
    bool _atStatementStart();

    StmtPtr _statement(bool in_fn, bool in_template);
    StmtPtr _import(SourceLoc loc);
    StmtPtr _settings(SourceLoc loc);
    StmtPtr _param(SourceLoc loc);
    StmtPtr _texture(SourceLoc loc);
    StmtPtr _const(SourceLoc loc);
    StmtPtr _let(SourceLoc loc, bool exported);
    StmtPtr _output(SourceLoc loc);
    StmtPtr _fn(SourceLoc loc);
    StmtPtr _glslFn(SourceLoc loc);
    StmtPtr _template(SourceLoc loc);
    StmtPtr _use(SourceLoc loc);
    bool _fnParams(std::vector<FnParam>& params, bool allow_defaults);

    ExprPtr _expr();
    ExprPtr _ternary();
    ExprPtr _binary(int level);
    ExprPtr _unary();
    ExprPtr _postfix();
    ExprPtr _primary();
};

} // namespace sgm
