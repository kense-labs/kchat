import std;
import os;
import kboot_orm;
import server.domain.radar;
import server.infrastructure.db_dialect;
import server.infrastructure.schema;
import server.infrastructure.radar_repo;
import server.application.radar_service;

fn main() {
    var base: u8[>..] = [];
    assert(os::create_temp_dir("kchat-radar-", base));
    defer { let _ = os::remove_dir_all(base[..]); }
    let path = str(base[..], "/radar.db");
    var label: u8[>..] = [];
    let db, err = db_dialect::open_db(path[..], label);
    assert(err.is_ok());
    defer kboot_orm::db_close(db);
    assert(schema::migrate_all(db).is_ok());

    let source = radar::Source { source_id: "fixture", source_type: radar::SOURCE_RSS, name: "Fixture", url: "https://example.com/feed", enabled: true, weight: 70, .. };
    assert(radar_repo::upsert_source(db, "fixture-app", source, 1000000));
    var sources: radar::Source[>..] = [];
    assert(radar_repo::list_sources(db, "fixture-app", sources) && sources.len == 1);

    let item = radar::Item { item_key: "radar:fixture-item", source_id: "fixture", source_type: radar::SOURCE_RSS,
        title: "KChat Radar", summary: "Pure K feed", url: "https://example.com/item", author: "kense", published_time: 1000000, score: 88, .. };
    assert(radar_repo::upsert_item(db, "fixture-app", item, 1000000));
    var feed: u8[>..] = [];
    assert(radar_service::feed_json(db, "fixture-app", "user-1", 10, 1000000, feed));
    assert(find(feed[..], "KChat Radar") >= 0 && find(feed[..], "\"count\":1") >= 0);
    assert(radar_service::save_preferences(db, "fixture-app", "user-1", "security", 90, 10, "en", 1000000));
    assert(radar_service::feed_json(db, "fixture-app", "user-1", 10, 1000000, feed));
    assert(find(feed[..], "\"count\":0") >= 0);
    assert(radar_service::mark_read(db, "fixture-app", "user-1", "radar:fixture-item", 1000001));
    // A preference filter must not mask a broken read receipt.
    assert(radar_service::feed_json(db, "fixture-app", "user-2", 10, 1000001, feed));
    assert(find(feed[..], "KChat Radar") >= 0);
    assert(radar_service::mark_read(db, "fixture-app", "user-2", "radar:fixture-item", 1000002));
    assert(radar_service::mark_read(db, "fixture-app", "user-2", "radar:fixture-item", 1000003));
    assert(radar_service::feed_json(db, "fixture-app", "user-2", 10, 1000004, feed));
    assert(find(feed[..], "\"count\":0") >= 0 && find(feed[..], "KChat Radar") < 0);
    assert(radar_service::feed_json(db, "fixture-app", "user-3", 10, 1000004, feed));
    assert(find(feed[..], "KChat Radar") >= 0);
    print("radar_service_test: migration, repository, feed ranking, preferences and read state passed\n");
}
