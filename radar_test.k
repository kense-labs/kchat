import std;
import server.domain.radar;

fn main() {
    assert(radar::clamp_limit(-1) == 1);
    assert(radar::clamp_limit(30) == 30);
    assert(radar::clamp_limit(1000) == 100);
    assert(radar::clamp_score(-1) == 0 && radar::clamp_score(101) == 100);
    assert(radar::clamp_weight(0) == 1 && radar::clamp_weight(70) == 70);
    assert(radar::clamp_quota_cap(0) == 1 && radar::clamp_quota_cap(80) == 50);
    assert(radar::clamp_kxtract_budget(-1) == 0 && radar::clamp_kxtract_budget(8) == 8 && radar::clamp_kxtract_budget(99) == 12);
    assert(radar::utf8_prefix_len("中文测试", 5) == 3 && radar::utf8_prefix_len("hello", 10) == 5);
    assert(radar::is_boilerplate_summary("Comments", "Some Title"));
    assert(radar::is_boilerplate_summary("<p><a href=\"https://lobste.rs/s/abc\">Comments</a></p>", "Some Title"));
    assert(!radar::is_boilerplate_summary("Ansible Galaxy is currently offline while maintainers investigate a security incident.", "galaxy.ansible.com down"));
    assert(radar::is_extractable_article_url("https://forum.ansible.com/t/security-breach/123"));
    assert(!radar::is_extractable_article_url("https://example.com/paper.pdf"));
    assert(!radar::is_extractable_article_url("http://127.0.0.1/internal"));
    assert(radar::parse_source_type("hn") == radar::SOURCE_HACKER_NEWS);
    assert(radar::parse_source_type("atom") == radar::SOURCE_ATOM);
    assert(radar::parse_source_type("reddit") == radar::SOURCE_REDDIT);
    assert(radar::parse_source_type("x") == radar::SOURCE_X);
    assert(radar::parse_source_type("github") == radar::SOURCE_GITHUB);

    var url: u8[>..] = [];
    assert(radar::canonical_url(" https://example.com/feed/// ", url));
    assert(url[..] == "https://example.com/feed");
    // Tracking params stripped for cross-source deduplication
    assert(radar::canonical_url("https://example.com/post?utm_source=hn&id=42&fbclid=xyz", url));
    assert(url[..] == "https://example.com/post?id=42");
    assert(!radar::canonical_url("file:///tmp/feed", url));
    assert(!radar::canonical_url("https://example.com/a/../b", url));

    assert(radar::freshness_score(200000000, 200000000) == 40);
    assert(radar::freshness_score(200000000, 200000000 - 86400000) == 32);
    assert(radar::popularity_score(10000) == 30);
    assert(radar::popularity_score(0) == 0);
    assert(radar::score_item(50, 10000000, 10000000, 1000, 0) > radar::score_item(50, 10000000, 10000000 - 8 * 86400000, 0, 0));
    assert(radar::score_horizon_item(70, 10000000, 10000000, 500, 0, "Open source compiler release", "Substantive release notes with benchmarks and architecture details") >
           radar::score_horizon_item(70, 10000000, 10000000, 500, 0, "Who is hiring? (Dec 2026)", ""));
    // Every editorial signal combination keeps the original bounded scoring table.
    assert(radar::clamp_editorial_delta(false, false, false, false) == 0);
    assert(radar::clamp_editorial_delta(true, false, false, false) == 6);
    assert(radar::clamp_editorial_delta(false, true, false, false) == 4);
    assert(radar::clamp_editorial_delta(false, false, true, false) == 2);
    assert(radar::clamp_editorial_delta(true, true, false, false) == 10);
    assert(radar::clamp_editorial_delta(true, false, true, false) == 8);
    assert(radar::clamp_editorial_delta(false, true, true, false) == 6);
    assert(radar::clamp_editorial_delta(true, true, true, false) == 12);
    assert(radar::clamp_editorial_delta(false, false, false, true) == -10);
    assert(radar::clamp_editorial_delta(true, false, false, true) == -4);
    assert(radar::clamp_editorial_delta(false, true, false, true) == -6);
    assert(radar::clamp_editorial_delta(false, false, true, true) == -8);
    assert(radar::clamp_editorial_delta(true, true, false, true) == 0);
    assert(radar::clamp_editorial_delta(true, false, true, true) == -2);
    assert(radar::clamp_editorial_delta(false, true, true, true) == -4);
    assert(radar::clamp_editorial_delta(true, true, true, true) == 2);

    // Editorial profile classification
    assert(radar::classify_profile(radar::SOURCE_HACKER_NEWS, "tech-news", "OpenAI releases new LLM agent", "", "https://openai.com") == "ai-frontier");
    assert(radar::classify_profile(radar::SOURCE_GITHUB, "open-source", "kense-labs/kchat", "Pure K messenger", "https://github.com/kense-labs/kchat") == "open-source");
    assert(radar::classify_profile(radar::SOURCE_RSS, "", "Deep dive into kernel architecture", "", "https://blog.example.com") == "tech-blog");

    var key: u8[>..] = [];
    radar::make_item_key("hn", "https://example.com/a", "A", key);
    assert(key.len == 22 && starts_with(key[..], "radar:"));

    let item = radar::Item { source_id: "hn", source_type: radar::SOURCE_HACKER_NEWS, profile: "tech-news",
        title: "K language release", summary: "Pure K server improvements", score: 80, published_time: 10000000, .. };
    let prefs = radar::Preferences { topics: "k language, security", min_score: 50, max_items: 20, .. };
    assert(radar::topic_matches(item, prefs.topics[..]));
    assert(radar::include_item(item, prefs, 10000000));
    let muted_prefs = radar::Preferences { muted_sources: "hacker_news", ..prefs };
    assert(!radar::include_item(item, muted_prefs, 10000000));
    let hidden = radar::Item { state: radar::ITEM_HIDDEN, ..item };
    assert(!radar::include_item(hidden, prefs, 10000000));

    // Cross-source title deduplication + corroboration boost
    var dup_items: radar::Item[>..] = [
        radar::Item { item_key: "k1", source_id: "hn", title: "Horizon AI News Radar Launches!", score: 80, published_time: 100, .. },
        radar::Item { item_key: "k2", source_id: "lobsters", title: "horizon ai news radar launches", score: 72, published_time: 90, .. },
        radar::Item { item_key: "k3", source_id: "github-trending", title: "Other Project", score: 75, published_time: 100, .. }
    ];
    radar::dedup_items(dup_items);
    assert(dup_items.len == 2 && dup_items[0].item_key[..] == "k1" && dup_items[0].score == 84);

    // Horizon quota balancing: cap single noisy source so diverse sources appear
    var noisy: radar::Item[>..] = [
        radar::Item { item_key: "a1", source_id: "src-a", profile: "tech-news", score: 95, .. },
        radar::Item { item_key: "a2", source_id: "src-a", profile: "tech-news", score: 94, .. },
        radar::Item { item_key: "a3", source_id: "src-a", profile: "tech-news", score: 93, .. },
        radar::Item { item_key: "b1", source_id: "src-b", profile: "open-source", score: 80, .. },
        radar::Item { item_key: "c1", source_id: "src-c", profile: "ai-frontier", score: 78, .. }
    ];
    radar::balance_quotas(noisy, 4, 2, 2);
    assert(noisy.len == 4);
    var has_b = false; var has_c = false;
    for it in noisy {
        if it.source_id[..] == "src-b" { has_b = true; }
        if it.source_id[..] == "src-c" { has_c = true; }
    }
    assert(has_b && has_c);

    var items: radar::Item[>..] = [
        radar::Item { item_key: "b", score: 50, published_time: 20, .. },
        radar::Item { item_key: "a", score: 90, published_time: 10, .. },
        radar::Item { item_key: "c", score: 90, published_time: 10, .. }
    ];
    radar::rank_items(items);
    assert(items[0].item_key[..] == "a" && items[1].item_key[..] == "c" && items[2].item_key[..] == "b");
    print("radar_test: Horizon URL canonicalization, profiles, scoring, dedup, quotas and ranking passed\n");
}
