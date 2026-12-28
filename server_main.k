// KChat Self-Contained Pure-K IM Backend Entrypoint (KBoot + DDD).
// Subcommands:
//   kchat-server init    [--db ./data/kchat.db]
//   kchat-server connect [--port 9003] [--db ./data/kchat.db] [--gateway-port 9000]
//   kchat-server api     [--port 9001] [--db ./data/kchat.db] [--ws-internal http://127.0.0.1:9003]
//   kchat-server nav     [--port 9002] [--db ./data/kchat.db] [--gateway-port 9000]
//   kchat-server admin   [--port 9004] [--db ./data/kchat.db] [--api-url http://127.0.0.1:9001] [--ws-port 9003]

import std;
import os;
import channel;
import kboot_ddd;
import kboot_orm;
import server.application.radar_service;
import server.infrastructure.db_dialect;
import server.infrastructure.schema;
import server.infrastructure.ws_hub;
import server.infrastructure.directory_cache;
import server.infrastructure.kfs_store;
import server.interfaces.reactor;
import server.interfaces.nav_gateway;
import server.interfaces.api_gateway;
import server.interfaces.admin_gateway;
import server.interfaces.connect_gateway;
import server.interfaces.plugin_broker;

struct RadarWorkerCfg {
    db_spec: u8[..512] = "",
}

// Background Horizon Radar ingestion thread for `kchat-api`.
// Opens its own DB connection so periodic upstream fetching never blocks
// the HTTP reactor or shares a connection handle across threads.
thread_fn radar_sync_worker(cfg_ch: channel::Channel<RadarWorkerCfg>, stop_ch: channel::Channel<i32>) {
    let cfg, ok = channel::recv_blocking<RadarWorkerCfg>(cfg_ch);
    if !ok || cfg.db_spec.len == 0 { return; }
    var wlabel: u8[>..] = [];
    var wdb, werr = db_dialect::open_db(cfg.db_spec[..], wlabel);
    if kboot_ddd::is_err(werr) { return; }
    defer kboot_orm::db_close(wdb);
    db_dialect::apply_session_pragmas(wdb);

    var ticks: i32 = 58; // trigger initial sync ~2s after startup
    loop {
        if channel::is_closed<i32>(stop_ch) || is_cancelled() { break; }
        let _, got = channel::try_recv<i32>(stop_ch);
        if got > 0 { break; }
        ticks += 1;
        if ticks >= 60 {
            ticks = 0;
            let n = radar_service::sync_all_apps(wdb, kboot_ddd::now_ms(), false);
            if n > 0 {
                write_stdout(str("[kchat-api] Horizon Radar background synced ", n, " item(s)\n"));
            }
        }
        sleep_ms(1000);
    }
}

fn parse_port_from_url(url: const u8[:], def: i32) -> i32 {
    let last_colon = rfind(url, ":");
    if last_colon < 0 || last_colon + 1 >= url.len { return def; }
    var tail = url[last_colon + 1..];
    let slash = find(tail, "/");
    if slash >= 0 { tail = tail[..slash]; }
    let v, ok = parse_int(tail);
    return if ok && v > 0 && v <= 65535 { v as! i32 } else { def };
}

fn main() {
    var cmd: u8[>..] = [];
    if arg_count() > 1 { arg(1, cmd); } else { cmd.append("connect"); }

    var port: i32 = 0;
    var ws_port: i32 = 9003;
    var gateway_port: i32 = 9000;
    var api_port: i32 = 9001;
    var host: u8[>..] = []; host.append("127.0.0.1");
    var db_path: u8[>..] = []; db_path.append("./data/kchat.db");
    var db_explicit = false;

    var ai: i64 = 2;
    var a: u8[>..] = [];
    var v: u8[>..] = [];
    while ai < arg_count() {
        a.clear();
        arg(ai, a);
        if (a[..] == "--port" || a[..] == "-p") && ai + 1 < arg_count() {
            ai += 1; v.clear(); arg(ai, v);
            let pv, ok = parse_int(v[..]);
            if ok && pv > 0 { port = pv as! i32; }
        } else if a[..] == "--host" && ai + 1 < arg_count() {
            ai += 1; host.clear(); arg(ai, host);
        } else if a[..] == "--db" && ai + 1 < arg_count() {
            ai += 1; db_path.clear(); arg(ai, db_path);
            db_explicit = true;
        } else if a[..] == "--gateway-port" && ai + 1 < arg_count() {
            ai += 1; v.clear(); arg(ai, v);
            let pv, ok = parse_int(v[..]);
            if ok && pv > 0 { gateway_port = pv as! i32; }
        } else if a[..] == "--ws-port" && ai + 1 < arg_count() {
            ai += 1; v.clear(); arg(ai, v);
            let pv, ok = parse_int(v[..]);
            if ok && pv > 0 { ws_port = pv as! i32; }
        } else if a[..] == "--ws-internal" && ai + 1 < arg_count() {
            ai += 1; v.clear(); arg(ai, v);
            ws_port = parse_port_from_url(v[..], 9003);
        } else if a[..] == "--api-url" && ai + 1 < arg_count() {
            ai += 1; v.clear(); arg(ai, v);
            api_port = parse_port_from_url(v[..], 9001);
        }
        ai += 1;
    }

    if !db_explicit {
        var env_db: u8[>..] = [];
        if env("KCHAT_DATABASE_URL", env_db) && env_db.len > 0 {
            db_path.clear();
            db_path.append(env_db[..]);
        }
    }

    var db_label: u8[>..] = [];
    var db, eopen = db_dialect::open_db(db_path[..], db_label);
    if kboot_ddd::is_err(eopen) {
        write_stderr(str("fatal: failed opening db ", db_label[..], ": ", eopen.message[..], "\n"));
        exit(1);
    }
    defer kboot_orm::db_close(db);

    let emig = schema::migrate_all(db);
    if kboot_ddd::is_err(emig) {
        write_stderr(str("fatal: schema migration failed: ", emig.message[..], "\n"));
        exit(1);
    }

    if cmd[..] == "reset-admin" {
        var password: u8[>..] = [];
        if !env("KCHAT_ADMIN_INITIAL_PASSWORD", password) || !schema::provision_admin(db, password[..], true) {
            write_stderr("admin reset failed: check database and KCHAT_ADMIN_INITIAL_PASSWORD\n");
            exit(1);
        }
        return;
    }

    if cmd[..] == "init" {
        write_stdout(str("[kchat-server] initialized ", db_dialect::driver_name(db), " database at ", db_label[..], "\n"));
        return;
    }

    if cmd[..] == "connect" {
        if port <= 0 { port = 9003; }
        let storage_ready = kfs_store::init();
        if storage_ready && kfs_store::using_kfs() { write_stdout("[kchat-connect] KFS object storage configured\n"); }
        else if storage_ready { write_stdout("[kchat-connect] local object storage explicitly configured\n"); }
        else { write_stderr("[kchat-connect] KFS object storage is not configured; uploads will fail closed\n"); }
        var hub = ws_hub::KChatWsHub { .. };
        defer ws_hub::close_all(hub);
        var cache_host: u8[>..] = [];
        if env("KCHAT_REDIS_HOST",cache_host) && cache_host.len > 0 {
            if directory_cache::open(hub.cache,db) {
                write_stdout("[kchat-connect] Redis directory cache configured\n");
            } else { write_stderr("[kchat-connect] Redis cache unavailable, using database\n"); }
        }
        write_stdout(str("[kchat-connect] listening on http://", host[..], ":", port,
                         " (ws=/kchat/ws, api=/kchat/v1/*, files=/kchat/files/*)\n"));
        let rc = reactor::serve(host[..], port, 5) { is_tick, req, resp, now =>
            if is_tick {
                ws_hub::poll_all(hub, db, now);
            } else {
                connect_gateway::dispatch(hub, db, gateway_port, req, resp);
            }
        };
        exit(rc);
    }

    if cmd[..] == "api" {
        if port <= 0 { port = 9001; }
        if api_gateway::init_activity_cache() {
            write_stdout("[kchat-api] Redis activity cache configured\n");
        }
        defer api_gateway::close_activity_cache();

        var autosync_env: u8[>..] = [];
        let run_radar_bg = !(env("KCHAT_RADAR_AUTOSYNC", autosync_env) && autosync_env[..] == "0");
        var radar_cfg_ch = channel::open<RadarWorkerCfg>(1);
        var radar_stop_ch = channel::open<i32>(1);
        var radar_tid: i64 = 0;
        if run_radar_bg && db_path.len <= 512 {
            var rcfg = RadarWorkerCfg { .. };
            rcfg.db_spec.append(db_path[..]);
            let _ = channel::try_send<RadarWorkerCfg>(radar_cfg_ch, rcfg);
            radar_tid = thread_spawn(radar_sync_worker, radar_cfg_ch, radar_stop_ch);
            write_stdout("[kchat-api] Horizon Radar background sync worker started (10m cadence)\n");
        }
        defer {
            channel::close<RadarWorkerCfg>(radar_cfg_ch);
            channel::close<i32>(radar_stop_ch);
            if radar_tid != 0 { thread_wait(radar_tid); }
            channel::release<RadarWorkerCfg>(radar_cfg_ch);
            channel::release<i32>(radar_stop_ch);
        };

        write_stdout(str("[kchat-api] listening on http://", host[..], ":", port,
                         " (/kchat/api/*, ws_push_port=", ws_port, ")\n"));
        let rc = reactor::serve(host[..], port, 0) { is_tick, req, resp, now =>
            if !is_tick {
                api_gateway::dispatch(db, ws_port, req, resp);
            }
        };
        exit(rc);
    }

    if cmd[..] == "nav" {
        if port <= 0 { port = 9002; }
        write_stdout(str("[kchat-nav] listening on http://", host[..], ":", port,
                         " (/kchat/nav/*, gateway_port=", gateway_port, ")\n"));
        let rc = reactor::serve(host[..], port, 0) { is_tick, req, resp, now =>
            if !is_tick {
                nav_gateway::dispatch(db, gateway_port, req, resp);
            }
        };
        exit(rc);
    }

    if cmd[..] == "admin" {
        if port <= 0 { port = 9004; }
        write_stdout(str("[kchat-admin] listening on http://", host[..], ":", port,
                         " (/admin/api/*)\n"));
        let rc = reactor::serve(host[..], port, 0) { is_tick, req, resp, now =>
            if !is_tick {
                admin_gateway::dispatch(db, api_port, ws_port, req, resp);
            }
        };
        exit(rc);
    }

    if cmd[..] == "broker" {
        if port <= 0 { port = 9005; }
        var stats = plugin_broker::BrokerStats { .. };
        write_stdout(str("[kchat-plugin-broker] listening on http://", host[..], ":", port,
                         " (outbox poll=100ms, ws_push_port=", ws_port, ")\n"));
        let rc = reactor::serve(host[..], port, 100) { is_tick, req, resp, now =>
            if is_tick {
                plugin_broker::poll_outbox(db, ws_port, now, stats);
            } else {
                plugin_broker::dispatch(stats, req, resp);
            }
        };
        exit(rc);
    }

    write_stderr(str("unknown subcommand: ", cmd[..], " (expected: init | connect | api | nav | admin | broker)\n"));
    exit(2);
}
