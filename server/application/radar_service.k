// KChat Radar application layer. Coordinates domain policy, source fetching and
// repositories while keeping HTTP and database details out of the use cases.
namespace radar_service;

import std;
import kboot_ddd;
import kboot_orm;
import server.domain.json_codec;
import server.domain.radar;
import server.infrastructure.radar_fetcher;
import server.infrastructure.radar_repo;

const SYNC_INTERVAL_MS: i64 = 5 * 60 * 1000;

fn source_json(source: const radar::Source&, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "source_id", source.source_id[..], false);
    json_codec::jb_str(out, "source_type", radar::source_type_name(source.source_type), true);
    json_codec::jb_str(out, "name", source.name[..], true);
    json_codec::jb_str(out, "url", source.url[..], true);
    json_codec::jb_bool(out, "enabled", source.enabled, true);
    json_codec::jb_i64(out, "weight", source.weight, true);
    json_codec::jb_i64(out, "last_fetched_time", source.last_fetched_time, true);
    out.push('}');
}

fn item_json(item: const radar::Item&, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "item_key", item.item_key[..], false);
    json_codec::jb_str(out, "source_id", item.source_id[..], true);
    json_codec::jb_str(out, "source_type", radar::source_type_name(item.source_type), true);
    json_codec::jb_str(out, "title", item.title[..], true);
    json_codec::jb_str(out, "summary", item.summary[..], true);
    json_codec::jb_str(out, "url", item.url[..], true);
    json_codec::jb_str(out, "author", item.author[..], true);
    json_codec::jb_i64(out, "published_time", item.published_time, true);
    json_codec::jb_i64(out, "score", item.score, true);
    out.push('}');
}

fn preferences_json(prefs: const radar::Preferences&, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "user_id", prefs.user_id[..], false);
    json_codec::jb_str(out, "topics", prefs.topics[..], true);
    json_codec::jb_i64(out, "min_score", prefs.min_score, true);
    json_codec::jb_i64(out, "max_items", prefs.max_items, true);
    json_codec::jb_str(out, "language", prefs.language[..], true);
    out.push('}');
}

fn list_sources_json(db: const kboot_orm::Db&, app_key: const u8[:], out: u8[>..]&) -> bool {
    var sources: radar::Source[>..] = [];
    if !radar_repo::list_sources(db, app_key, sources) { return false; }
    if sources.len == 0 {
        radar_repo::ensure_default_sources(db, app_key, kboot_ddd::now_ms());
        if !radar_repo::list_sources(db, app_key, sources) { return false; }
    }
    out.clear(); out.append("{\"items\":[");
    var first = true;
    for source in sources {
        if !first { out.push(','); } first = false;
        source_json(source, out);
    }
    out.append("]}"); return true;
}

fn upsert_source(db: const kboot_orm::Db&, app_key: const u8[:], source_id: const u8[:], source_type: const u8[:],
                name: const u8[:], url: const u8[:], enabled: bool, weight: i64, now_ms: i64) -> bool {
    var canon: u8[>..] = [];
    if source_id.len == 0 || source_id.len > 64 || !radar::canonical_url(url, canon) { return false; }
    var source = radar::Source { .. };
    source.source_id.append(source_id); source.source_type = radar::parse_source_type(source_type);
    source.name.append(if name.len > 0 { name } else { source_id }); source.url.append(canon[..]); source.enabled = enabled; source.weight = radar::clamp_weight(weight);
    return radar_repo::upsert_source(db, app_key, source, now_ms);
}

fn sync(db: const kboot_orm::Db&, app_key: const u8[:], now_ms: i64, force: bool,
        out_count: i64&, err: u8[>..]&) -> bool {
    out_count = 0; err.clear();
    var sources: radar::Source[>..] = [];
    if !radar_repo::list_sources(db, app_key, sources) { err.append("radar source query failed"); return false; }
    if sources.len == 0 {
        radar_repo::ensure_default_sources(db, app_key, now_ms);
        if !radar_repo::list_sources(db, app_key, sources) { err.append("radar source bootstrap failed"); return false; }
    }
    var attempted = false;
    var succeeded = false;
    for source in sources {
        if !source.enabled { continue; }
        if !force && source.last_fetched_time > 0 && now_ms - source.last_fetched_time < SYNC_INTERVAL_MS { continue; }
        attempted = true;
        var items: radar::Item[>..] = [];
        var ferr: u8[>..] = [];
        if radar_fetcher::fetch(source, now_ms, items, ferr) {
            succeeded = true;
            for item in items {
                if radar_repo::upsert_item(db, app_key, item, now_ms) { out_count += 1; }
            }
            let _ = radar_repo::mark_fetched(db, app_key, source.source_id[..], now_ms);
        } else if err.len == 0 && ferr.len > 0 {
            err.append(source.source_id[..]); err.append(": "); err.append(ferr[..]);
        }
    }
    if !attempted { return true; }
    if !succeeded { return false; }
    return true;
}

fn feed_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], limit: i64,
             now_ms: i64, out: u8[>..]&) -> bool {
    var prefs = radar::Preferences { user_id: user_id, .. };
    let _ = radar_repo::load_preferences(db, app_key, user_id, prefs);
    var items: radar::Item[>..] = [];
    // Scan the bounded feed window before applying per-user topics and score,
    // otherwise a few unrelated high-ranked entries could hide a matching one.
    if !radar_repo::list_items(db, app_key, user_id, 100, items) { return false; }
    var selected: radar::Item[>..] = [];
    for item in items { if radar::include_item(item, prefs, now_ms) { selected.push(item); } }
    radar::rank_items(selected);
    let take = radar::clamp_limit(if limit > 0 { limit } else { prefs.max_items });
    out.clear(); out.append("{\"items\":[");
    var first = true; var n: i32 = 0;
    for item in selected {
        if n >= take { break; }
        if !first { out.push(','); } first = false; item_json(item, out); n += 1;
    }
    out.append("],\"count\":"); format(out, n); out.append("}");
    return true;
}

fn get_preferences_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    var prefs = radar::Preferences { user_id: user_id, .. };
    let _ = radar_repo::load_preferences(db, app_key, user_id, prefs);
    out.clear(); preferences_json(prefs, out); return true;
}

fn save_preferences(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], topics: const u8[:], min_score: i64,
                    max_items: i64, language: const u8[:], now_ms: i64) -> bool {
    if user_id.len == 0 || user_id.len > 128 || topics.len > 512 || language.len > 16 { return false; }
    let prefs = radar::Preferences { user_id: user_id, topics: topics, min_score: radar::clamp_score(min_score), max_items: radar::clamp_limit(max_items), language: language, .. };
    return radar_repo::save_preferences(db, app_key, prefs, now_ms);
}

fn mark_read(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], item_key: const u8[:], now_ms: i64) -> bool {
    return radar_repo::mark_read(db, app_key, user_id, item_key, now_ms);
}
