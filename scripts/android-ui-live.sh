#!/bin/bash
# Requires a fresh disposable emulator with the matching debug and test APKs.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
K="${K:-k}"
port="${KACT_PORT:-10482}"
python3 -B scripts/check_e2e_ports.py "$port"
export PATH="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools:$PATH"
# Pin setup, probes and cleanup to the same disposable emulator.
emulator_serial="${KCHAT_TEST_EMULATOR:-$(adb -e get-serialno)}"
[[ "$emulator_serial" =~ ^emulator-[0-9]+$ ]] || { echo "Select a disposable emulator with KCHAT_TEST_EMULATOR" >&2; exit 1; }
[[ "$(adb -s "$emulator_serial" shell getprop ro.kernel.qemu)" == 1 ]]
# Reject the invalid unbounded global copy seen in Android thread startup.
if grep -q 'K_MEMCPY(.*9223372036854775807' build/mobile/android/jni/kact_app.c; then
    echo 'Unexpected global copy size in generated Android runtime' >&2
    exit 1
fi
dir=build/android-ui-live
mkdir -p "$dir"
"$K" verify --locked --offline android_ui_live.k --solver builtin --stats >"$dir/verify.log"
"$K" build --locked --offline android_ui_live.k -O0 -o build/android_ui_live
make K="$K" build-server
test_dir=$(mktemp -d "$PWD/$dir/run.XXXXXXXX")
log="$dir/ui.log"
: >"$log"
: >"$dir/peer.log"
cleanup() {
    if [[ -n "${relay_pid:-}" ]]; then
        kill "$relay_pid" 2>/dev/null || true
        wait "$relay_pid" || true
    fi
    if [[ -n "${probe_pid:-}" ]]; then
        adb -s "$emulator_serial" shell am force-stop com.kense_labs.kchat || true
        wait "$probe_pid" || true
    fi
    if [[ -n "${wallet_run:-}" ]]; then
        for name in password primary.kcb alternate.kcb; do
            adb -s "$emulator_serial" shell run-as com.kense_labs.kchat rm -f "cache/kmob_share_probe_${wallet_run}_$name" || true
        done
    fi
    if [[ -n "${alternate_mapped:-}" ]]; then adb -s "$emulator_serial" reverse --remove tcp:19000 || true; fi
    if [[ -n "${mapped:-}" ]]; then adb -s "$emulator_serial" reverse --remove tcp:9000 || true; fi
    if [[ -n "${supervisor:-}" ]]; then
        if kill -0 "$supervisor" 2>/dev/null; then (cd "$test_dir" && kact down --port "$port") || kill "$supervisor" || true; fi
        wait "$supervisor" || true
    fi
    if [[ "${voice:-false}" == true ]]; then adb -s "$emulator_serial" shell pm revoke com.kense_labs.kchat android.permission.RECORD_AUDIO || true; fi
    rm -r "$test_dir"
}
trap cleanup EXIT
python3 -c 'import secrets, sys; sys.stdout.write(secrets.token_hex(12))' >"$test_dir/password"
KCHAT_PREPARE_WALLETS=1 KCHAT_SWITCH_DIR="$test_dir" ./build/android_ui_live
# Recheck after the build so a concurrent stack cannot receive these fixtures.
python3 -B scripts/check_e2e_ports.py "$port"
admin_password=$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')
mkdir "$test_dir/build"
for item in kact.kcl gateway build/kchat-server build/wallet; do
    ln -s "$PWD/$item" "$test_dir/$item"
done
(
    cd "$test_dir"
    export KCHAT_ADMIN_INITIAL_PASSWORD="$admin_password" KCHAT_STORAGE_BACKEND=local
    export KCHAT_STORAGE_DIR="$test_dir/objects" KCHAT_DATABASE_URL="$test_dir/kchat.db"
    exec kact up --port "$port" --arg db_path="$test_dir/kchat.db"
) >"$dir/kact.log" 2>&1 &
supervisor=$!
unset admin_password
sleep 2
kill -0 "$supervisor"
(cd "$test_dir" && kact wait --port "$port" --timeout 120)
test -s "$test_dir/kchat.db"
# Inject failures only in this run’s disposable database.
sqlite3 -bail -cmd '.timeout 5000' "$test_dir/kchat.db" <<'SQL'
CREATE TABLE group_mute_rejection (attempt INTEGER PRIMARY KEY);
CREATE TRIGGER reject_first_group_mute BEFORE UPDATE OF is_mute ON groups
WHEN NEW.is_mute = 1 AND NOT EXISTS (SELECT 1 FROM group_mute_rejection)
BEGIN
    INSERT INTO group_mute_rejection VALUES (1);
    SELECT RAISE(IGNORE);
END;
CREATE TABLE member_rejection (attempt INTEGER PRIMARY KEY);
CREATE TRIGGER reject_first_admin BEFORE UPDATE OF role ON group_members
WHEN NEW.role = 1 AND OLD.role = 0 AND NOT EXISTS (SELECT 1 FROM member_rejection)
BEGIN
    INSERT INTO member_rejection VALUES (1);
    SELECT RAISE(IGNORE);
END;
CREATE TABLE group_management (value TEXT NOT NULL);
CREATE TRIGGER track_title AFTER UPDATE OF group_name ON groups
WHEN NEW.group_name != OLD.group_name
BEGIN
    INSERT INTO group_management VALUES ('title:' || NEW.group_name);
END;
CREATE TRIGGER track_mute AFTER UPDATE OF is_mute ON groups
WHEN NEW.is_mute != OLD.is_mute
BEGIN
    INSERT INTO group_management VALUES ('mute:' || NEW.is_mute);
END;
CREATE TRIGGER reject_test_alias BEFORE UPDATE OF display_name ON group_members
WHEN NEW.display_name = 'test-reject'
BEGIN
    SELECT RAISE(ABORT, 'simulated group alias rejection');
END;
CREATE TABLE group_field_changes (value TEXT NOT NULL);
CREATE TRIGGER track_alias AFTER UPDATE OF display_name ON group_members
WHEN NEW.display_name != OLD.display_name
BEGIN
    INSERT INTO group_field_changes VALUES ('alias:' || NEW.display_name);
END;
CREATE TRIGGER track_notice AFTER UPDATE OF announcement ON groups
WHEN NEW.announcement != OLD.announcement
BEGIN
    INSERT INTO group_field_changes VALUES ('notice:' || NEW.announcement);
END;
CREATE TRIGGER reject_blocked_removal BEFORE DELETE ON friends
WHEN EXISTS (SELECT 1 FROM block_users WHERE app_key=OLD.app_key AND
    ((user_id=OLD.user_id AND block_user_id=OLD.friend_id) OR
     (user_id=OLD.friend_id AND block_user_id=OLD.user_id)))
BEGIN
    SELECT RAISE(ABORT, 'simulated contact removal failure');
END;
CREATE TRIGGER reject_group_removal BEFORE UPDATE OF is_delete ON conversations
-- A user hiding a joined group must fail. The server also hides a kicked
-- member's conversation after deleting their membership in the same transaction.
WHEN NEW.channel_type = 2 AND NEW.is_delete = 1 AND EXISTS (
    SELECT 1 FROM group_members WHERE app_key=NEW.app_key
    AND group_id=NEW.target_id AND member_id=NEW.user_id)
BEGIN
    SELECT RAISE(ABORT, 'simulated list update failure');
END;
CREATE TABLE android_signouts (account TEXT NOT NULL);
CREATE TRIGGER record_android_signout AFTER UPDATE OF revoked ON user_sessions
WHEN OLD.platform = 'android' AND OLD.revoked = 0 AND NEW.revoked = 1
BEGIN
    INSERT INTO android_signouts VALUES (OLD.user_id);
END;
CREATE TABLE device_test_failures (attempt INTEGER PRIMARY KEY);
CREATE TRIGGER reject_first_signout BEFORE UPDATE OF revoked ON user_sessions
WHEN NEW.revoked = 1 AND OLD.device_id IN ('apk-laptop','apk-tablet')
     AND NOT EXISTS (SELECT 1 FROM device_test_failures)
BEGIN
    INSERT INTO device_test_failures VALUES (1);
    SELECT RAISE(IGNORE);
END;
SQL
# Do not interrupt another instrumentation run on this AVD.
for ((n=0; n<120; n++)); do
    if ! adb -s "$emulator_serial" shell pidof com.kense_labs.kchat >/dev/null; then break; fi
    sleep 1
done
if adb -s "$emulator_serial" shell pidof com.kense_labs.kchat >/dev/null; then exit 1; fi
adb -s "$emulator_serial" reverse --no-rebind tcp:9000 tcp:9000
mapped=1
# Two Android scopes, one local gateway. Only encrypted backup files and
# their random test password enter the private cache of this debug package.
adb -s "$emulator_serial" reverse --no-rebind tcp:19000 tcp:9000
alternate_mapped=1
adb -s "$emulator_serial" shell run-as com.kense_labs.kchat mkdir -p cache
wallet_run=$(python3 -c 'import secrets; print(secrets.token_hex(12))')
for name in password primary.kcb alternate.kcb; do
    adb -s "$emulator_serial" shell -T "run-as com.kense_labs.kchat sh -c 'umask 077; set -C; cat >cache/kmob_share_probe_${wallet_run}_$name'" <"$test_dir/$name"
done
if [[ "$(adb -s "$emulator_serial" shell getprop ro.build.version.sdk)" -ge 33 ]]; then
    adb -s "$emulator_serial" shell pm grant com.kense_labs.kchat android.permission.POST_NOTIFICATIONS
fi
adb -s "$emulator_serial" shell run-as com.kense_labs.kchat rm -f cache/probe_favorite_saved cache/probe_favorite_removed cache/probe_history_ready cache/probe_history_unread cache/probe_group_saved cache/probe_group_cleared cache/probe_group_muted cache/probe_group_unmuted cache/probe_member_muted cache/probe_member_unmuted cache/probe_member_admin cache/probe_member_demoted cache/probe_owner_changed cache/probe_member_returned cache/probe_member_removed cache/probe_inbox_restored cache/probe_single_seen cache/probe_blocked_seen cache/probe_applied_seen
# Opt in only on a disposable emulator started with -no-audio.
voice=false
if [[ "${KCHAT_TEST_VIRTUAL_AUDIO:-0}" == 1 ]]; then
    command -v afinfo >/dev/null
    adb -s "$emulator_serial" shell pm grant com.kense_labs.kchat android.permission.RECORD_AUDIO
    voice=true
fi
adb -s "$emulator_serial" shell am instrument -w -r -e voice "$voice" -e localLive true -e walletRun "$wallet_run" com.kense_labs.kchat.test/dev.kense.imeprobe.EditorProbe >"$log" 2>&1 &
probe_pid=$!
for ((n=0; n<150; n++)); do
    if grep -q '^INSTRUMENTATION_STATUS: stage=primary_wallet_ready' "$log"; then break; fi
    if ! kill -0 "$probe_pid" 2>/dev/null; then tail -6 "$log"; exit 1; fi
    sleep 1
done
grep -q '^INSTRUMENTATION_STATUS: stage=primary_wallet_ready' "$log"
(
    # Check the receiver's saved row before allowing the Android probe to undo it.
    for state in saved removed; do
        while kill -0 "$probe_pid" 2>/dev/null; do
            count=$(sqlite3 -readonly -cmd '.timeout 5000' "$test_dir/kchat.db" "SELECT count(*) FROM favorite_msgs f JOIN messages m ON m.app_key=f.app_key AND m.msg_id=f.msg_id WHERE m.channel_type=1 AND f.user_id=m.target_id AND instr(m.msg_content,'APK received')>0;")
            if [[ "$state:$count" == saved:1 || "$state:$count" == removed:0 ]]; then
                adb -s "$emulator_serial" shell run-as com.kense_labs.kchat touch "cache/probe_favorite_$state"
                break
            fi
            sleep 0.25
        done
    done
    while kill -0 "$probe_pid" 2>/dev/null; do
        if grep -q '105 messages after direct mention published' "$dir/peer.log"; then
            adb -s "$emulator_serial" shell run-as com.kense_labs.kchat touch cache/probe_history_ready
            break
        fi
        sleep 0.5
    done
    while kill -0 "$probe_pid" 2>/dev/null; do
        if grep -q '^INSTRUMENTATION_STATUS: stage=verify mention still unread' "$log"; then
            count=$(sqlite3 -readonly -cmd '.timeout 5000' "$test_dir/kchat.db" "SELECT count(*) FROM conversations WHERE channel_type=2 AND mention_type=2 AND unread_count>0 AND user_id=(SELECT sender_id FROM messages WHERE instr(msg_content,'Newer message 104')>0 LIMIT 1);")
            [[ "$count" == 1 ]] || { echo 'Mention was cleared before returning to the tail' >&2; exit 1; }
            adb -s "$emulator_serial" shell run-as com.kense_labs.kchat touch cache/probe_history_unread
            break
        fi
        sleep 0.25
    done
    # Do not race the peer's polling interval by immediately undoing a change.
    for marker in probe_group_saved probe_group_cleared probe_group_muted probe_group_unmuted probe_member_muted probe_member_unmuted probe_member_admin probe_member_demoted probe_owner_changed probe_member_returned probe_member_removed probe_inbox_restored probe_single_seen probe_blocked_seen probe_applied_seen; do
        if [[ "$marker" == probe_inbox_restored ]]; then
            while kill -0 "$probe_pid" 2>/dev/null; do
                if grep -q '^INSTRUMENTATION_STATUS: stage=inbox_ready$' "$log"; then
                    touch "$test_dir/inbox_ready"
                    break
                fi
                sleep 0.1
            done
        fi
        if [[ "$marker" == probe_member_returned ]]; then
            for signal in draft_ready group_blocked member_blocked; do
                while kill -0 "$probe_pid" 2>/dev/null; do
                    if grep -q "^INSTRUMENTATION_STATUS: stage=$signal" "$log"; then
                        touch "$test_dir/$signal"
                        break
                    fi
                    sleep 0.1
                done
            done
        fi
        while kill -0 "$probe_pid" 2>/dev/null; do
            if grep -Fxq "android_ui_live: $marker" "$dir/peer.log"; then
                adb -s "$emulator_serial" shell run-as com.kense_labs.kchat touch "cache/$marker"
                break
            fi
            sleep 0.1
        done
    done
    for stage in alternate_wallet_ready original_wallet_ready; do
        while kill -0 "$probe_pid" 2>/dev/null; do
            if grep -q "^INSTRUMENTATION_STATUS: stage=$stage" "$log"; then
                touch "$test_dir/$stage"
                break
            fi
            sleep 0.5
        done
    done
    while kill -0 "$probe_pid" 2>/dev/null; do
        if grep -q '^INSTRUMENTATION_STATUS: stage=retry ready' "$log"; then
            touch "$test_dir/retryReady"
            break
        fi
        sleep 0.25
    done
) &
relay_pid=$!
KCHAT_SWITCH_DIR="$test_dir" ./build/android_ui_live >"$dir/peer.log" 2>&1
wait "$relay_pid"
relay_pid=
wait "$probe_pid"
probe_pid=
tail -5 "$log"
cat "$dir/peer.log"
if [[ "$voice" == true ]]; then
    grep -q 'INSTRUMENTATION_RESULT: voice=passed' "$log"
    [[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM messages WHERE instr(msg_content,'kchat_voice_')>0;")" == 1 ]]
    [[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM messages WHERE instr(msg_content,'keep aa')>0;")" == 0 ]]
    afinfo "$test_dir/voice.m4a" >"$dir/audio.log"
    grep -qi aac "$dir/audio.log"
    awk '/estimated duration:/ && $3 >= 2 && $3 < 10 { ok=1 } END { exit !ok }' "$dir/audio.log"
fi
grep -q 'INSTRUMENTATION_CODE: -1' "$log"
grep -q 'INSTRUMENTATION_RESULT: speech_limits=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM messages WHERE instr(msg_content,'speech aa')>0;")" == 1 ]]
grep -q 'INSTRUMENTATION_RESULT: member_management=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM member_rejection;")" == 1 ]]
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM messages WHERE instr(msg_content,'apk-member-muted')>0;")" == 0 ]]
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM messages WHERE instr(msg_content,'apk-member-unmuted')>0;")" == 1 ]]
grep -q 'INSTRUMENTATION_RESULT: group_management=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT value FROM group_management ORDER BY rowid;")" == $'title:Team aa 你好\nmute:1\nmute:0\ntitle:Portrait Group\nmute:1\nmute:0' ]]
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM group_mute_rejection;")" == 1 ]]
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM messages WHERE instr(msg_content,'apk-muted-attempt')>0;")" == 0 ]]
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM messages WHERE instr(msg_content,'apk-unmuted-attempt')>0;")" == 1 ]]
grep -q 'INSTRUMENTATION_RESULT: group_fields=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT value FROM group_field_changes ORDER BY rowid;")" == $'alias:hello aa 你好\nnotice:Meeting aa\n你好 👋\nalias:\nnotice:' ]]
grep -q 'INSTRUMENTATION_RESULT: screenshot=passed' "$log"
digest=$(sed -n 's/^INSTRUMENTATION_RESULT: capture_digest=//p' "$log" | tr -d '\r')
[[ "$digest" =~ ^[a-f0-9]{64}$ ]]
grep -Fxq "android_ui_live: capture_digest=$digest" "$dir/peer.log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT COUNT(*) FROM messages WHERE instr(msg_content,'Screenshot_cancel.png') > 0;")" == "0" ]]
grep -q 'INSTRUMENTATION_RESULT: keyboard_photo=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: photos=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: document_actions=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: live=passed' "$log"
grep -q 'android_ui_live: PASS' "$dir/peer.log"
grep -q 'INSTRUMENTATION_RESULT: trade_chart=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: draft_files=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: feedback=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: portraits=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: symbols=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: delivery=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT COUNT(*) FROM messages WHERE instr(msg_content,'delivery-failure aa 你好') > 0;")" == "1" ]]
grep -q 'INSTRUMENTATION_RESULT: native_wallet=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: logout=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM conversations WHERE channel_type=2 AND mention_type=0 AND user_id=(SELECT sender_id FROM messages WHERE instr(msg_content,'Newer message 104')>0 LIMIT 1);")" == "1" ]]
grep -q 'INSTRUMENTATION_RESULT: mention_history=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: unread_boundary=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: reading_position=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: mentions=passed' "$log"
for field in user_id login_account; do
    label=peer_id_digest
    if [[ "$field" == login_account ]]; then label=peer_wallet_digest; fi
    value=$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT $field FROM users WHERE nickname='Android Peer';")
    [[ -n "$value" ]]
    expected_digest=$(printf '%s' "$value" | shasum -a 256 | cut -d' ' -f1)
    grep -q "INSTRUMENTATION_RESULT: $label=$expected_digest" "$log"
done
grep -q 'INSTRUMENTATION_RESULT: contacts=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: devices=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT COUNT(*) FROM device_test_failures;")" == "1" ]]
grep -q 'INSTRUMENTATION_RESULT: favorite_live=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT count(*) FROM favorite_msgs;")" == 0 ]]
grep -q 'INSTRUMENTATION_RESULT: inbox_sync=passed' "$log"
grep -q 'INSTRUMENTATION_RESULT: chat_removal=passed' "$log"
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT COUNT(*) || '|' || COUNT(DISTINCT account) FROM android_signouts;")" == "2|2" ]]
echo "Android logout revoked sessions for both accounts"
expected="hello aa 你好"
for ((n=0; n<100; n++)); do expected+="测试"; done
[[ "$(sqlite3 -readonly "$test_dir/kchat.db" "SELECT COUNT(*) || '|' || MAX(content) FROM feedbacks;")" == "1|$expected" ]]
echo "Android feedback persisted once with exact UTF-8 content"
grep -q 'INSTRUMENTATION_RESULT: appearance_saved=passed' "$log"
adb -s "$emulator_serial" shell am instrument -w -r -e restoredAppearance true com.kense_labs.kchat.test/dev.kense.imeprobe.EditorProbe >"$dir/appearance.log" 2>&1
grep -q 'INSTRUMENTATION_RESULT: appearance_restored=passed' "$dir/appearance.log"
echo "Android display options survived process restart and returned to defaults"
