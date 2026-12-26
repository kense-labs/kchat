// Cache only read models after session checks. Never authorize a request from Redis.
namespace directory_cache;
import std;
import crypto;
import hex;
import kboot_orm;
import server.infrastructure.db_dialect;
import server.infrastructure.chat_repo;
import server.infrastructure.redis_cache;

const TTL_SECONDS: i64 = 120;
const MAX_BODY: i64 = 1048544;

fn cacheable(enabled: bool, ready: bool, scoped: bool, filtered: bool) -> bool
    ensures scope: !result || (enabled && ready && scoped)
    ensures bypass_search: !filtered || !result
    ensures available: !enabled || !ready || !scoped || filtered || result
{
    return enabled && ready && scoped && !filtered;
}

fn valid_size(size: i64) -> bool
    ensures room_for_digest: !result || (size >= 12 && size + 32 <= 1048576)
    ensures accept: size < 12 || size > MAX_BODY || result
{
    return size >= 12 && size <= MAX_BODY;
}

fn open(c: redis_cache::Client&, db: const kboot_orm::Db&) -> bool {
    if !redis_cache::init(c) { return false; }
    if !db_dialect::install_directory_revisions(db) {
        redis_cache::close(c);
        return false;
    }
    return true;
}

// Read the version before loading the page. An intervening commit makes any
// stale in-flight fill unreachable, even if Redis was down during that write.
fn key_for(db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:], kind: const u8[:], key: u8[>..]&) -> bool {
    key.clear();
    let st, e = kboot_orm::db_prepare(db,"SELECT revision FROM directory_revisions WHERE app_key=?");
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let _ = kboot_orm::sqlite_bind_text(st,1,app);
    if kboot_orm::sqlite_step(st) != kboot_orm::SQLITE_ROW { return false; }
    var version: u8[>..] = [];
    chat_repo::col_str(st,0,version);
    if version.len != 32 && version.len != 36 { return false; }
    let scope = str(app.len,":",app,actor.len,":",actor,version[..]);
    let hash = crypto::sha256(scope[..]);
    format(key,"directory:v1:",kind,":");
    hex::encode(key,hash[..]);
    return true;
}

fn matches(key: const u8[:], item: const u8[:]) -> bool {
    if item.len < 32 || !valid_size(item.len - 32) { return false; }
    var sha = crypto::sha256_init();
    crypto::sha256_update(sha,key);
    crypto::sha256_update(sha,item[32..]);
    let hash = crypto::sha256_final(sha);
    return hash[..] == item[..32];
}

fn load(c: redis_cache::Client&, db: const kboot_orm::Db&, app: const u8[:], actor: const u8[:],
        kind: const u8[:], keyword: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if app.len == 0 || actor.len == 0 { return false; }
    let known = kind == "groups" || kind == "applications" || kind == "friends" || kind == "requests";
    if !known { return false; }
    var key: u8[>..] = [];
    var cached: u8[>..] = [];
    if cacheable(c.enabled,redis_cache::now_ms() >= c.retry_at_ms,app.len > 0 && actor.len > 0,keyword.len > 0) &&
       key_for(db,app,actor,kind,key) && redis_cache::get(c,key[..],cached) && matches(key[..],cached[..]) {
        out.append(cached[32..]);
        return true;
    }
    let ok = if kind == "groups" { chat_repo::list_my_groups_json(db,app,actor,keyword,out) }
        else if kind == "applications" { chat_repo::applications_json(db,app,out) }
        else { chat_repo::contact_list(db,app,actor,kind == "requests",out) };
    if !ok { out.clear(); return false; }
    if key.len > 0 && c.retry_at_ms == 0 && valid_size(out.len) {
        var sha = crypto::sha256_init();
        crypto::sha256_update(sha,key[..]);
        crypto::sha256_update(sha,out[..]);
        let hash = crypto::sha256_final(sha);
        cached.clear();
        cached.append(hash[..]);
        cached.append(out[..]);
        let _ = redis_cache::set(c,key[..],cached[..],TTL_SECONDS);
    }
    return true;
}
