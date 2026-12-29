// KChat Horizon Radar application layer. Coordinates domain policy, source fetching,
// deduplication, quota balancing, daily briefing stats, and repositories while
// keeping HTTP and database details out of the use cases.
namespace radar_service;

import std;
import kboot_ddd;
import kboot_orm;
import server.domain.json_codec;
import server.domain.radar;
import server.infrastructure.radar_fetcher;
import server.infrastructure.radar_repo;

const SYNC_INTERVAL_MS: i64 = 10 * 60 * 1000;

fn source_json(source: const radar::Source&, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "source_id", source.source_id[..], false);
    json_codec::jb_str(out, "source_type", radar::source_type_name(source.source_type), true);
    json_codec::jb_str(out, "name", source.name[..], true);
    json_codec::jb_str(out, "url", source.url[..], true);
    json_codec::jb_str(out, "profile", source.profile[..], true);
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
    json_codec::jb_str(out, "source_name", item.source_name[..], true);
    json_codec::jb_str(out, "profile", item.profile[..], true);
    json_codec::jb_str(out, "title", item.title[..], true);
    json_codec::jb_str(out, "summary", item.summary[..], true);
    json_codec::jb_str(out, "url", item.url[..], true);
    json_codec::jb_str(out, "author", item.author[..], true);
    json_codec::jb_str(out, "lang", item.lang[..], true);
    json_codec::jb_str(out, "metric_primary", item.metric_primary[..], true);
    json_codec::jb_str(out, "metric_delta", item.metric_delta[..], true);
    json_codec::jb_i64(out, "rank", item.rank, true);
    json_codec::jb_i64(out, "published_time", item.published_time, true);
    json_codec::jb_i64(out, "score", item.score, true);
    json_codec::jb_bool(out, "is_read", item.is_read, true);
    json_codec::jb_bool(out, "is_bookmarked", item.is_bookmarked, true);
    out.push('}');
}

fn preferences_json(prefs: const radar::Preferences&, out: u8[>..]&) {
    out.push('{');
    json_codec::jb_str(out, "user_id", prefs.user_id[..], false);
    json_codec::jb_str(out, "topics", prefs.topics[..], true);
    json_codec::jb_str(out, "profiles", prefs.profiles[..], true);
    json_codec::jb_str(out, "muted_sources", prefs.muted_sources[..], true);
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
                 name: const u8[:], url: const u8[:], enabled: bool, weight: i64, now_ms: i64,
                 profile: const u8[:] = "tech-news") -> bool {
    var canon: u8[>..] = [];
    if source_id.len == 0 || source_id.len > 64 || !radar::canonical_url(url, canon) { return false; }
    var source = radar::Source { .. };
    source.source_id.append(source_id);
    source.source_type = radar::parse_source_type(source_type);
    source.name.append(if name.len > 0 { name } else { source_id });
    source.url.append(canon[..]);
    let np = radar::normalize_profile(profile);
    source.profile.clear();
    source.profile.append(if np.len > 0 { np } else if source.source_type == radar::SOURCE_GITHUB { "open-source" } else { "tech-news" });
    source.enabled = enabled;
    source.weight = radar::clamp_weight(weight);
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
        if radar_fetcher::fetch(source, now_ms, items, ferr, false) {
            succeeded = true;
            // Reuse already-enriched clean summaries from DB so steady-state syncs skip redundant kxtract HTTP fetches.
            var cached_sum: u8[>..] = [];
            for i in items.len {
                if radar::is_boilerplate_summary(items[i].summary[..], items[i].title[..]) &&
                   radar_repo::find_item_summary(db, app_key, items[i].item_key[..], cached_sum) &&
                   cached_sum.len > 0 && find(cached_sum[..], "<") < 0 && find(cached_sum[..], "&lt;") < 0 &&
                   !radar::is_boilerplate_summary(cached_sum[..], items[i].title[..]) {
                    items[i].summary.clear();
                    let cn = radar::utf8_prefix_len(cached_sum[..], 1024);
                    if cn > 0 { items[i].summary.append(cached_sum[..cn]); }
                }
            }
            if source.source_type != radar::SOURCE_GITHUB {
                radar_fetcher::enrich_items_with_kxtract(source, now_ms, items, radar_fetcher::MAX_KXTRACT_ENRICH_PER_SOURCE);
            }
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

fn sync_all_apps(db: const kboot_orm::Db&, now_ms: i64, force: bool) -> i64 {
    var apps: u8[..64][>..] = [];
    if !radar_repo::list_active_app_keys(db, apps) || apps.len == 0 {
        var def_ak: u8[..64] = "";
        def_ak.append("100001");
        apps.push(def_ak);
    }
    var total: i64 = 0;
    for ak in apps {
        var synced: i64 = 0;
        var err: u8[>..] = [];
        if sync(db, ak[..], now_ms, force, synced, err) {
            total += synced;
        }
    }
    return total;
}

fn feed_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], limit: i64,
             now_ms: i64, out: u8[>..]&, include_read: bool = false, bookmarked_only: bool = false,
             profile_filter: const u8[:] = "", source_filter: const u8[:] = "") -> bool {
    var prefs = radar::Preferences { user_id: user_id, .. };
    let _ = radar_repo::load_preferences(db, app_key, user_id, prefs);
    var items: radar::Item[>..] = [];
    // Scan the bounded feed window before applying per-user topics, profile and score
    // filters, deduplication, and Horizon quota balancing.
    if !radar_repo::list_items(db, app_key, user_id, 100, items, include_read, bookmarked_only) { return false; }
    let norm_pf = radar::normalize_profile(profile_filter);
    var selected: radar::Item[>..] = [];
    for item in items {
        if !bookmarked_only && !radar::include_item(item, prefs, now_ms) { continue; }
        if norm_pf.len > 0 && item.profile[..] != norm_pf { continue; }
        if source_filter.len > 0 &&
           item.source_id[..] != source_filter &&
           radar::source_type_name(item.source_type) != source_filter { continue; }
        selected.push(item);
    }
    radar::dedup_items(selected);
    let take = radar::clamp_limit(if limit > 0 { limit } else { prefs.max_items });
    let per_src_cap: i32 = if source_filter.len > 0 || bookmarked_only { 50 } else if take >= 24 { 10 } else { 8 };
    let per_prof_cap: i32 = if norm_pf.len > 0 || bookmarked_only { 50 } else if take >= 24 { 14 } else { 10 };
    radar::balance_quotas(selected, take, per_src_cap, per_prof_cap);

    var unread_count: i64 = 0;
    var bookmarked_count: i64 = 0;
    var score_sum: i64 = 0;
    var c_os: i64 = 0; var c_ai: i64 = 0; var c_tn: i64 = 0; var c_tb: i64 = 0;
    var top_title: u8[>..] = [];
    for item in selected {
        if !item.is_read { unread_count += 1; }
        if item.is_bookmarked { bookmarked_count += 1; }
        score_sum += item.score;
        if top_title.len == 0 { top_title.append(item.title[..]); }
        if item.profile[..] == "open-source" { c_os += 1; }
        else if item.profile[..] == "ai-frontier" { c_ai += 1; }
        else if item.profile[..] == "tech-blog" { c_tb += 1; }
        else { c_tn += 1; }
    }
    let avg_score: i64 = if selected.len > 0 { score_sum / selected.len } else { 0 };
    let last_sync = radar_repo::latest_sync_ms(db, app_key);

    out.clear(); out.append("{\"items\":[");
    var first = true; var n: i32 = 0;
    for item in selected {
        if n >= take { break; }
        if !first { out.push(','); } first = false; item_json(item, out); n += 1;
    }
    out.append("],\"count\":"); format(out, n);
    out.append(",\"unread_count\":"); format(out, unread_count);
    out.append(",\"bookmarked_count\":"); format(out, bookmarked_count);
    out.append(",\"avg_score\":"); format(out, avg_score);
    out.append(",\"last_sync_ms\":"); format(out, last_sync);
    out.append(",\"briefing\":{");
    json_codec::jb_str(out, "top_title", top_title[..], false);
    json_codec::jb_i64(out, "open_source", c_os, true);
    json_codec::jb_i64(out, "ai_frontier", c_ai, true);
    json_codec::jb_i64(out, "tech_news", c_tn, true);
    json_codec::jb_i64(out, "tech_blog", c_tb, true);
    out.append("}}");
    return true;
}

fn get_preferences_json(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: u8[>..]&) -> bool {
    var prefs = radar::Preferences { user_id: user_id, .. };
    let _ = radar_repo::load_preferences(db, app_key, user_id, prefs);
    out.clear(); preferences_json(prefs, out); return true;
}

fn save_preferences(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], topics: const u8[:], min_score: i64,
                    max_items: i64, language: const u8[:], now_ms: i64,
                    profiles: const u8[:] = "", muted_sources: const u8[:] = "") -> bool {
    if user_id.len == 0 || user_id.len > 128 || topics.len > 512 || profiles.len > 256 || muted_sources.len > 256 || language.len > 16 { return false; }
    let prefs = radar::Preferences {
        user_id: user_id,
        topics: topics,
        profiles: profiles,
        muted_sources: muted_sources,
        min_score: radar::clamp_score(min_score),
        max_items: radar::clamp_limit(max_items),
        language: language,
        ..
    };
    return radar_repo::save_preferences(db, app_key, prefs, now_ms);
}

fn mark_read(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], item_key: const u8[:], now_ms: i64) -> bool {
    return radar_repo::mark_read(db, app_key, user_id, item_key, now_ms);
}

fn set_bookmark(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], item_key: const u8[:],
                bookmarked: bool, now_ms: i64) -> bool {
    return radar_repo::set_bookmark(db, app_key, user_id, item_key, bookmarked, now_ms);
}
