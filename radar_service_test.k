import std;
import os;
import kboot_orm;
import server.domain.radar;
import server.infrastructure.db_dialect;
import server.infrastructure.schema;
import server.infrastructure.radar_fetcher;
import server.infrastructure.radar_repo;
import server.application.radar_service;

fn main() {
    // 1. Multi-source fetcher parser verification (GitHub Trending HTML, RSS CDATA + RFC822, HN JSON, Reddit JSON)
    let now: i64 = 1798470000000;
    var parsed: radar::Item[>..] = [];
    var ferr: u8[>..] = [];

    let gh_src = radar::Source { source_id: "github-trending", source_type: radar::SOURCE_GITHUB, name: "GitHub Trending", profile: "open-source", weight: 74, .. };
    let gh_html = "<article class=\"Box-row\"><h2><a href=\"/Thysrael/Horizon\">Thysrael / Horizon</a></h2><p class=\"col-9\">Personal AI news radar with daily briefings.</p><span itemprop=\"programmingLanguage\">Python</span><a href=\"/Thysrael/Horizon/stargazers\">19,735</a><span>1,276 stars today</span></article>";
    assert(radar_fetcher::parse_github_trending(gh_src, gh_html, now, parsed, ferr));
    assert(parsed.len == 1 && parsed[0].title[..] == "Thysrael/Horizon" && parsed[0].lang[..] == "Python" && parsed[0].metric_primary[..] == "19,735" && parsed[0].metric_delta[..] == "1,276" && parsed[0].score >= 80);

    let rss_src = radar::Source { source_id: "lobsters", source_type: radar::SOURCE_RSS, name: "Lobste.rs", profile: "tech-blog", weight: 66, .. };
    let rss_xml = "<rss><channel><item><title><![CDATA[Pure K Compiler Benchmarks]]></title><link>https://lobste.rs/s/abc?utm_source=rss</link><description><![CDATA[Deep dive into native verification &amp; performance.]]></description><pubDate>Mon, 28 Dec 2026 12:00:00 GMT</pubDate><dc:creator>kense</dc:creator></item></channel></rss>";
    assert(radar_fetcher::parse_feed(rss_src, rss_xml, now, parsed, ferr));
    assert(parsed.len == 1 && parsed[0].title[..] == "Pure K Compiler Benchmarks" && parsed[0].url[..] == "https://lobste.rs/s/abc" && parsed[0].published_time > 1700000000000 && parsed[0].profile[..] == "tech-blog");

    let hn_src = radar::Source { source_id: "hacker-news", source_type: radar::SOURCE_HACKER_NEWS, name: "Hacker News", profile: "tech-news", weight: 72, .. };
    let hn_json = "{\"hits\":[{\"title\":\"OpenAI releases new LLM benchmark\",\"url\":\"https://openai.com/blog/llm\",\"author\":\"pg\",\"points\":420,\"num_comments\":185,\"created_at\":\"2026-12-28T11:00:00Z\",\"objectID\":\"999\"}]}";
    assert(radar_fetcher::parse_hacker_news(hn_src, hn_json, now, parsed, ferr));
    assert(parsed.len == 1 && parsed[0].profile[..] == "ai-frontier" && parsed[0].metric_primary[..] == "420" && parsed[0].metric_delta[..] == "185");

    let rd_src = radar::Source { source_id: "r-ml", source_type: radar::SOURCE_REDDIT, name: "r/MachineLearning", profile: "ai-frontier", weight: 65, .. };
    let rd_json = "{\"data\":{\"children\":[{\"data\":{\"title\":\"New diffusion paper\",\"url\":\"https://arxiv.org/abs/2612.0001\",\"author\":\"researcher\",\"ups\":320,\"num_comments\":64,\"created_utc\":1798460000,\"selftext\":\"Detailed open weights analysis.\"}}]}}";
    assert(radar_fetcher::parse_reddit_json(rd_src, rd_json, now, parsed, ferr));
    assert(parsed.len == 1 && parsed[0].source_type == radar::SOURCE_REDDIT && parsed[0].metric_primary[..] == "320");

    // 2. Database migration, default sources, preferences, read receipts, bookmarks, and briefing JSON
    var base: u8[>..] = [];
    assert(os::create_temp_dir("kchat-radar-", base));
    defer { let _ = os::remove_dir_all(base[..]); }
    let path = str(base[..], "/radar.db");
    var label: u8[>..] = [];
    let db, err = db_dialect::open_db(path[..], label);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());

    var default_srcs_json: u8[>..] = [];
    assert(radar_service::list_sources_json(db, "default-app", default_srcs_json));
    assert(find(default_srcs_json[..], "github-trending") >= 0 && find(default_srcs_json[..], "hacker-news") >= 0 && find(default_srcs_json[..], "lobsters") >= 0 && find(default_srcs_json[..], "huggingface-blog") >= 0);

    let source = radar::Source { source_id: "fixture", source_type: radar::SOURCE_RSS, name: "Fixture", url: "https://example.com/feed", profile: "tech-blog", enabled: true, weight: 70, .. };
    assert(radar_repo::upsert_source(db, "fixture-app", source, 1000000));
    var sources: radar::Source[>..] = [];
    assert(radar_repo::list_sources(db, "fixture-app", sources) && sources.len == 1 && sources[0].profile[..] == "tech-blog");

    let item = radar::Item { item_key: "radar:fixture-item", source_id: "fixture", source_type: radar::SOURCE_RSS,
        source_name: "Fixture", profile: "tech-blog",
        title: "KChat Radar", summary: "Pure K feed", url: "https://example.com/item", author: "kense", published_time: 1000000, score: 88, .. };
    assert(radar_repo::upsert_item(db, "fixture-app", item, 1000000));
    var feed: u8[>..] = [];
    assert(radar_service::feed_json(db, "fixture-app", "user-1", 10, 1000000, feed));
    assert(find(feed[..], "KChat Radar") >= 0 && find(feed[..], "\"count\":1") >= 0 && find(feed[..], "\"unread_count\":1") >= 0 && find(feed[..], "\"briefing\":") >= 0);

    // Bookmark persistence & bookmarked_only query
    assert(radar_service::set_bookmark(db, "fixture-app", "user-1", "radar:fixture-item", true, 1000001));
    assert(radar_service::feed_json(db, "fixture-app", "user-1", 10, 1000001, feed, true, true));
    assert(find(feed[..], "\"is_bookmarked\":true") >= 0 && find(feed[..], "\"bookmarked_count\":1") >= 0);
    assert(radar_service::set_bookmark(db, "fixture-app", "user-1", "radar:fixture-item", false, 1000002));
    assert(radar_service::feed_json(db, "fixture-app", "user-1", 10, 1000002, feed, true, true));
    assert(find(feed[..], "\"count\":0") >= 0);

    // Preferences filter
    assert(radar_service::save_preferences(db, "fixture-app", "user-1", "security", 90, 10, "en", 1000000));
    assert(radar_service::feed_json(db, "fixture-app", "user-1", 10, 1000000, feed));
    assert(find(feed[..], "\"count\":0") >= 0);
    assert(radar_service::mark_read(db, "fixture-app", "user-1", "radar:fixture-item", 1000001));

    // A preference filter must not mask a broken read receipt, and include_read=true surfaces read items marked is_read=true.
    assert(radar_service::feed_json(db, "fixture-app", "user-2", 10, 1000001, feed));
    assert(find(feed[..], "KChat Radar") >= 0);
    assert(radar_service::mark_read(db, "fixture-app", "user-2", "radar:fixture-item", 1000002));
    assert(radar_service::mark_read(db, "fixture-app", "user-2", "radar:fixture-item", 1000003));
    assert(radar_service::feed_json(db, "fixture-app", "user-2", 10, 1000004, feed));
    assert(find(feed[..], "\"count\":0") >= 0 && find(feed[..], "KChat Radar") < 0);
    assert(radar_service::feed_json(db, "fixture-app", "user-2", 10, 1000004, feed, true));
    assert(find(feed[..], "\"count\":1") >= 0 && find(feed[..], "\"is_read\":true") >= 0 && find(feed[..], "\"unread_count\":0") >= 0);
    assert(radar_service::feed_json(db, "fixture-app", "user-3", 10, 1000004, feed));
    assert(find(feed[..], "KChat Radar") >= 0);
    print("radar_service_test: Horizon parsers, default sources, briefing, bookmarks, preferences and read state passed\n");
}
