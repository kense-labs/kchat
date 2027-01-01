// KChat Server Infrastructure Layer: Database-Agnostic Schema & Workspace Bootstrap.

namespace schema;

import std;
import os;
import kboot_ddd;
import kboot_orm;
import server.domain.types;
import server.domain.token;
import server.infrastructure.id_gen;
import server.infrastructure.db_dialect;

fn exec_ddl(db: const kboot_orm::Db&, sql: const u8[:]) -> kboot_ddd::DomainError {
    return db_dialect::exec_ddl(db, sql);
}

fn migrate_all(db: const kboot_orm::Db&) -> kboot_ddd::DomainError {
    var ddl: u8[>..] = [];
    ddl.append("CREATE TABLE IF NOT EXISTS accounts (id INTEGER PRIMARY KEY AUTOINCREMENT, account TEXT UNIQUE NOT NULL, password TEXT NOT NULL, state INTEGER NOT NULL DEFAULT 0, role_type INTEGER NOT NULL DEFAULT 0, parent_account TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS apps (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT UNIQUE NOT NULL, app_name TEXT NOT NULL DEFAULT '', app_secret TEXT NOT NULL, app_secure_key TEXT NOT NULL, app_type INTEGER NOT NULL DEFAULT 0, app_status INTEGER NOT NULL DEFAULT 0, alias TEXT NOT NULL DEFAULT '', ws_url TEXT NOT NULL DEFAULT '127.0.0.1:9000', api_url TEXT NOT NULL DEFAULT 'http://127.0.0.1:9000', app_url TEXT NOT NULL DEFAULT 'http://127.0.0.1:9000', max_user_count INTEGER NOT NULL DEFAULT 100000, created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS admission_policies (app_key TEXT PRIMARY KEY, login_enabled INTEGER NOT NULL CHECK(login_enabled IN (0,1)), registration_mode INTEGER NOT NULL CHECK(registration_mode IN (0,1,2)), updated_by TEXT NOT NULL, updated_time INTEGER NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS registration_requests (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, source TEXT NOT NULL, subject TEXT NOT NULL, state INTEGER NOT NULL CHECK(state IN (1,2,3)), created_time INTEGER NOT NULL, reviewed_by TEXT NOT NULL DEFAULT '', reviewed_time INTEGER NOT NULL DEFAULT 0, UNIQUE(app_key,source,subject));");
    ddl.append("CREATE TABLE IF NOT EXISTS app_configs (app_key TEXT NOT NULL, conf_key TEXT NOT NULL, conf_value TEXT NOT NULL DEFAULT '', updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, conf_key));");
    ddl.append("CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, user_id TEXT NOT NULL, nickname TEXT NOT NULL DEFAULT '', user_portrait TEXT NOT NULL DEFAULT '', user_type INTEGER NOT NULL DEFAULT 0, phone TEXT NOT NULL DEFAULT '', email TEXT NOT NULL DEFAULT '', login_account TEXT NOT NULL DEFAULT '', login_pass TEXT NOT NULL DEFAULT '', status INTEGER NOT NULL DEFAULT 0, ext_fields TEXT NOT NULL DEFAULT '{}', settings TEXT NOT NULL DEFAULT '{}', created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL, UNIQUE(app_key, user_id));");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_users_app_acc ON users(app_key, login_account);");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_users_app_phone ON users(app_key, phone);");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_users_app_email ON users(app_key, email);");
    ddl.append("CREATE TABLE IF NOT EXISTS ban_users (app_key TEXT NOT NULL, user_id TEXT NOT NULL, end_time INTEGER NOT NULL DEFAULT 0, scope_key TEXT NOT NULL DEFAULT 'default', scope_value TEXT NOT NULL DEFAULT '', ext TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, scope_key));");
    ddl.append("CREATE TABLE IF NOT EXISTS block_users (app_key TEXT NOT NULL, user_id TEXT NOT NULL, block_user_id TEXT NOT NULL, created_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, block_user_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS user_tags (app_key TEXT NOT NULL, user_id TEXT NOT NULL, tag TEXT NOT NULL, created_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, tag));");
    ddl.append("CREATE TABLE IF NOT EXISTS bind_devices (app_key TEXT NOT NULL, user_id TEXT NOT NULL, device_id TEXT NOT NULL, created_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, device_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS friends (app_key TEXT NOT NULL, user_id TEXT NOT NULL, friend_id TEXT NOT NULL, display_name TEXT NOT NULL DEFAULT '', order_tag TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, friend_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS friend_applications (app_key TEXT NOT NULL, sponsor_id TEXT NOT NULL, recipient_id TEXT NOT NULL, status INTEGER NOT NULL DEFAULT 0, apply_time INTEGER NOT NULL, PRIMARY KEY (app_key, sponsor_id, recipient_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS groups (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, group_id TEXT NOT NULL, group_name TEXT NOT NULL DEFAULT '', group_portrait TEXT NOT NULL DEFAULT '', owner_id TEXT NOT NULL DEFAULT '', is_mute INTEGER NOT NULL DEFAULT 0, announcement TEXT NOT NULL DEFAULT '', ext_fields TEXT NOT NULL DEFAULT '{}', settings TEXT NOT NULL DEFAULT '{}', created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL, UNIQUE(app_key, group_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS group_members (app_key TEXT NOT NULL, group_id TEXT NOT NULL, member_id TEXT NOT NULL, role INTEGER NOT NULL DEFAULT 0, is_mute INTEGER NOT NULL DEFAULT 0, is_allow INTEGER NOT NULL DEFAULT 0, display_name TEXT NOT NULL DEFAULT '', ext_fields TEXT NOT NULL DEFAULT '{}', created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, group_id, member_id));");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_grp_members_user ON group_members(app_key, member_id);");
    ddl.append("CREATE TABLE IF NOT EXISTS conversations (app_key TEXT NOT NULL, user_id TEXT NOT NULL, target_id TEXT NOT NULL, channel_type INTEGER NOT NULL, sub_channel TEXT NOT NULL DEFAULT '', sort_time INTEGER NOT NULL DEFAULT 0, latest_msg_id TEXT NOT NULL DEFAULT '', latest_msg_seq INTEGER NOT NULL DEFAULT 0, latest_read_index INTEGER NOT NULL DEFAULT 0, latest_unread_index INTEGER NOT NULL DEFAULT 0, unread_count INTEGER NOT NULL DEFAULT 0, is_top INTEGER NOT NULL DEFAULT 0, top_updated_time INTEGER NOT NULL DEFAULT 0, undisturb_type INTEGER NOT NULL DEFAULT 0, unread_tag INTEGER NOT NULL DEFAULT 0, is_delete INTEGER NOT NULL DEFAULT 0, tags_json TEXT NOT NULL DEFAULT '[]', updated_time INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (app_key, user_id, target_id, channel_type, sub_channel));");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_conv_user_sort ON conversations(app_key, user_id, sort_time DESC);");
    ddl.append("CREATE TABLE IF NOT EXISTS user_conver_tags (app_key TEXT NOT NULL, user_id TEXT NOT NULL, tag TEXT NOT NULL, tag_name TEXT NOT NULL DEFAULT '', tag_type INTEGER NOT NULL DEFAULT 0, tag_order INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (app_key, user_id, tag));");
    ddl.append("CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, conver_id TEXT NOT NULL, channel_type INTEGER NOT NULL, sub_channel TEXT NOT NULL DEFAULT '', msg_id TEXT NOT NULL, msg_seq INTEGER NOT NULL, sender_id TEXT NOT NULL, target_id TEXT NOT NULL, msg_type TEXT NOT NULL, msg_content TEXT NOT NULL, msg_time INTEGER NOT NULL, flags INTEGER NOT NULL DEFAULT 0, client_uid TEXT NOT NULL DEFAULT '', is_recall INTEGER NOT NULL DEFAULT 0, is_delete INTEGER NOT NULL DEFAULT 0, is_read INTEGER NOT NULL DEFAULT 0, read_count INTEGER NOT NULL DEFAULT 0, member_count INTEGER NOT NULL DEFAULT 0, exts_json TEXT NOT NULL DEFAULT '[]', UNIQUE(app_key, msg_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS history_clears (app_key TEXT NOT NULL, user_id TEXT NOT NULL, conver_id TEXT NOT NULL, channel_type INTEGER NOT NULL, through_seq INTEGER NOT NULL, PRIMARY KEY(app_key,user_id,conver_id,channel_type));");
    ddl.append("CREATE TABLE IF NOT EXISTS hidden_messages (app_key TEXT NOT NULL, user_id TEXT NOT NULL, msg_id TEXT NOT NULL, PRIMARY KEY(app_key,user_id,msg_id));");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_msgs_conv_seq ON messages(app_key, conver_id, channel_type, msg_seq DESC);");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_msgs_conv_time ON messages(app_key, conver_id, channel_type, msg_time DESC);");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_msgs_app_time ON messages(app_key, msg_time DESC);");
    ddl.append("CREATE TABLE IF NOT EXISTS msg_exts (app_key TEXT NOT NULL, msg_id TEXT NOT NULL, ext_key TEXT NOT NULL, ext_val TEXT NOT NULL, user_id TEXT NOT NULL, updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, msg_id, ext_key, user_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS favorite_msgs (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, user_id TEXT NOT NULL, msg_id TEXT NOT NULL, created_time INTEGER NOT NULL, UNIQUE(app_key, user_id, msg_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS top_msgs (app_key TEXT NOT NULL, conver_id TEXT NOT NULL, channel_type INTEGER NOT NULL, msg_id TEXT NOT NULL, operator_id TEXT NOT NULL, created_time INTEGER NOT NULL, PRIMARY KEY (app_key, conver_id, channel_type));");
    ddl.append("CREATE TABLE IF NOT EXISTS sensitive_words (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, word TEXT NOT NULL, word_type INTEGER NOT NULL DEFAULT 1, created_time INTEGER NOT NULL, UNIQUE(app_key, word));");
    ddl.append("CREATE TABLE IF NOT EXISTS user_msg_reads (app_key TEXT NOT NULL, msg_id TEXT NOT NULL, user_id TEXT NOT NULL, read_time INTEGER NOT NULL, PRIMARY KEY (app_key, msg_id, user_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS feedbacks (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, user_id TEXT NOT NULL, content TEXT NOT NULL, created_time INTEGER NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS auth_qr_tickets (ticket_id TEXT PRIMARY KEY, app_key TEXT NOT NULL, status INTEGER NOT NULL DEFAULT 0, poll_secret_hash TEXT NOT NULL, device_name TEXT NOT NULL DEFAULT '', platform TEXT NOT NULL DEFAULT 'desktop', server_origin TEXT NOT NULL, scanned_by_user_id TEXT NOT NULL DEFAULT '', auth_method TEXT NOT NULL DEFAULT 'session', authorizer_user_id TEXT NOT NULL DEFAULT '', authorizer_sid TEXT NOT NULL DEFAULT '', authorized_time INTEGER NOT NULL DEFAULT 0, expires_time INTEGER NOT NULL, created_time INTEGER NOT NULL, consumed_time INTEGER NOT NULL DEFAULT 0);");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_auth_qr_tickets_exp ON auth_qr_tickets(expires_time);");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_auth_qr_tickets_user ON auth_qr_tickets(app_key, authorizer_user_id, created_time);");
    ddl.append("CREATE TABLE IF NOT EXISTS wallet_address_claims (app_key TEXT NOT NULL, address TEXT NOT NULL, PRIMARY KEY(app_key,address));");
    ddl.append("CREATE TABLE IF NOT EXISTS wallet_identities (app_key TEXT NOT NULL, address TEXT NOT NULL, user_id TEXT NOT NULL, is_linked INTEGER NOT NULL CHECK(is_linked IN (0,1)), created_time INTEGER NOT NULL, PRIMARY KEY(app_key,address), UNIQUE(app_key,user_id,is_linked));");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_users_wallet ON users(app_key,lower(login_account));");
    ddl.append("CREATE TABLE IF NOT EXISTS wallet_challenges (challenge_id TEXT PRIMARY KEY, app_key TEXT NOT NULL, nonce TEXT NOT NULL, message TEXT NOT NULL, poll_secret TEXT NOT NULL DEFAULT '', status INTEGER NOT NULL DEFAULT 0, wallet_address TEXT NOT NULL DEFAULT '', user_id TEXT NOT NULL DEFAULT '', auth_token TEXT NOT NULL DEFAULT '', expires_time INTEGER NOT NULL, created_time INTEGER NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS conver_tag_rels (app_key TEXT NOT NULL, user_id TEXT NOT NULL, tag TEXT NOT NULL, target_id TEXT NOT NULL, channel_type INTEGER NOT NULL, sub_channel TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, tag, target_id, channel_type, sub_channel));");
    ddl.append("CREATE TABLE IF NOT EXISTS merged_msgs (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, parent_msg_id TEXT NOT NULL, msg_id TEXT NOT NULL, msg_time INTEGER NOT NULL, sender_id TEXT NOT NULL, target_id TEXT NOT NULL, channel_type INTEGER NOT NULL, msg_type TEXT NOT NULL, msg_content TEXT NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS user_status_subs (app_key TEXT NOT NULL, subscriber_id TEXT NOT NULL, target_id TEXT NOT NULL, updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, subscriber_id, target_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS global_mute_members (app_key TEXT NOT NULL, scope TEXT NOT NULL, user_id TEXT NOT NULL, created_time INTEGER NOT NULL, PRIMARY KEY (app_key, scope, user_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS push_tokens (app_key TEXT NOT NULL, user_id TEXT NOT NULL, device_id TEXT NOT NULL, platform TEXT NOT NULL DEFAULT '', push_channel TEXT NOT NULL DEFAULT '', push_token TEXT NOT NULL DEFAULT '', voip_token TEXT NOT NULL DEFAULT '', push_switch INTEGER NOT NULL DEFAULT 1, registration_id TEXT NOT NULL DEFAULT '', token_digest TEXT NOT NULL DEFAULT '', updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, device_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS push_outbox (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, user_id TEXT NOT NULL, session_id TEXT NOT NULL, registration_id TEXT NOT NULL, msg_id TEXT NOT NULL, status INTEGER NOT NULL DEFAULT 0 CHECK(status BETWEEN 0 AND 4), attempts INTEGER NOT NULL DEFAULT 0 CHECK(attempts BETWEEN 0 AND 5), next_attempt_ms INTEGER NOT NULL, last_error TEXT NOT NULL DEFAULT '', updated_time INTEGER NOT NULL, UNIQUE(app_key, msg_id, session_id));");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_push_due ON push_outbox(status,next_attempt_ms);");
    ddl.append("CREATE TABLE IF NOT EXISTS connect_logs (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, user_id TEXT NOT NULL DEFAULT '', session TEXT NOT NULL DEFAULT '', log_kind TEXT NOT NULL DEFAULT 'connect', action TEXT NOT NULL DEFAULT '', method TEXT NOT NULL DEFAULT '', target_id TEXT NOT NULL DEFAULT '', code INTEGER NOT NULL DEFAULT 0, client_ip TEXT NOT NULL DEFAULT '', platform TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL);");
    ddl.append("CREATE INDEX IF NOT EXISTS idx_conn_logs_app ON connect_logs(app_key, created_time DESC);");
    ddl.append("CREATE TABLE IF NOT EXISTS interceptors (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, name TEXT NOT NULL, sort INTEGER NOT NULL DEFAULT 0, is_async INTEGER NOT NULL DEFAULT 0, request_url TEXT NOT NULL DEFAULT '', request_template TEXT NOT NULL DEFAULT '', interceptor_type INTEGER NOT NULL DEFAULT 0, conf_json TEXT NOT NULL DEFAULT '{}', created_time INTEGER NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS interceptor_conditions (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, interceptor_id INTEGER NOT NULL, channel_type_matcher TEXT NOT NULL DEFAULT '*', msg_type_matcher TEXT NOT NULL DEFAULT '*', sender_id_matcher TEXT NOT NULL DEFAULT '*', receiver_id_matcher TEXT NOT NULL DEFAULT '*', created_time INTEGER NOT NULL);");
    ddl.append("CREATE TABLE IF NOT EXISTS applications (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, app_id TEXT NOT NULL, app_name TEXT NOT NULL DEFAULT '', app_icon TEXT NOT NULL DEFAULT '', app_url TEXT NOT NULL DEFAULT '', app_order INTEGER NOT NULL DEFAULT 0, created_time INTEGER NOT NULL, UNIQUE(app_key, app_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS rtc_rooms (app_key TEXT NOT NULL, room_id TEXT NOT NULL, room_type INTEGER NOT NULL DEFAULT 0, owner_id TEXT NOT NULL, state INTEGER NOT NULL DEFAULT 1, ext TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, room_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS rtc_room_members (app_key TEXT NOT NULL, room_id TEXT NOT NULL, user_id TEXT NOT NULL, member_state INTEGER NOT NULL DEFAULT 1, rtc_state INTEGER NOT NULL DEFAULT 0, updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, room_id, user_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS local_files (file_id TEXT PRIMARY KEY, app_key TEXT NOT NULL, uploader_id TEXT NOT NULL DEFAULT '', file_name TEXT NOT NULL DEFAULT '', content_type TEXT NOT NULL DEFAULT 'application/octet-stream', size_bytes INTEGER NOT NULL DEFAULT 0, created_time INTEGER NOT NULL, upload_state TEXT NOT NULL DEFAULT 'ready', storage_backend TEXT NOT NULL DEFAULT '', content_sha256 TEXT NOT NULL DEFAULT '');");
    ddl.append("CREATE TABLE IF NOT EXISTS conver_confs (app_key TEXT NOT NULL, user_id TEXT NOT NULL, target_id TEXT NOT NULL, channel_type INTEGER NOT NULL, conf_json TEXT NOT NULL DEFAULT '{}', updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, target_id, channel_type));");
    ddl.append("CREATE TABLE IF NOT EXISTS user_sessions (app_key TEXT NOT NULL, session_id TEXT NOT NULL, user_id TEXT NOT NULL, device_id TEXT NOT NULL DEFAULT '', platform TEXT NOT NULL DEFAULT 'macos', label TEXT NOT NULL DEFAULT '', token_hash TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL DEFAULT 0, last_active_ms INTEGER NOT NULL DEFAULT 0, expires_time INTEGER NOT NULL DEFAULT 0, revoked INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (app_key, session_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS plugins (app_key TEXT NOT NULL, plugin_id TEXT NOT NULL, name TEXT NOT NULL DEFAULT '', endpoint_url TEXT NOT NULL DEFAULT '', manifest_json TEXT NOT NULL DEFAULT '{}', enabled INTEGER NOT NULL DEFAULT 1, bot_user_id TEXT NOT NULL DEFAULT '', updated_time INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (app_key, plugin_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS plugin_bindings (app_key TEXT NOT NULL, plugin_id TEXT NOT NULL, channel_id TEXT NOT NULL, channel_type INTEGER NOT NULL DEFAULT 2, enabled INTEGER NOT NULL DEFAULT 1, updated_time INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (app_key, plugin_id, channel_id, channel_type));");
    ddl.append("CREATE TABLE IF NOT EXISTS plugin_event_outbox (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, plugin_id TEXT NOT NULL, event_type TEXT NOT NULL, msg_id TEXT NOT NULL DEFAULT '', sender_id TEXT NOT NULL DEFAULT '', target_id TEXT NOT NULL DEFAULT '', channel_type INTEGER NOT NULL DEFAULT 2, payload_json TEXT NOT NULL DEFAULT '{}', status INTEGER NOT NULL DEFAULT 0, attempts INTEGER NOT NULL DEFAULT 0, next_attempt_ms INTEGER NOT NULL DEFAULT 0, last_error TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL DEFAULT 0, updated_time INTEGER NOT NULL DEFAULT 0);");
    ddl.append("CREATE TABLE IF NOT EXISTS wallet_accounts (app_key TEXT NOT NULL, user_id TEXT NOT NULL, asset INTEGER NOT NULL CHECK(asset >= 0), available_minor INTEGER NOT NULL DEFAULT 0 CHECK(available_minor >= 0), locked_minor INTEGER NOT NULL DEFAULT 0 CHECK(locked_minor >= 0), updated_time INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (app_key, user_id, asset));");
    ddl.append("CREATE TABLE IF NOT EXISTS wallet_ledger_entries (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, entry_id TEXT NOT NULL, user_id TEXT NOT NULL, asset INTEGER NOT NULL CHECK(asset >= 0), kind TEXT NOT NULL, ref_id TEXT NOT NULL DEFAULT '', delta_available INTEGER NOT NULL DEFAULT 0, delta_locked INTEGER NOT NULL DEFAULT 0, balance_after INTEGER NOT NULL DEFAULT 0, created_time INTEGER NOT NULL, UNIQUE(app_key, entry_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS crypto_transfers (app_key TEXT NOT NULL, transfer_id TEXT NOT NULL, client_tx_id TEXT NOT NULL DEFAULT '', sender_id TEXT NOT NULL, recipient_id TEXT NOT NULL, asset INTEGER NOT NULL CHECK(asset >= 0), amount_minor INTEGER NOT NULL CHECK(amount_minor >= 1), memo TEXT NOT NULL DEFAULT '', status INTEGER NOT NULL DEFAULT 0 CHECK(status BETWEEN 0 AND 3), msg_id TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL, expires_time INTEGER NOT NULL, settled_time INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (app_key, transfer_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS red_packets (app_key TEXT NOT NULL, packet_id TEXT NOT NULL, client_tx_id TEXT NOT NULL DEFAULT '', sender_id TEXT NOT NULL, target_id TEXT NOT NULL, channel_type INTEGER NOT NULL DEFAULT 1, kind INTEGER NOT NULL DEFAULT 0 CHECK(kind BETWEEN 0 AND 2), asset INTEGER NOT NULL CHECK(asset >= 0), total_minor INTEGER NOT NULL CHECK(total_minor >= 1), remaining_minor INTEGER NOT NULL CHECK(remaining_minor >= 0), total_count INTEGER NOT NULL CHECK(total_count BETWEEN 1 AND 100), claimed_count INTEGER NOT NULL DEFAULT 0 CHECK(claimed_count >= 0), greeting TEXT NOT NULL DEFAULT '', status INTEGER NOT NULL DEFAULT 0 CHECK(status BETWEEN 0 AND 2), msg_id TEXT NOT NULL DEFAULT '', created_time INTEGER NOT NULL, expires_time INTEGER NOT NULL, PRIMARY KEY (app_key, packet_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS red_packet_claims (app_key TEXT NOT NULL, packet_id TEXT NOT NULL, claimer_id TEXT NOT NULL, amount_minor INTEGER NOT NULL CHECK(amount_minor >= 1), is_best_luck INTEGER NOT NULL DEFAULT 0 CHECK(is_best_luck IN (0,1)), claimed_time INTEGER NOT NULL, PRIMARY KEY (app_key, packet_id, claimer_id));");
    ddl.append("CREATE TABLE IF NOT EXISTS pay_nonces (app_key TEXT NOT NULL, user_id TEXT NOT NULL, nonce TEXT NOT NULL, created_time INTEGER NOT NULL, PRIMARY KEY (app_key, user_id, nonce));");
    ddl.append("CREATE TABLE IF NOT EXISTS chain_settlements (app_key TEXT NOT NULL, settlement_id TEXT NOT NULL, user_id TEXT NOT NULL, direction TEXT NOT NULL, chain_id INTEGER NOT NULL DEFAULT 1, asset INTEGER NOT NULL CHECK(asset >= 0), amount_minor INTEGER NOT NULL CHECK(amount_minor >= 1), address TEXT NOT NULL DEFAULT '', tx_hash TEXT NOT NULL DEFAULT '', status INTEGER NOT NULL DEFAULT 0, created_time INTEGER NOT NULL, updated_time INTEGER NOT NULL, PRIMARY KEY (app_key, settlement_id));");

    db_dialect::apply_session_pragmas(db);
    let err = exec_ddl(db, ddl[..]);
    if !err.is_ok() { return err; }
    // Safe idempotent column & index migrations for existing DBs
    // Old files were already published. Only these rows may lack a backend and digest.
    db_dialect::add_column_if_missing(db, "local_files", "upload_state", "TEXT", "'ready'");
    db_dialect::add_column_if_missing(db, "local_files", "storage_backend", "TEXT", "''");
    db_dialect::add_column_if_missing(db, "local_files", "content_sha256", "TEXT", "''");
    // The compatibility helper tolerates duplicate columns. Reject incomplete migrations.
    let storage = kboot_orm::db_exec(db, "SELECT upload_state,storage_backend,content_sha256 FROM local_files WHERE 1=0");
    if !storage.is_ok() { return storage; }
    // Old tokens were never tied to an authenticated session. Require a fresh registration.
    db_dialect::add_column_if_missing(db, "push_tokens", "registration_id", "TEXT", "''");
    db_dialect::add_column_if_missing(db, "push_tokens", "token_digest", "TEXT", "''");
    let push_index = kboot_orm::db_exec(db, "CREATE UNIQUE INDEX IF NOT EXISTS idx_push_token ON push_tokens(app_key,token_digest) WHERE token_digest <> '' AND registration_id <> ''");
    if !push_index.is_ok() { return push_index; }
    db_dialect::add_column_if_missing(db, "wallet_challenges", "poll_secret", "TEXT", "''");
    db_dialect::add_column_if_missing(db, "wallet_challenges", "session_id", "TEXT", "''");
    db_dialect::add_column_if_missing(db, "friend_applications", "greeting", "TEXT", "''");
    db_dialect::add_column_if_missing(db, "messages", "updated_time", "INTEGER", "0");
    db_dialect::add_column_if_missing(db, "group_members", "mute_until", "INTEGER", "0");
    db_dialect::add_column_if_missing(db, "conversations", "mention_type", "INTEGER", "0");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_friend_apps_recipient ON friend_applications(app_key, recipient_id, status)");
    let _ = kboot_orm::db_exec(db, "CREATE UNIQUE INDEX IF NOT EXISTS idx_msg_client_uid ON messages(app_key, sender_id, client_uid) WHERE client_uid != ''");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_fav_user_time ON favorite_msgs(app_key, user_id, created_time DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_conv_user_top_sort ON conversations(app_key, user_id, is_delete, is_top, sort_time DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_msg_updated_time ON messages(app_key, updated_time)");
    let _ = kboot_orm::db_exec(db, "UPDATE messages SET updated_time = msg_time WHERE updated_time = 0");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_status_sub_target ON user_status_subs(app_key, target_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_conv_user_updated ON conversations(app_key, user_id, updated_time)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_conv_target_type ON conversations(app_key, target_id, channel_type)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_top_msgs_mid ON top_msgs(app_key, msg_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_wallet_ch_exp ON wallet_challenges(expires_time)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_sessions_user ON user_sessions(app_key, user_id, revoked)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_sessions_hash ON user_sessions(app_key, token_hash)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_merged_parent ON merged_msgs(app_key, parent_msg_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_plugin_outbox_due ON plugin_event_outbox(status, next_attempt_ms)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_ledger_user_time ON wallet_ledger_entries(app_key, user_id, created_time DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE UNIQUE INDEX IF NOT EXISTS idx_transfers_idem ON crypto_transfers(app_key, sender_id, client_tx_id) WHERE client_tx_id <> ''");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_transfers_exp ON crypto_transfers(status, expires_time)");
    let _ = kboot_orm::db_exec(db, "CREATE UNIQUE INDEX IF NOT EXISTS idx_packets_idem ON red_packets(app_key, sender_id, client_tx_id) WHERE client_tx_id <> ''");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_packets_exp ON red_packets(status, expires_time)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_claims_packet ON red_packet_claims(app_key, packet_id, claimed_time)");
    if db_dialect::is_pg(db) {
        let _ = kboot_orm::db_exec(db, "ALTER TABLE wallet_accounts DROP CONSTRAINT IF EXISTS wallet_accounts_asset_check");
        let _ = kboot_orm::db_exec(db, "ALTER TABLE wallet_ledger_entries DROP CONSTRAINT IF EXISTS wallet_ledger_entries_asset_check");
        let _ = kboot_orm::db_exec(db, "ALTER TABLE crypto_transfers DROP CONSTRAINT IF EXISTS crypto_transfers_asset_check");
        let _ = kboot_orm::db_exec(db, "ALTER TABLE red_packets DROP CONSTRAINT IF EXISTS red_packets_asset_check");
        let _ = kboot_orm::db_exec(db, "ALTER TABLE chain_settlements DROP CONSTRAINT IF EXISTS chain_settlements_asset_check");
    }
    // Performance composite indexes for hot WS/HTTP/pay/admin queries (SQLite & PostgreSQL compatible)
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_interceptors_app_sort ON interceptors(app_key, sort, id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_int_cond_app_iid ON interceptor_conditions(app_key, interceptor_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_ledger_user_id ON wallet_ledger_entries(app_key, user_id, id DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_conv_user_top_desc ON conversations(app_key, user_id, is_delete, is_top DESC, sort_time DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_conv_user_top_time ON conversations(app_key, user_id, top_updated_time DESC) WHERE is_delete = 0 AND is_top = 1");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_grp_members_order ON group_members(app_key, group_id, role DESC, created_time, member_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_plugin_outbox_lease ON plugin_event_outbox(status, updated_time) WHERE status = 1");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_wallet_ch_consumed ON wallet_challenges(status) WHERE status = 2");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_conn_logs_kind_id ON connect_logs(app_key, log_kind, id DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_users_app_id ON users(app_key, id DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_groups_app_id ON groups(app_key, id DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_sessions_user_active ON user_sessions(app_key, user_id, revoked, last_active_ms DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_apps_alias ON apps(alias)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_users_app_created ON users(app_key, created_time)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_users_app_type ON users(app_key, user_type, user_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_sensitive_words_type ON sensitive_words(app_key, word_type)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_sensitive_words_id ON sensitive_words(app_key, id DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_feedbacks_app_time ON feedbacks(app_key, created_time DESC)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_pay_nonces_time ON pay_nonces(created_time)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_msg_exts_app_msg ON msg_exts(app_key, msg_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_user_msg_reads_app_msg ON user_msg_reads(app_key, msg_id)");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_sessions_auth_lookup ON user_sessions(app_key, user_id, session_id, token_hash) WHERE revoked = 0");
    let _ = kboot_orm::db_exec(db, "CREATE INDEX IF NOT EXISTS idx_conv_user_target_type ON conversations(app_key, user_id, target_id, channel_type)");

    let now = kboot_ddd::now_ms();

    // Never install a shared fallback password or override a changed password on boot.
    var initial: u8[>..] = [];
    if env("KCHAT_ADMIN_INITIAL_PASSWORD", initial) && initial.len > 0 {
        let _ = provision_admin(db, initial[..], false);
    }

    // Seed default KChat workspace ('kchat', alias '100001') routed through kfik gateway (:9000)
    let st_cnt, e3 = kboot_orm::db_prepare(db, "SELECT COUNT(1) FROM apps");
    var app_cnt: i64 = 0;
    if e3.is_ok() {
        if kboot_orm::sqlite_step(st_cnt) == kboot_orm::SQLITE_ROW {
            app_cnt = kboot_orm::sqlite_col_int(st_cnt, 0);
        }
        kboot_orm::sqlite_finalize(st_cnt);
    }
    if app_cnt == 0 {
        var sec: u8[>..] = [];
        var skey: u8[>..] = [];
        id_gen::rand_alnum(16, sec);
        id_gen::rand_alnum(16, skey);
        let st_app, e4 = kboot_orm::db_prepare(db,
            "INSERT INTO apps(app_key, app_name, app_secret, app_secure_key, app_type, app_status, alias, ws_url, api_url, app_url, max_user_count, created_time, updated_time) VALUES('kchat', 'KChat Workspace', ?, ?, 0, 0, '100001', '127.0.0.1:9000', 'http://127.0.0.1:9000', 'http://127.0.0.1:9000', 100000, ?, ?) ON CONFLICT DO NOTHING");
        if e4.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(st_app, 1, sec[..]);
            let _ = kboot_orm::sqlite_bind_text(st_app, 2, skey[..]);
            let _ = kboot_orm::sqlite_bind_int(st_app, 3, now);
            let _ = kboot_orm::sqlite_bind_int(st_app, 4, now);
            let _ = kboot_orm::sqlite_step(st_app);
            kboot_orm::sqlite_finalize(st_app);
        }
    }

    // Seed default Kense OS Workspace Apps for 'kchat' (idempotent via UNIQUE(app_key, app_id))
    let seed_apps = [
        ["kense-os", "Kense OS", "https://kense-labs.github.io/KUI/"],
        ["kui-kit", "KUI 组件库", "https://kense-labs.github.io/KUI/"],
        ["klang-ref", "K 语言文档", "https://kense-labs.github.io/klang/README.zh-CN.html"],
    ];
    for si in 3 {
        let sa, es = kboot_orm::db_prepare(db,
            "INSERT INTO applications(app_key, app_id, app_name, app_icon, app_url, app_order, created_time) VALUES('kchat', ?, ?, '', ?, ?, ?) ON CONFLICT DO NOTHING");
        if es.is_ok() {
            let _ = kboot_orm::sqlite_bind_text(sa, 1, seed_apps[si][0]);
            let _ = kboot_orm::sqlite_bind_text(sa, 2, seed_apps[si][1]);
            let _ = kboot_orm::sqlite_bind_text(sa, 3, seed_apps[si][2]);
            let _ = kboot_orm::sqlite_bind_int(sa, 4, si + 1);
            let _ = kboot_orm::sqlite_bind_int(sa, 5, now);
            let _ = kboot_orm::sqlite_step(sa);
            kboot_orm::sqlite_finalize(sa);
        }
    }

    return kboot_ddd::DomainError { .. };
}

// Explicit rotation is available only to the operator via kchat-server reset-admin.
fn provision_admin(db: const kboot_orm::Db&, password: const u8[:], rotate: bool) -> bool {
    if password.len == 0 { return false; }
    var digest: u8[>..] = [];
    token::sha1_hex(password, digest);
    let sql = if rotate {
        "INSERT INTO accounts(account,password,state,role_type,parent_account,created_time,updated_time) VALUES('admin',?,0,0,'',?,?) ON CONFLICT(account) DO UPDATE SET password=excluded.password,updated_time=excluded.updated_time"
    } else {
        "INSERT INTO accounts(account,password,state,role_type,parent_account,created_time,updated_time) VALUES('admin',?,0,0,'',?,?) ON CONFLICT DO NOTHING"
    };
    let st, e = kboot_orm::db_prepare(db, sql);
    if !e.is_ok() { return false; }
    defer kboot_orm::sqlite_finalize(st);
    let now = kboot_ddd::now_ms();
    let _ = kboot_orm::sqlite_bind_text(st, 1, digest[..]);
    let _ = kboot_orm::sqlite_bind_int(st, 2, now);
    let _ = kboot_orm::sqlite_bind_int(st, 3, now);
    return kboot_orm::sqlite_step(st) == kboot_orm::SQLITE_DONE;
}

var g_last_prune_ms: i64 = 0;

// Periodic TTL pruning of expired auth tickets, challenges, revoked sessions, nonces, logs, and completed outbox rows.
fn prune_stale_data(db: const kboot_orm::Db&, now: i64) {
    if now <= 0 || (g_last_prune_ms > 0 && now - g_last_prune_ms < 600000) { return; }
    g_last_prune_ms = now;
    let cut_1h = now - 3600000;
    let cut_1d = now - 86400000;
    let cut_3d = now - 3 * 86400000;
    let cut_7d = now - 7 * 86400000;
    let cut_14d = now - 14 * 86400000;
    let st1, e1 = kboot_orm::db_prepare(db, "DELETE FROM auth_qr_tickets WHERE expires_time < ?");
    if e1.is_ok() { defer kboot_orm::sqlite_finalize(st1); let _ = kboot_orm::sqlite_bind_int(st1, 1, cut_1h); let _ = kboot_orm::sqlite_step(st1); }
    let st2, e2 = kboot_orm::db_prepare(db, "DELETE FROM wallet_challenges WHERE expires_time < ?");
    if e2.is_ok() { defer kboot_orm::sqlite_finalize(st2); let _ = kboot_orm::sqlite_bind_int(st2, 1, cut_1h); let _ = kboot_orm::sqlite_step(st2); }
    let st3, e3 = kboot_orm::db_prepare(db, "DELETE FROM user_sessions WHERE (revoked = 1 OR expires_time < ?) AND last_active_ms < ?");
    if e3.is_ok() { defer kboot_orm::sqlite_finalize(st3); let _ = kboot_orm::sqlite_bind_int(st3, 1, now); let _ = kboot_orm::sqlite_bind_int(st3, 2, cut_7d); let _ = kboot_orm::sqlite_step(st3); }
    let st4, e4 = kboot_orm::db_prepare(db, "DELETE FROM pay_nonces WHERE created_time < ?");
    if e4.is_ok() { defer kboot_orm::sqlite_finalize(st4); let _ = kboot_orm::sqlite_bind_int(st4, 1, cut_1d); let _ = kboot_orm::sqlite_step(st4); }
    let st5, e5 = kboot_orm::db_prepare(db, "DELETE FROM connect_logs WHERE created_time < ?");
    if e5.is_ok() { defer kboot_orm::sqlite_finalize(st5); let _ = kboot_orm::sqlite_bind_int(st5, 1, cut_14d); let _ = kboot_orm::sqlite_step(st5); }
    let st6, e6 = kboot_orm::db_prepare(db, "DELETE FROM push_outbox WHERE status IN (2,3,4) AND updated_time < ?");
    if e6.is_ok() { defer kboot_orm::sqlite_finalize(st6); let _ = kboot_orm::sqlite_bind_int(st6, 1, cut_3d); let _ = kboot_orm::sqlite_step(st6); }
    let st7, e7 = kboot_orm::db_prepare(db, "DELETE FROM plugin_event_outbox WHERE status IN (2,3,4) AND updated_time < ?");
    if e7.is_ok() { defer kboot_orm::sqlite_finalize(st7); let _ = kboot_orm::sqlite_bind_int(st7, 1, cut_3d); let _ = kboot_orm::sqlite_step(st7); }
    let st8, e8 = kboot_orm::db_prepare(db, "DELETE FROM local_files WHERE upload_state = 'pending' AND created_time < ?");
    if e8.is_ok() { defer kboot_orm::sqlite_finalize(st8); let _ = kboot_orm::sqlite_bind_int(st8, 1, cut_1d); let _ = kboot_orm::sqlite_step(st8); }
}
