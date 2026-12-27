import std;
import server.domain.radar;

fn main() {
    assert(radar::clamp_limit(-1) == 1);
    assert(radar::clamp_limit(30) == 30);
    assert(radar::clamp_limit(1000) == 100);
    assert(radar::clamp_score(-1) == 0 && radar::clamp_score(101) == 100);
    assert(radar::clamp_weight(0) == 1 && radar::clamp_weight(70) == 70);
    assert(radar::parse_source_type("hn") == radar::SOURCE_HACKER_NEWS);
    assert(radar::parse_source_type("atom") == radar::SOURCE_ATOM);

    var url: u8[>..] = [];
    assert(radar::canonical_url(" https://example.com/feed/// ", url));
    assert(url[..] == "https://example.com/feed");
    assert(!radar::canonical_url("file:///tmp/feed", url));
    assert(!radar::canonical_url("https://example.com/a/../b", url));

    assert(radar::freshness_score(200000000, 200000000) == 40);
    assert(radar::freshness_score(200000000, 200000000 - 86400000) == 32);
    assert(radar::popularity_score(10000) == 30);
    assert(radar::popularity_score(0) == 0);
    assert(radar::score_item(50, 10000000, 10000000, 1000, 0) > radar::score_item(50, 10000000, 10000000 - 8 * 86400000, 0, 0));

    var key: u8[>..] = [];
    radar::make_item_key("hn", "https://example.com/a", "A", key);
    assert(key.len == 22 && starts_with(key[..], "radar:"));

    let item = radar::Item { title: "K language release", summary: "Pure K server improvements", score: 80, published_time: 10000000, .. };
    let prefs = radar::Preferences { topics: "k language\nsecurity", min_score: 50, max_items: 20, .. };
    assert(radar::topic_matches(item, prefs.topics[..]));
    assert(radar::include_item(item, prefs, 10000000));
    let hidden = radar::Item { state: radar::ITEM_HIDDEN, ..item };
    assert(!radar::include_item(hidden, prefs, 10000000));

    var items: radar::Item[>..] = [
        radar::Item { item_key: "b", score: 50, published_time: 20, .. },
        radar::Item { item_key: "a", score: 90, published_time: 10, .. },
        radar::Item { item_key: "c", score: 90, published_time: 10, .. }
    ];
    radar::rank_items(items);
    assert(items[0].item_key[..] == "a" && items[1].item_key[..] == "c" && items[2].item_key[..] == "b");
    print("radar_test: source validation, scoring, topic matching, dedup keys and ranking passed\n");
}
