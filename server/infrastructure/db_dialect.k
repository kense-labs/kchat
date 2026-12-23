// KChat Server Infrastructure Layer: Single Database Dialect & Storage Adapter.
// ALL database-engine-specific logic (connection URLs, DDL types, pragmas, JSON/string SQL dialects)
// is strictly isolated here so switching databases (SQLite <-> PostgreSQL <-> future backends)
// never requires modifying business logic, repositories, or HTTP/WS gateways.

namespace db_dialect;

import std;
import os;
import kboot_ddd;
import kboot_orm;

fn is_pg(db: const kboot_orm::Db&) -> bool {
    return db.driver[..] == "postgres";
}

fn is_network_url(url: const u8[:]) -> bool {
    return starts_with(url, "postgres://") || starts_with(url, "postgresql://");
}

fn display_label(url: const u8[:], out: u8[>..]&) {
    out.clear();
    if is_network_url(url) {
        let scheme_end = find(url, "://");
        let at = rfind(url, "@");
        if scheme_end > 0 && at >= 0 && at + 1 < url.len {
            out.append(url[..scheme_end + 3]);
            out.append("***@");
            out.append(url[at + 1..]);
        } else {
            out.append("PostgreSQL");
        }
    } else {
        out.append(url);
    }
}

fn driver_name(db: const kboot_orm::Db&) -> const u8[:] {
    return if is_pg(db) { "PostgreSQL" } else { "SQLite WAL" };
}

fn open_db(spec: const u8[:], label_out: u8[>..]&) -> kboot_orm::Db, kboot_ddd::DomainError {
    display_label(spec, label_out);
    if !is_network_url(spec) {
        var path = spec;
        if starts_with(path, "sqlite://") { path = path[9..]; }
        else if starts_with(path, "file:") { path = path[5..]; }
        let sl = rfind(path, "/");
        if sl > 0 {
            let _ = make_dir_all(path[..sl]);
        }
    }
    return kboot_orm::db_open_url(spec);
}

fn apply_session_pragmas(db: const kboot_orm::Db&) {
    if !is_pg(db) {
        let _ = kboot_orm::db_exec(db, "PRAGMA busy_timeout = 5000; PRAGMA synchronous = NORMAL;");
    }
}

// Translate canonical DDL (INTEGER PRIMARY KEY AUTOINCREMENT + INTEGER) to PostgreSQL (BIGSERIAL + BIGINT).
fn translate_ddl_for_pg(src: const u8[:], out: u8[>..]&) {
    out.clear();
    let auto_pk = "INTEGER PRIMARY KEY AUTOINCREMENT";
    let int_tok = "INTEGER";
    var i: i64 = 0;
    while i < src.len {
        if i + auto_pk.len <= src.len && src[i..i + auto_pk.len] == auto_pk {
            out.append("BIGSERIAL PRIMARY KEY");
            i += auto_pk.len;
        } else if i + int_tok.len <= src.len && src[i..i + int_tok.len] == int_tok {
            out.append("BIGINT");
            i += int_tok.len;
        } else {
            out.push(src[i]);
            i += 1;
        }
    }
}

fn exec_ddl(db: const kboot_orm::Db&, canonical_ddl: const u8[:]) -> kboot_ddd::DomainError {
    if is_pg(db) {
        var pg_sql: u8[>..] = [];
        translate_ddl_for_pg(canonical_ddl, pg_sql);
        return kboot_orm::db_exec(db, pg_sql[..]);
    }
    return kboot_orm::db_exec(db, canonical_ddl);
}

fn add_column_if_missing(db: const kboot_orm::Db&, table: const u8[:], col: const u8[:],
                         canonical_type: const u8[:], default_sql: const u8[:]) {
    let eff_type = if is_pg(db) && canonical_type == "INTEGER" { "BIGINT" } else { canonical_type };
    let clause = if is_pg(db) { " ADD COLUMN IF NOT EXISTS " } else { " ADD COLUMN " };
    let sql = str("ALTER TABLE ", table, clause, col, " ", eff_type, " NOT NULL DEFAULT ", default_sql);
    let _ = kboot_orm::db_exec(db, sql[..]);
}

// Case-insensitive literal substring match (no LIKE wildcard escaping issues).
fn contains_ci_sql(db: const kboot_orm::Db&, haystack_expr: const u8[:], needle_expr: const u8[:], out: u8[>..]&) {
    let pos_fn = if is_pg(db) { "strpos" } else { "instr" };
    out.append(pos_fn);
    out.append("(lower(");
    out.append(haystack_expr);
    out.append("),lower(");
    out.append(needle_expr);
    out.append("))>0");
}

// Substring match against an already-lowercased SQL expression.
fn contains_lower_sql(db: const kboot_orm::Db&, lower_haystack_expr: const u8[:], needle_expr: const u8[:], out: u8[>..]&) {
    let pos_fn = if is_pg(db) { "strpos" } else { "instr" };
    out.append(pos_fn);
    out.push('(');
    out.append(lower_haystack_expr);
    out.push(',');
    out.append(needle_expr);
    out.append(")>0");
}

// Lowercased displayed message payload for full-text search (extracts JSON content/name safely).
fn msg_searchable_body_sql(db: const kboot_orm::Db&) -> const u8[:] {
    if is_pg(db) {
        return "lower(CASE WHEN pg_input_is_valid(msg_content,'jsonb') THEN COALESCE(msg_content::jsonb->>(CASE WHEN msg_type='kchat:text' THEN 'content' ELSE 'name' END),'') ELSE msg_content END)";
    }
    return "lower(CASE WHEN json_valid(msg_content) THEN json_extract(msg_content,CASE WHEN msg_type='kchat:text' THEN '$.content' ELSE '$.name' END) ELSE msg_content END)";
}

// Correlated subquery returning up to 9 group member face JSON objects for outer `groups g`.
fn group_faces_json_subquery(db: const kboot_orm::Db&) -> const u8[:] {
    if is_pg(db) {
        return "(SELECT COALESCE(json_agg(json_build_object('id',sub.member_id,'name',sub.nickname,'photo',sub.photo)),'[]'::json)::text FROM (SELECT gm.member_id,u.nickname,CASE WHEN u.user_portrait LIKE 'portrait:%' THEN u.user_portrait ELSE '' END AS photo FROM group_members gm JOIN users u ON u.app_key=gm.app_key AND u.user_id=gm.member_id WHERE gm.app_key=g.app_key AND gm.group_id=g.group_id ORDER BY gm.role DESC,gm.created_time,gm.member_id LIMIT 9) AS sub)";
    }
    return "(SELECT json_group_array(json_object('id',member_id,'name',nickname,'photo',photo)) FROM (SELECT gm.member_id,u.nickname,CASE WHEN u.user_portrait LIKE 'portrait:%' THEN u.user_portrait ELSE '' END AS photo FROM group_members gm JOIN users u ON u.app_key=gm.app_key AND u.user_id=gm.member_id WHERE gm.app_key=g.app_key AND gm.group_id=g.group_id ORDER BY gm.role DESC,gm.created_time,gm.member_id LIMIT 9))";
}
