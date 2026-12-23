// Pure-K multi-language syntax highlighter for KChat fenced code blocks.
// Produces sorted, UTF-8-boundary-aligned `kgpui::TextHighlight` spans per line
// with cross-line block-comment and Python triple-quote state.

namespace syntax;

import std;
import kgpui;
import src.interfaces.theme;

const LANG_GENERIC: i32 = 0;
const LANG_K:       i32 = 1;
const LANG_RUST:    i32 = 2;
const LANG_JS:      i32 = 3;
const LANG_PY:      i32 = 4;
const LANG_GO:      i32 = 5;
const LANG_CFAM:    i32 = 6;
const LANG_SQL:     i32 = 7;
const LANG_JSON:    i32 = 8;
const LANG_YAML:    i32 = 9;
const LANG_SH:      i32 = 10;

const TOK_COMMENT:  i32 = 1;
const TOK_KEYWORD:  i32 = 2;
const TOK_TYPE:     i32 = 3;
const TOK_FUNC:     i32 = 4;
const TOK_STRING:   i32 = 5;
const TOK_NUMBER:   i32 = 6;
const TOK_ATTR:     i32 = 7;
const TOK_OP:       i32 = 8;

struct LexState {
    in_block_comment: bool = false,
    triple_quote:     u8   = 0,
}

fn lang_id(lang_upper: const u8[:]) -> i32 {
    if lang_upper == "K" || lang_upper == "KLANG" || lang_upper == "KCL" { return LANG_K; }
    if lang_upper == "RS" || lang_upper == "RUST" { return LANG_RUST; }
    if lang_upper == "JS" || lang_upper == "JSX" || lang_upper == "TS" || lang_upper == "TSX" ||
       lang_upper == "JAVASCRIPT" || lang_upper == "TYPESCRIPT" { return LANG_JS; }
    if lang_upper == "PY" || lang_upper == "PYTHON" || lang_upper == "PY3" { return LANG_PY; }
    if lang_upper == "GO" || lang_upper == "GOLANG" { return LANG_GO; }
    if lang_upper == "C" || lang_upper == "CPP" || lang_upper == "C++" || lang_upper == "CC" ||
       lang_upper == "CXX" || lang_upper == "H" || lang_upper == "HPP" || lang_upper == "JAVA" ||
       lang_upper == "SWIFT" || lang_upper == "CS" || lang_upper == "CSHARP" || lang_upper == "KT" ||
       lang_upper == "KOTLIN" { return LANG_CFAM; }
    if lang_upper == "SQL" || lang_upper == "POSTGRES" || lang_upper == "POSTGRESQL" ||
       lang_upper == "SQLITE" || lang_upper == "MYSQL" { return LANG_SQL; }
    if lang_upper == "JSON" || lang_upper == "JSONC" { return LANG_JSON; }
    if lang_upper == "YAML" || lang_upper == "YML" || lang_upper == "TOML" || lang_upper == "INI" { return LANG_YAML; }
    if lang_upper == "SH" || lang_upper == "BASH" || lang_upper == "ZSH" || lang_upper == "SHELL" ||
       lang_upper == "FISH" { return LANG_SH; }
    return LANG_GENERIC;
}

// Calibrated One Dark Pro (dark) & GitHub Light (light) syntax token palette.
fn token_style(kind: i32, dark: bool) -> kgpui::HighlightStyle {
    if kind == TOK_COMMENT {
        return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0x6e778a) } else { theme::hex(0x6e7781) }, .. };
    }
    if kind == TOK_KEYWORD {
        return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0xc678dd) } else { theme::hex(0x8250df) }, weight: 600, .. };
    }
    if kind == TOK_TYPE {
        return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0xe5c07b) } else { theme::hex(0x953800) }, .. };
    }
    if kind == TOK_FUNC {
        return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0x61afef) } else { theme::hex(0x0550ae) }, .. };
    }
    if kind == TOK_STRING {
        return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0x98c379) } else { theme::hex(0x0a6c3c) }, .. };
    }
    if kind == TOK_NUMBER {
        return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0xd19a66) } else { theme::hex(0xb35900) }, .. };
    }
    if kind == TOK_ATTR {
        return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0x56b6c2) } else { theme::hex(0x0b7285) }, .. };
    }
    return kgpui::HighlightStyle { has_color: true, color: if dark { theme::hex(0x8b95a8) } else { theme::hex(0x57606a) }, .. };
}

fn is_ident_start(b: u8) -> bool {
    return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || b == '_';
}

fn is_ident_cont(b: u8) -> bool {
    return is_ident_start(b) || (b >= '0' && b <= '9');
}

fn is_digit(b: u8) -> bool {
    return b >= '0' && b <= '9';
}

fn is_hex_digit(b: u8) -> bool {
    return is_digit(b) || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F');
}

fn is_nbsp_at(s: const u8[:], pos: i64) -> bool {
    return pos >= 0 && pos + 1 < s.len && s[pos] == 0xc2 && s[pos + 1] == 0xa0;
}

fn is_op_byte(b: u8) -> bool {
    return b == '(' || b == ')' || b == '{' || b == '}' || b == '[' || b == ']' ||
           b == ';' || b == ',' || b == '.' || b == ':' || b == '=' || b == '+' ||
           b == '-' || b == '*' || b == '/' || b == '<' || b == '>' || b == '&' ||
           b == '|' || b == '!' || b == '?' || b == '^' || b == '%' || b == '~';
}

fn is_literal_word(w: const u8[:]) -> bool {
    return w == "true" || w == "false" || w == "null" || w == "nil" ||
           w == "True" || w == "False" || w == "None" || w == "undefined" ||
           w == "nullptr" || w == "NULL" || w == "TRUE" || w == "FALSE" || w == "NaN" || w == "Infinity";
}

fn is_screaming_const(w: const u8[:]) -> bool {
    if w.len < 2 { return false; }
    var has_upper = false;
    for b in w {
        if b >= 'A' && b <= 'Z' { has_upper = true; }
        else if (b >= '0' && b <= '9') || b == '_' {}
        else { return false; }
    }
    return has_upper;
}

fn is_pascal_type(w: const u8[:]) -> bool {
    if w.len < 2 || w[0] < 'A' || w[0] > 'Z' { return false; }
    for b in w[1..] {
        if b >= 'a' && b <= 'z' { return true; }
    }
    return false;
}

fn is_sql_keyword(w: const u8[:]) -> bool {
    if w.len == 0 || w.len > 16 { return false; }
    var up: u8[..16] = "";
    for b in w {
        if b >= 'a' && b <= 'z' { up.push(b - 32); } else { up.push(b); }
    }
    let u = up[..];
    return u == "SELECT" || u == "FROM" || u == "WHERE" || u == "INSERT" || u == "INTO" ||
           u == "VALUES" || u == "UPDATE" || u == "SET" || u == "DELETE" || u == "CREATE" ||
           u == "ALTER" || u == "DROP" || u == "TABLE" || u == "INDEX" || u == "VIEW" ||
           u == "JOIN" || u == "LEFT" || u == "RIGHT" || u == "INNER" || u == "OUTER" ||
           u == "ON" || u == "AS" || u == "AND" || u == "OR" || u == "NOT" || u == "IN" ||
           u == "IS" || u == "ORDER" || u == "BY" || u == "GROUP" || u == "HAVING" ||
           u == "LIMIT" || u == "OFFSET" || u == "DISTINCT" || u == "PRIMARY" || u == "KEY" ||
           u == "FOREIGN" || u == "REFERENCES" || u == "UNIQUE" || u == "DEFAULT" ||
           u == "BEGIN" || u == "COMMIT" || u == "ROLLBACK" || u == "RETURNING" ||
           u == "EXISTS" || u == "IF" || u == "CASE" || u == "WHEN" || u == "THEN" ||
           u == "ELSE" || u == "END" || u == "UNION" || u == "ALL" || u == "ASC" ||
           u == "DESC" || u == "LIKE" || u == "ILIKE" || u == "CONFLICT" || u == "DO" ||
           u == "NOTHING" || u == "PRAGMA" || u == "WITH";
}

fn is_sql_type(w: const u8[:]) -> bool {
    if w.len == 0 || w.len > 16 { return false; }
    var up: u8[..16] = "";
    for b in w {
        if b >= 'a' && b <= 'z' { up.push(b - 32); } else { up.push(b); }
    }
    let u = up[..];
    return u == "INT" || u == "INTEGER" || u == "BIGINT" || u == "SMALLINT" || u == "SERIAL" ||
           u == "TEXT" || u == "VARCHAR" || u == "CHAR" || u == "BLOB" || u == "BYTEA" ||
           u == "BOOL" || u == "BOOLEAN" || u == "REAL" || u == "FLOAT" || u == "DOUBLE" ||
           u == "NUMERIC" || u == "DECIMAL" || u == "TIMESTAMP" || u == "TIMESTAMPTZ" ||
           u == "DATE" || u == "JSON" || u == "JSONB" || u == "UUID";
}

fn is_keyword(w: const u8[:], lang: i32) -> bool {
    if lang == LANG_SQL { return is_sql_keyword(w); }
    if lang == LANG_JSON || lang == LANG_YAML { return false; }
    if lang == LANG_SH {
        return w == "if" || w == "then" || w == "else" || w == "elif" || w == "fi" ||
               w == "for" || w == "do" || w == "done" || w == "while" || w == "until" ||
               w == "case" || w == "esac" || w == "in" || w == "function" || w == "local" ||
               w == "export" || w == "return" || w == "exit" || w == "set" || w == "unset" ||
               w == "trap" || w == "shift" || w == "source" || w == "break" || w == "continue";
    }
    if lang == LANG_PY {
        return w == "def" || w == "class" || w == "return" || w == "if" || w == "elif" ||
               w == "else" || w == "for" || w == "while" || w == "in" || w == "not" ||
               w == "and" || w == "or" || w == "is" || w == "import" || w == "from" ||
               w == "as" || w == "with" || w == "try" || w == "except" || w == "finally" ||
               w == "raise" || w == "pass" || w == "break" || w == "continue" || w == "lambda" ||
               w == "yield" || w == "async" || w == "await" || w == "global" || w == "nonlocal" ||
               w == "del" || w == "assert" || w == "match" || w == "case";
    }
    if lang == LANG_GO {
        return w == "func" || w == "package" || w == "import" || w == "type" || w == "struct" ||
               w == "interface" || w == "var" || w == "const" || w == "return" || w == "if" ||
               w == "else" || w == "for" || w == "range" || w == "switch" || w == "case" ||
               w == "default" || w == "select" || w == "go" || w == "defer" || w == "chan" ||
               w == "map" || w == "break" || w == "continue" || w == "fallthrough" || w == "goto";
    }
    if lang == LANG_JS {
        return w == "function" || w == "const" || w == "let" || w == "var" || w == "return" ||
               w == "if" || w == "else" || w == "for" || w == "while" || w == "do" ||
               w == "switch" || w == "case" || w == "default" || w == "break" || w == "continue" ||
               w == "class" || w == "extends" || w == "implements" || w == "interface" || w == "type" ||
               w == "enum" || w == "import" || w == "export" || w == "from" || w == "as" ||
               w == "async" || w == "await" || w == "new" || w == "this" || w == "super" ||
               w == "try" || w == "catch" || w == "finally" || w == "throw" || w == "typeof" ||
               w == "instanceof" || w == "in" || w == "of" || w == "void" || w == "readonly" ||
               w == "private" || w == "public" || w == "protected";
    }
    if lang == LANG_RUST {
        return w == "fn" || w == "let" || w == "mut" || w == "const" || w == "static" ||
               w == "struct" || w == "enum" || w == "trait" || w == "impl" || w == "pub" ||
               w == "use" || w == "mod" || w == "crate" || w == "match" || w == "if" ||
               w == "else" || w == "for" || w == "while" || w == "loop" || w == "in" ||
               w == "return" || w == "break" || w == "continue" || w == "async" || w == "await" ||
               w == "move" || w == "ref" || w == "where" || w == "type" || w == "unsafe" ||
               w == "extern" || w == "as" || w == "self" || w == "super" || w == "dyn";
    }
    if lang == LANG_CFAM {
        return w == "const" || w == "static" || w == "struct" || w == "class" || w == "enum" ||
               w == "union" || w == "typedef" || w == "namespace" || w == "template" || w == "typename" ||
               w == "public" || w == "private" || w == "protected" || w == "virtual" || w == "override" ||
               w == "final" || w == "return" || w == "if" || w == "else" || w == "for" ||
               w == "while" || w == "do" || w == "switch" || w == "case" || w == "default" ||
               w == "break" || w == "continue" || w == "new" || w == "delete" || w == "try" ||
               w == "catch" || w == "throw" || w == "sizeof" || w == "auto" || w == "using" ||
               w == "import" || w == "package" || w == "extends" || w == "implements" ||
               w == "func" || w == "guard" || w == "let" || w == "var" || w == "defer" || w == "async" || w == "await";
    }
    // LANG_K and LANG_GENERIC
    return w == "fn" || w == "let" || w == "var" || w == "const" || w == "struct" ||
           w == "enum" || w == "union" || w == "import" || w == "namespace" || w == "export" ||
           w == "extern" || w == "raw" || w == "ptr" || w == "return" || w == "if" ||
           w == "else" || w == "while" || w == "for" || w == "in" || w == "break" ||
           w == "continue" || w == "match" || w == "defer" || w == "guard" || w == "requires" ||
           w == "ensures" || w == "invariant" || w == "assert" || w == "as" || w == "pub" ||
           w == "type" || w == "trait" || w == "impl" || w == "async" || w == "await" ||
           w == "func" || w == "def" || w == "function" || w == "class" || w == "from";
}

fn is_builtin_type(w: const u8[:], lang: i32) -> bool {
    if lang == LANG_SQL { return is_sql_type(w); }
    if lang == LANG_JSON || lang == LANG_YAML || lang == LANG_SH { return false; }
    if lang == LANG_PY {
        return w == "int" || w == "str" || w == "float" || w == "bool" || w == "list" ||
               w == "dict" || w == "set" || w == "tuple" || w == "bytes" || w == "object" || w == "any";
    }
    if lang == LANG_JS {
        return w == "string" || w == "number" || w == "boolean" || w == "any" || w == "unknown" ||
               w == "never" || w == "object" || w == "bigint" || w == "symbol";
    }
    if lang == LANG_GO {
        return w == "int" || w == "int8" || w == "int16" || w == "int32" || w == "int64" ||
               w == "uint" || w == "uint8" || w == "uint16" || w == "uint32" || w == "uint64" ||
               w == "uintptr" || w == "byte" || w == "rune" || w == "string" || w == "bool" ||
               w == "error" || w == "float32" || w == "float64" || w == "any";
    }
    if lang == LANG_CFAM {
        return w == "int" || w == "long" || w == "short" || w == "char" || w == "void" ||
               w == "float" || w == "double" || w == "bool" || w == "unsigned" || w == "signed" ||
               w == "size_t" || w == "uint8_t" || w == "uint16_t" || w == "uint32_t" || w == "uint64_t" ||
               w == "int8_t" || w == "int16_t" || w == "int32_t" || w == "int64_t" || w == "string";
    }
    // K, Rust, Generic primitive types
    return w == "i8" || w == "i16" || w == "i32" || w == "i64" || w == "i128" || w == "isize" ||
           w == "u8" || w == "u16" || w == "u32" || w == "u64" || w == "u128" || w == "usize" ||
           w == "f32" || w == "f64" || w == "bool" || w == "void" || w == "char" || w == "str" ||
           w == "Self";
}

fn supports_slash_comments(lang: i32) -> bool {
    return lang != LANG_PY && lang != LANG_YAML && lang != LANG_SH && lang != LANG_SQL;
}

fn supports_hash_comments(lang: i32) -> bool {
    return lang == LANG_PY || lang == LANG_YAML || lang == LANG_SH || lang == LANG_GENERIC;
}

fn valid_span_bounds(s: i64, e: i64, line_len: i64) -> bool {
    return s >= 0 && e > s && e <= line_len;
}

fn push_span(spans: kgpui::TextHighlight[>..]&, s: i64, e: i64, line_len: i64, kind: i32, dark: bool) {
    if line_len < 0 || !valid_span_bounds(s, e, line_len) { return; }
    if spans.len >= 96 { return; }
    if spans.len > 0 && s < spans[spans.len - 1].end { return; }
    spans.push(kgpui::TextHighlight { s, e, token_style(kind, dark) });
}

fn scan_quoted(line: const u8[:], start: i64, quote: u8) -> i64 {
    var j = start + 1;
    while j < line.len {
        let b = line[j];
        if b == '\\' && j + 1 < line.len {
            let next_b = line[j + 1];
            if next_b >= 0x80 { j = kgpui::next_grapheme(line, j + 1); } else { j += 2; }
            continue;
        }
        if b == quote { return j + 1; }
        if b >= 0x80 { j = kgpui::next_grapheme(line, j); } else { j += 1; }
    }
    return line.len;
}

fn next_non_space(line: const u8[:], pos: i64) -> i64 {
    var k = pos;
    while k < line.len {
        if line[k] == ' ' || line[k] == '\t' { k += 1; continue; }
        if is_nbsp_at(line, k) { k += 2; continue; }
        break;
    }
    return k;
}

fn highlight_line(line: const u8[:], lang: i32, dark: bool, state: LexState&, spans: kgpui::TextHighlight[>..]&) {
    spans.clear();
    if line.len == 0 { return; }
    var i: i64 = 0;

    // 1. Continue multi-line block comment /* ... */
    if state.in_block_comment {
        var j: i64 = 0;
        while j + 1 < line.len {
            if line[j] == '*' && line[j + 1] == '/' {
                push_span(spans, 0, j + 2, line.len, TOK_COMMENT, dark);
                state.in_block_comment = false;
                i = j + 2;
                break;
            }
            if line[j] >= 0x80 { j = kgpui::next_grapheme(line, j); } else { j += 1; }
        }
        if state.in_block_comment {
            push_span(spans, 0, line.len, line.len, TOK_COMMENT, dark);
            return;
        }
    }

    // 2. Continue Python triple-quoted string """...""" / '''...'''
    if state.triple_quote != 0 {
        let q = state.triple_quote;
        var j = i;
        while j + 2 < line.len {
            if line[j] == '\\' && j + 1 < line.len {
                if line[j + 1] >= 0x80 { j = kgpui::next_grapheme(line, j + 1); } else { j += 2; }
                continue;
            }
            if line[j] == q && line[j + 1] == q && line[j + 2] == q {
                push_span(spans, i, j + 3, line.len, TOK_STRING, dark);
                state.triple_quote = 0;
                i = j + 3;
                break;
            }
            if line[j] >= 0x80 { j = kgpui::next_grapheme(line, j); } else { j += 1; }
        }
        if state.triple_quote != 0 {
            push_span(spans, i, line.len, line.len, TOK_STRING, dark);
            return;
        }
    }

    // 3. Scan tokens across the line
    while i < line.len {
        let b = line[i];

        // Spaces & leading UTF-8 NBSP indentation
        if b == ' ' || b == '\t' || b == '\r' { i += 1; continue; }
        if is_nbsp_at(line, i) { i += 2; continue; }
        if b >= 0x80 { i = kgpui::next_grapheme(line, i); continue; }

        // Line comment: //
        if b == '/' && i + 1 < line.len && line[i + 1] == '/' && supports_slash_comments(lang) {
            push_span(spans, i, line.len, line.len, TOK_COMMENT, dark);
            return;
        }

        // Block comment: /* ... */
        if b == '/' && i + 1 < line.len && line[i + 1] == '*' && (supports_slash_comments(lang) || lang == LANG_SQL) {
            var j = i + 2;
            var closed = false;
            while j + 1 < line.len {
                if line[j] == '*' && line[j + 1] == '/' {
                    push_span(spans, i, j + 2, line.len, TOK_COMMENT, dark);
                    i = j + 2;
                    closed = true;
                    break;
                }
                if line[j] >= 0x80 { j = kgpui::next_grapheme(line, j); } else { j += 1; }
            }
            if !closed {
                push_span(spans, i, line.len, line.len, TOK_COMMENT, dark);
                state.in_block_comment = true;
                return;
            }
            continue;
        }

        // SQL line comment: --
        if b == '-' && i + 1 < line.len && line[i + 1] == '-' && lang == LANG_SQL {
            push_span(spans, i, line.len, line.len, TOK_COMMENT, dark);
            return;
        }

        // '#' comments, Rust attributes #[...], or C/C++ preprocessor #include
        if b == '#' {
            if lang == LANG_RUST && i + 1 < line.len && (line[i + 1] == '[' || (line[i + 1] == '!' && i + 2 < line.len && line[i + 2] == '[')) {
                var j = i + 2;
                while j < line.len && line[j] != ']' {
                    if line[j] >= 0x80 { j = kgpui::next_grapheme(line, j); } else { j += 1; }
                }
                if j < line.len && line[j] == ']' { j += 1; }
                push_span(spans, i, j, line.len, TOK_ATTR, dark);
                i = j;
                continue;
            }
            if lang == LANG_CFAM && i + 1 < line.len && is_ident_start(line[i + 1]) {
                var j = i + 2;
                while j < line.len && is_ident_cont(line[j]) { j += 1; }
                push_span(spans, i, j, line.len, TOK_ATTR, dark);
                i = j;
                continue;
            }
            if supports_hash_comments(lang) {
                push_span(spans, i, line.len, line.len, TOK_COMMENT, dark);
                return;
            }
        }

        // Python triple-quoted strings """ / '''
        if lang == LANG_PY && (b == '"' || b == '\'') && i + 2 < line.len && line[i + 1] == b && line[i + 2] == b {
            var j = i + 3;
            var closed = false;
            while j + 2 < line.len {
                if line[j] == '\\' && j + 1 < line.len {
                    if line[j + 1] >= 0x80 { j = kgpui::next_grapheme(line, j + 1); } else { j += 2; }
                    continue;
                }
                if line[j] == b && line[j + 1] == b && line[j + 2] == b {
                    push_span(spans, i, j + 3, line.len, TOK_STRING, dark);
                    i = j + 3;
                    closed = true;
                    break;
                }
                if line[j] >= 0x80 { j = kgpui::next_grapheme(line, j); } else { j += 1; }
            }
            if !closed {
                push_span(spans, i, line.len, line.len, TOK_STRING, dark);
                state.triple_quote = b;
                return;
            }
            continue;
        }

        // Double-quoted strings (and JSON object keys "key":)
        if b == '"' {
            let e = scan_quoted(line, i, '"');
            var kind = TOK_STRING;
            if lang == LANG_JSON || lang == LANG_YAML {
                let nk = next_non_space(line, e);
                if nk < line.len && line[nk] == ':' { kind = TOK_ATTR; }
            }
            push_span(spans, i, e, line.len, kind, dark);
            i = e;
            continue;
        }

        // Single-quoted strings / Rust lifetimes
        if b == '\'' {
            if lang == LANG_RUST && i + 1 < line.len && is_ident_start(line[i + 1]) {
                // Distinguish lifetime ('a, 'static) from char literal ('x')
                if !(i + 2 < line.len && line[i + 2] == '\'') {
                    var j = i + 2;
                    while j < line.len && is_ident_cont(line[j]) { j += 1; }
                    push_span(spans, i, j, line.len, TOK_ATTR, dark);
                    i = j;
                    continue;
                }
            }
            let e = scan_quoted(line, i, '\'');
            push_span(spans, i, e, line.len, TOK_STRING, dark);
            i = e;
            continue;
        }

        // Backtick template / raw strings
        if b == '`' {
            let e = scan_quoted(line, i, '`');
            push_span(spans, i, e, line.len, TOK_STRING, dark);
            i = e;
            continue;
        }

        // Decorators / annotations: @Command, @Table, @decorator
        if b == '@' && i + 1 < line.len && is_ident_start(line[i + 1]) {
            var j = i + 2;
            while j < line.len && is_ident_cont(line[j]) { j += 1; }
            push_span(spans, i, j, line.len, TOK_ATTR, dark);
            i = j;
            continue;
        }

        // Shell variables: $VAR, ${VAR}
        if b == '$' && (lang == LANG_SH || lang == LANG_GENERIC) && i + 1 < line.len {
            if line[i + 1] == '{' {
                var j = i + 2;
                while j < line.len && line[j] != '}' { j += 1; }
                if j < line.len && line[j] == '}' { j += 1; }
                push_span(spans, i, j, line.len, TOK_ATTR, dark);
                i = j;
                continue;
            } else if is_ident_start(line[i + 1]) || is_digit(line[i + 1]) {
                var j = i + 2;
                while j < line.len && is_ident_cont(line[j]) { j += 1; }
                push_span(spans, i, j, line.len, TOK_ATTR, dark);
                i = j;
                continue;
            }
        }

        // Shell CLI flags: --flag / -f
        if lang == LANG_SH && b == '-' && i + 1 < line.len && (line[i + 1] == '-' || is_ident_start(line[i + 1])) &&
           (i == 0 || line[i - 1] == ' ' || line[i - 1] == '\t' || (i >= 2 && is_nbsp_at(line, i - 2))) {
            var j = i + 1;
            if j < line.len && line[j] == '-' { j += 1; }
            if j < line.len && is_ident_start(line[j]) {
                while j < line.len && (is_ident_cont(line[j]) || line[j] == '-') { j += 1; }
                push_span(spans, i, j, line.len, TOK_ATTR, dark);
                i = j;
                continue;
            }
        }

        // Numeric literals (dec, hex, bin, oct, float, underscores, type suffix)
        if is_digit(b) {
            var j = i + 1;
            if b == '0' && j < line.len && (line[j] == 'x' || line[j] == 'X') {
                j += 1;
                while j < line.len && (is_hex_digit(line[j]) || line[j] == '_') { j += 1; }
            } else if b == '0' && j < line.len && (line[j] == 'b' || line[j] == 'B' || line[j] == 'o' || line[j] == 'O') {
                j += 1;
                while j < line.len && (is_digit(line[j]) || line[j] == '_') { j += 1; }
            } else {
                while j < line.len && (is_digit(line[j]) || line[j] == '_') { j += 1; }
                if j + 1 < line.len && line[j] == '.' && is_digit(line[j + 1]) {
                    j += 2;
                    while j < line.len && (is_digit(line[j]) || line[j] == '_') { j += 1; }
                }
                if j < line.len && (line[j] == 'e' || line[j] == 'E') {
                    var ej = j + 1;
                    if ej < line.len && (line[ej] == '+' || line[ej] == '-') { ej += 1; }
                    if ej < line.len && is_digit(line[ej]) {
                        j = ej + 1;
                        while j < line.len && (is_digit(line[j]) || line[j] == '_') { j += 1; }
                    }
                }
            }
            // Optional primitive suffix (e.g. 42u64, 1.0f32)
            while j < line.len && is_ident_cont(line[j]) { j += 1; }
            push_span(spans, i, j, line.len, TOK_NUMBER, dark);
            i = j;
            continue;
        }

        // Identifiers, keywords, types, functions, constants, YAML/TOML keys
        if is_ident_start(b) {
            var j = i + 1;
            while j < line.len && is_ident_cont(line[j]) { j += 1; }
            let word = line[i..j];
            let nk = next_non_space(line, j);

            if lang == LANG_YAML && nk < line.len && (line[nk] == ':' || line[nk] == '=') {
                push_span(spans, i, j, line.len, TOK_ATTR, dark);
            } else if is_literal_word(word) {
                push_span(spans, i, j, line.len, TOK_NUMBER, dark);
            } else if is_keyword(word, lang) {
                push_span(spans, i, j, line.len, TOK_KEYWORD, dark);
            } else if is_builtin_type(word, lang) {
                push_span(spans, i, j, line.len, TOK_TYPE, dark);
            } else if j < line.len && line[j] == '!' && j + 1 < line.len &&
                      (line[j + 1] == '(' || line[j + 1] == '[' || line[j + 1] == '{') {
                // Rust / K macro call: println!(...)
                j += 1;
                push_span(spans, i, j, line.len, TOK_ATTR, dark);
            } else if nk < line.len && line[nk] == '(' {
                push_span(spans, i, j, line.len, TOK_FUNC, dark);
            } else if is_screaming_const(word) {
                push_span(spans, i, j, line.len, TOK_NUMBER, dark);
            } else if is_pascal_type(word) {
                push_span(spans, i, j, line.len, TOK_TYPE, dark);
            }
            i = j;
            continue;
        }

        // Operators and punctuation (coalesced for minimal span count)
        if is_op_byte(b) {
            var j = i + 1;
            while j < line.len && is_op_byte(line[j]) {
                // Stop before comment starters or shell flags
                if line[j] == '/' && j + 1 < line.len && (line[j + 1] == '/' || line[j + 1] == '*') { break; }
                if line[j] == '-' && j + 1 < line.len && line[j + 1] == '-' && lang == LANG_SQL { break; }
                j += 1;
            }
            push_span(spans, i, j, line.len, TOK_OP, dark);
            i = j;
            continue;
        }

        i += 1;
    }
}
