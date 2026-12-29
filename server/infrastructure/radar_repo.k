// KChat Horizon Radar persistence adapter. SQL is isolated here so the application
// layer only sees domain values and bounded collections.
namespace radar_repo;

import std;
import kboot_ddd;
import kboot_orm;
import server.domain.radar;

fn col_str(stmt: u64, col: i32, out: u8[>..]&) {
    out.clear();
    let _ = kboot_orm::sqlite_col_text(stmt, col, out);
}

fn insert_default_source(db: const kboot_orm::Db&, app_key: const u8[:], source_id: const u8[:], source_type: i32,
                         name: const u8[:], url: const u8[:], profile: const u8[:], weight: i32, now_ms: i64) {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO radar_sources(app_key, source_id, source_type, name, url, profile, enabled, weight, last_fetched_time, created_time, updated_time) VALUES(?, ?, ?, ?, ?, ?, 1, ?, 0, ?, ?) ON CONFLICT(app_key, source_id) DO NOTHING");
    if e.is_ok() {
        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
        let _ = kboot_orm::sqlite_bind_text(st, 2, source_id);
        let _ = kboot_orm::sqlite_bind_int(st, 3, source_type);
        let _ = kboot_orm::sqlite_bind_text(st, 4, name);
        let _ = kboot_orm::sqlite_bind_text(st, 5, url);
        let _ = kboot_orm::sqlite_bind_text(st, 6, profile);
        let _ = kboot_orm::sqlite_bind_int(st, 7, radar::clamp_weight(weight));
        let _ = kboot_orm::sqlite_bind_int(st, 8, now_ms);
        let _ = kboot_orm::sqlite_bind_int(st, 9, now_ms);
        let _ = kboot_orm::sqlite_step(st);
        kboot_orm::sqlite_finalize(st);
    }
}

// Seed curated high-signal Horizon sources covering Open Source, Tech News,
// Engineering Deep Dives, and AI Frontier.
fn ensure_default_sources(db: const kboot_orm::Db&, app_key: const u8[:], now_ms: i64) {
    insert_default_source(db, app_key, "github-trending", radar::SOURCE_GITHUB, "GitHub Trending",
        "https://github.com/trending?since=daily", "open-source", 74, now_ms);
    insert_default_source(db, app_key, "hacker-news", radar::SOURCE_HACKER_NEWS, "Hacker News",
        "https://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage=30", "tech-news", 72, now_ms);
    insert_default_source(db, app_key, "lobsters", radar::SOURCE_RSS, "Lobste.rs",
        "https://lobste.rs/rss", "tech-blog", 66, now_ms);
    insert_default_source(db, app_key, "huggingface-blog", radar::SOURCE_ATOM, "Hugging Face",
        "https://huggingface.co/blog/feed.xml", "ai-frontier", 68, now_ms);
    insert_default_source(db, app_key, "kchat-releases", radar::SOURCE_ATOM, "KChat Releases",
        "https://github.com/kense-labs/kchat/releases.atom", "open-source", 56, now_ms);
}

fn list_active_app_keys(db: const kboot_orm::Db&, out: u8[..64][>..]&) -> bool {
    out.clear();
    let st, e = kboot_orm::db_prepare(db, "SELECT app_key FROM apps WHERE app_key != '' ORDER BY app_key LIMIT 32");
    if !e.is_ok() { return false; }
    var ak: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        col_str(st, 0, ak);
        if ak.len > 0 && ak.len <= 64 {
            var fixed: u8[..64] = "";
            fixed.append(ak[..]);
            out.push(fixed);
        }
    }
    kboot_orm::sqlite_finalize(st);
    return true;
}

fn list_sources(db: const kboot_orm::Db&, app_key: const u8[:], out: radar::Source[>..]&) -> bool {
    out.clear();
    let st, e = kboot_orm::db_prepare(db,
        "SELECT source_id, source_type, name, url, profile, enabled, weight, last_fetched_time FROM radar_sources WHERE app_key = ? ORDER BY weight DESC, source_id ASC LIMIT 64");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    var src: u8[>..] = []; var name: u8[>..] = []; var url: u8[>..] = []; var prof: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        col_str(st, 0, src); col_str(st, 2, name); col_str(st, 3, url); col_str(st, 4, prof);
        out.push(radar::Source {
            source_id: src[..],
            source_type: kboot_orm::sqlite_col_int(st, 1) as! i32,
            name: name[..],
            url: url[..],
            profile: if prof.len > 0 { prof[..] } else { "tech-news" },
            enabled: kboot_orm::sqlite_col_int(st, 5) != 0,
            weight: kboot_orm::sqlite_col_int(st, 6) as! i32,
            last_fetched_time: kboot_orm::sqlite_col_int(st, 7),
            ..
        });
    }
    kboot_orm::sqlite_finalize(st);
    return true;
}

fn upsert_source(db: const kboot_orm::Db&, app_key: const u8[:], source: const radar::Source&, now_ms: i64) -> bool {
    if app_key.len == 0 || source.source_id.len == 0 || source.source_id.len > 64 || !radar::valid_http_url(source.url[..]) { return false; }
    let prof = radar::normalize_profile(source.profile[..]);
    let eff_prof = if prof.len > 0 { prof } else { "tech-news" };
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO radar_sources(app_key, source_id, source_type, name, url, profile, enabled, weight, last_fetched_time, created_time, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?) ON CONFLICT(app_key, source_id) DO UPDATE SET source_type = excluded.source_type, name = excluded.name, url = excluded.url, profile = excluded.profile, enabled = excluded.enabled, weight = excluded.weight, updated_time = excluded.updated_time");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, source.source_id[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 3, radar::clamp_source_type(source.source_type));
    let _ = kboot_orm::sqlite_bind_text(st, 4, source.name[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 5, source.url[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 6, eff_prof);
    let _ = kboot_orm::sqlite_bind_int(st, 7, if source.enabled { 1 } else { 0 });
    let _ = kboot_orm::sqlite_bind_int(st, 8, radar::clamp_weight(source.weight));
    let _ = kboot_orm::sqlite_bind_int(st, 9, now_ms);
    let _ = kboot_orm::sqlite_bind_int(st, 10, now_ms);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st);
    return ok;
}

fn mark_fetched(db: const kboot_orm::Db&, app_key: const u8[:], source_id: const u8[:], now_ms: i64) -> bool {
    let st, e = kboot_orm::db_prepare(db, "UPDATE radar_sources SET last_fetched_time = ?, updated_time = ? WHERE app_key = ? AND source_id = ?");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_int(st, 1, now_ms); let _ = kboot_orm::sqlite_bind_int(st, 2, now_ms);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key); let _ = kboot_orm::sqlite_bind_text(st, 4, source_id);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st);
    return ok;
}

fn latest_sync_ms(db: const kboot_orm::Db&, app_key: const u8[:]) -> i64 {
    let st, e = kboot_orm::db_prepare(db, "SELECT COALESCE(MAX(last_fetched_time), 0) FROM radar_sources WHERE app_key = ?");
    if !e.is_ok() { return 0; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    var v: i64 = 0;
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        v = kboot_orm::sqlite_col_int(st, 0);
    }
    kboot_orm::sqlite_finalize(st);
    return v;
}

fn find_item_summary(db: const kboot_orm::Db&, app_key: const u8[:], item_key: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if app_key.len == 0 || item_key.len == 0 { return false; }
    let st, e = kboot_orm::db_prepare(db, "SELECT summary FROM radar_items WHERE app_key = ? AND item_key = ? LIMIT 1");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, item_key);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW;
    if ok { col_str(st, 0, out); }
    kboot_orm::sqlite_finalize(st);
    return ok;
}

fn upsert_item(db: const kboot_orm::Db&, app_key: const u8[:], item: const radar::Item&, now_ms: i64) -> bool {
    if app_key.len == 0 || item.item_key.len == 0 || item.title.len == 0 { return false; }
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO radar_items(app_key, item_key, source_id, source_type, source_name, profile, title, summary, url, author, lang, metric_primary, metric_delta, rank, published_time, score, state, created_time, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, item_key) DO UPDATE SET source_name = excluded.source_name, profile = excluded.profile, title = excluded.title, summary = CASE WHEN excluded.summary <> '' THEN excluded.summary WHEN radar_items.summary LIKE '%<%' OR radar_items.summary LIKE '%&lt;%' OR lower(trim(radar_items.summary)) = 'comments' THEN '' ELSE radar_items.summary END, url = excluded.url, author = excluded.author, lang = excluded.lang, metric_primary = excluded.metric_primary, metric_delta = excluded.metric_delta, rank = excluded.rank, published_time = excluded.published_time, score = excluded.score, state = excluded.state, updated_time = excluded.updated_time");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, item.item_key[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 3, item.source_id[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 4, radar::clamp_source_type(item.source_type));
    let _ = kboot_orm::sqlite_bind_text(st, 5, item.source_name[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 6, if item.profile.len > 0 { item.profile[..] } else { "tech-news" });
    let _ = kboot_orm::sqlite_bind_text(st, 7, item.title[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 8, item.summary[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 9, item.url[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 10, item.author[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 11, item.lang[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 12, item.metric_primary[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 13, item.metric_delta[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 14, item.rank);
    let _ = kboot_orm::sqlite_bind_int(st, 15, item.published_time);
    let _ = kboot_orm::sqlite_bind_int(st, 16, radar::clamp_score(item.score));
    let _ = kboot_orm::sqlite_bind_int(st, 17, item.state);
    let _ = kboot_orm::sqlite_bind_int(st, 18, now_ms);
    let _ = kboot_orm::sqlite_bind_int(st, 19, now_ms);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st);
    return ok;
}

fn load_preferences(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], out: radar::Preferences&) -> bool {
    out = radar::Preferences { user_id: user_id, .. };
    let st, e = kboot_orm::db_prepare(db, "SELECT topics, profiles, muted_sources, min_score, max_items, language FROM radar_preferences WHERE app_key = ? AND user_id = ?");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    if kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        var topics: u8[>..] = []; var profiles: u8[>..] = []; var muted: u8[>..] = []; var lang: u8[>..] = [];
        col_str(st, 0, topics); col_str(st, 1, profiles); col_str(st, 2, muted); col_str(st, 5, lang);
        out.topics.clear(); out.topics.append(topics[..]);
        out.profiles.clear(); out.profiles.append(profiles[..]);
        out.muted_sources.clear(); out.muted_sources.append(muted[..]);
        out.min_score = radar::clamp_score(kboot_orm::sqlite_col_int(st, 3));
        out.max_items = radar::clamp_limit(kboot_orm::sqlite_col_int(st, 4));
        out.language.clear(); out.language.append(lang[..]);
        kboot_orm::sqlite_finalize(st); return true;
    }
    kboot_orm::sqlite_finalize(st); return false;
}

fn save_preferences(db: const kboot_orm::Db&, app_key: const u8[:], prefs: const radar::Preferences&, now_ms: i64) -> bool {
    let st, e = kboot_orm::db_prepare(db,
        "INSERT INTO radar_preferences(app_key, user_id, topics, profiles, muted_sources, min_score, max_items, language, updated_time) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(app_key, user_id) DO UPDATE SET topics = excluded.topics, profiles = excluded.profiles, muted_sources = excluded.muted_sources, min_score = excluded.min_score, max_items = excluded.max_items, language = excluded.language, updated_time = excluded.updated_time");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key);
    let _ = kboot_orm::sqlite_bind_text(st, 2, prefs.user_id[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 3, prefs.topics[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 4, prefs.profiles[..]);
    let _ = kboot_orm::sqlite_bind_text(st, 5, prefs.muted_sources[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 6, radar::clamp_score(prefs.min_score));
    let _ = kboot_orm::sqlite_bind_int(st, 7, radar::clamp_limit(prefs.max_items));
    let _ = kboot_orm::sqlite_bind_text(st, 8, prefs.language[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 9, now_ms);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st); return ok;
}

fn mark_read(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], item_key: const u8[:], now_ms: i64) -> bool {
    if user_id.len == 0 || item_key.len == 0 { return false; }
    let st, e = kboot_orm::db_prepare(db, "INSERT INTO radar_reads(app_key, user_id, item_key, read_time) VALUES(?, ?, ?, ?) ON CONFLICT(app_key, user_id, item_key) DO UPDATE SET read_time = excluded.read_time");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, item_key); let _ = kboot_orm::sqlite_bind_int(st, 4, now_ms);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st); return ok;
}

fn set_bookmark(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], item_key: const u8[:],
                bookmarked: bool, now_ms: i64) -> bool {
    if user_id.len == 0 || item_key.len == 0 { return false; }
    if bookmarked {
        let st, e = kboot_orm::db_prepare(db, "INSERT INTO radar_bookmarks(app_key, user_id, item_key, created_time) VALUES(?, ?, ?, ?) ON CONFLICT(app_key, user_id, item_key) DO UPDATE SET created_time = excluded.created_time");
        if !e.is_ok() { return false; }
        let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
        let _ = kboot_orm::sqlite_bind_text(st, 3, item_key); let _ = kboot_orm::sqlite_bind_int(st, 4, now_ms);
        let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
        kboot_orm::sqlite_finalize(st); return ok;
    }
    let st, e = kboot_orm::db_prepare(db, "DELETE FROM radar_bookmarks WHERE app_key = ? AND user_id = ? AND item_key = ?");
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, app_key); let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, item_key);
    let ok = kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
    kboot_orm::sqlite_finalize(st); return ok;
}

fn list_items(db: const kboot_orm::Db&, app_key: const u8[:], user_id: const u8[:], limit: i32,
              out: radar::Item[>..]&, include_read: bool = false, bookmarked_only: bool = false) -> bool {
    out.clear();
    let take = radar::clamp_limit(limit);
    let sql = if bookmarked_only {
        "SELECT i.item_key, i.source_id, i.source_type, i.source_name, i.profile, i.title, i.summary, i.url, i.author, i.lang, i.metric_primary, i.metric_delta, i.rank, i.published_time, i.score, i.state, CASE WHEN r.item_key IS NULL THEN 0 ELSE 1 END, 1 FROM radar_items i INNER JOIN radar_bookmarks b ON b.app_key = i.app_key AND b.user_id = ? AND b.item_key = i.item_key LEFT JOIN radar_reads r ON r.app_key = i.app_key AND r.user_id = ? AND r.item_key = i.item_key WHERE i.app_key = ? AND i.state = 0 ORDER BY b.created_time DESC, i.score DESC LIMIT ?"
    } else if include_read {
        "SELECT i.item_key, i.source_id, i.source_type, i.source_name, i.profile, i.title, i.summary, i.url, i.author, i.lang, i.metric_primary, i.metric_delta, i.rank, i.published_time, i.score, i.state, CASE WHEN r.item_key IS NULL THEN 0 ELSE 1 END, CASE WHEN b.item_key IS NULL THEN 0 ELSE 1 END FROM radar_items i LEFT JOIN radar_reads r ON r.app_key = i.app_key AND r.user_id = ? AND r.item_key = i.item_key LEFT JOIN radar_bookmarks b ON b.app_key = i.app_key AND b.user_id = ? AND b.item_key = i.item_key WHERE i.app_key = ? AND i.state = 0 ORDER BY i.score DESC, i.published_time DESC, i.item_key ASC LIMIT ?"
    } else {
        "SELECT i.item_key, i.source_id, i.source_type, i.source_name, i.profile, i.title, i.summary, i.url, i.author, i.lang, i.metric_primary, i.metric_delta, i.rank, i.published_time, i.score, i.state, 0, CASE WHEN b.item_key IS NULL THEN 0 ELSE 1 END FROM radar_items i LEFT JOIN radar_reads r ON r.app_key = i.app_key AND r.user_id = ? AND r.item_key = i.item_key LEFT JOIN radar_bookmarks b ON b.app_key = i.app_key AND b.user_id = ? AND b.item_key = i.item_key WHERE i.app_key = ? AND i.state = 0 AND r.item_key IS NULL ORDER BY i.score DESC, i.published_time DESC, i.item_key ASC LIMIT ?"
    };
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return false; }
    let _ = kboot_orm::sqlite_bind_text(st, 1, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 2, user_id);
    let _ = kboot_orm::sqlite_bind_text(st, 3, app_key);
    let _ = kboot_orm::sqlite_bind_int(st, 4, take);
    var key: u8[>..] = []; var src: u8[>..] = []; var sname: u8[>..] = []; var prof: u8[>..] = [];
    var title: u8[>..] = []; var summary: u8[>..] = []; var url: u8[>..] = []; var author: u8[>..] = [];
    var lang: u8[>..] = []; var mp: u8[>..] = []; var md: u8[>..] = [];
    while kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_ROW {
        col_str(st, 0, key); col_str(st, 1, src); col_str(st, 3, sname); col_str(st, 4, prof);
        col_str(st, 5, title); col_str(st, 6, summary); col_str(st, 7, url); col_str(st, 8, author);
        col_str(st, 9, lang); col_str(st, 10, mp); col_str(st, 11, md);
        out.push(radar::Item {
            item_key: key[..],
            source_id: src[..],
            source_type: kboot_orm::sqlite_col_int(st, 2) as! i32,
            source_name: sname[..],
            profile: if prof.len > 0 { prof[..] } else { "tech-news" },
            title: title[..],
            summary: summary[..],
            url: url[..],
            author: author[..],
            lang: lang[..],
            metric_primary: mp[..],
            metric_delta: md[..],
            rank: kboot_orm::sqlite_col_int(st, 12) as! i32,
            published_time: kboot_orm::sqlite_col_int(st, 13),
            score: kboot_orm::sqlite_col_int(st, 14) as! i32,
            state: kboot_orm::sqlite_col_int(st, 15) as! i32,
            is_read: kboot_orm::sqlite_col_int(st, 16) != 0,
            is_bookmarked: kboot_orm::sqlite_col_int(st, 17) != 0,
            ..
        });
    }
    kboot_orm::sqlite_finalize(st); return true;
}
