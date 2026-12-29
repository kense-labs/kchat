#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
K_BIN="${K_BIN:-$ROOT/../klang/build/k}"
BOMBADIL_BIN="${BOMBADIL_BIN:-$(command -v bombadil)}"
TRACE_DIR="$ROOT/tests/bombadil/traces"
RUN_ID="run-$(date +%s)"

mkdir -p "$TRACE_DIR/$RUN_ID" "$ROOT/build"
cd "$ROOT"

echo "[bombadil-e2e] 1/4 Building pure-K Bombadil Desktop+Mobile E2E driver..."
"$K_BIN" build --locked --offline --cc "$ROOT/scripts/ci/ui-test-cc.sh" -O0 bombadil_driver.k -o "$ROOT/build/kchat-bombadil-driver"

echo "[bombadil-e2e] 2/4 Running Bombadil Terminal Fuzzing (Desktop + Mobile 4-Page LTL Spec)..."
"$BOMBADIL_BIN" terminal fuzz \
  --specification "$ROOT/tests/bombadil/kchat-client.spec.ts" \
  --time-limit-fuzz 20s \
  --time-limit-run 5s \
  --quiescence-timeout-ms 15 \
  --exit-on-violation \
  --output-path "$TRACE_DIR/$RUN_ID/client-fuzz.bin" \
  -- "$ROOT/build/kchat-bombadil-driver"

echo "[bombadil-e2e] 2b/4 Verifying non-vacuous trigger coverage in client traces..."
python3 - "$BOMBADIL_BIN" "$TRACE_DIR/$RUN_ID" <<'PY'
import glob, re, subprocess, sys
bombadil, run_dir = sys.argv[1], sys.argv[2]
counts = {}
for path in sorted(glob.glob(f"{run_dir}/client-fuzz*.bin")):
    out = subprocess.check_output([bombadil, "trace", "--screen", path], text=True)
    for m in re.finditer(r"OP name=([a-z0-9_]+)", out):
        counts[m.group(1)] = counts.get(m.group(1), 0) + 1
required = ["fab_top", "bmk_toggle", "mark_all_read", "send_msg", "send_empty", "settings_esc", "scroll_down", "nav_chats", "nav_contacts", "nav_activity", "nav_settings", "nav_work", "work_pop_access", "work_pop_esc", "work_inspector", "work_resize_wide", "work_resize_narrow", "toggle_theme", "cycle_accent"]
missing = [k for k in required if counts.get(k, 0) == 0]
print("[bombadil-e2e] Client op coverage:", {k: counts.get(k, 0) for k in required})
if missing:
    print(f"[bombadil-e2e] ERROR: vacuous triggers never exercised: {missing}", file=sys.stderr)
    sys.exit(1)
PY

echo "[bombadil-e2e] 3/4 Starting disposable local kchat-server for Bombadil Browser Fuzzing..."
if [ ! -x "$ROOT/build/kchat-server" ]; then
  "$K_BIN" build --locked --offline server_main.k -O2 -o "$ROOT/build/kchat-server"
fi
[ -f "$ROOT/build/wallet/ethers.js" ] || python3 -B "$ROOT/scripts/prepare_wallet.py"

TMP_DB="$TRACE_DIR/$RUN_ID/bombadil.db"
PORT_BASE="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); p=s.getsockname()[1]; s.close(); print(p if p < 60000 else 19100)')"
CONN_PORT="$PORT_BASE"
API_PORT=$((PORT_BASE + 1))
ADMIN_PORT=$((PORT_BASE + 2))

KCHAT_ADMIN_INITIAL_PASSWORD="BombadilAdmin2026!" \
  "$ROOT/build/kchat-server" reset-admin --db "$TMP_DB"

"$ROOT/build/kchat-server" connect --host 127.0.0.1 --port "$CONN_PORT" --gateway-port "$CONN_PORT" --db "$TMP_DB" \
  > "$TRACE_DIR/$RUN_ID/connect.log" 2>&1 &
PID_CONN=$!
KCHAT_RADAR_AUTOSYNC=0 "$ROOT/build/kchat-server" api --host 127.0.0.1 --port "$API_PORT" --ws-port "$CONN_PORT" --db "$TMP_DB" \
  > "$TRACE_DIR/$RUN_ID/api.log" 2>&1 &
PID_API=$!
"$ROOT/build/kchat-server" admin --host 127.0.0.1 --port "$ADMIN_PORT" --api-url "http://127.0.0.1:$API_PORT" --ws-port "$CONN_PORT" --db "$TMP_DB" \
  > "$TRACE_DIR/$RUN_ID/admin.log" 2>&1 &
PID_ADMIN=$!
cleanup() {
  kill "$PID_ADMIN" "$PID_API" "$PID_CONN" 2>/dev/null || true
  wait "$PID_ADMIN" "$PID_API" "$PID_CONN" 2>/dev/null || true
}
trap cleanup EXIT

for _ in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${ADMIN_PORT}/admin" >/dev/null 2>&1; then break; fi
  sleep 0.25
done
curl -fsS "http://127.0.0.1:${ADMIN_PORT}/admin" >/dev/null

echo "[bombadil-e2e] 4/4 Running Bombadil Browser Fuzzing on live Admin Console & Wallet Console..."
"$BOMBADIL_BIN" browser fuzz \
  --headless \
  --no-screenshots \
  --time-limit-fuzz 15s \
  --time-limit-run 8s \
  --exit-on-violation \
  --output-path "$TRACE_DIR/$RUN_ID/admin-fuzz.bin" \
  "http://127.0.0.1:${ADMIN_PORT}/admin" \
  "$ROOT/tests/bombadil/kchat-admin.spec.ts"

CHAL_JSON="$(curl -fsS -X POST "http://127.0.0.1:${CONN_PORT}/kchat/v1/auth/wallet/challenge" \
  -H 'Content-Type: application/json' \
  -H 'x-kchat-app: kchat' \
  -d '{}')"
CHAL_ID="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("data",{}).get("challenge_id","") or d.get("challenge_id",""))' "$CHAL_JSON")"
test -n "$CHAL_ID"
WALLET_URL="http://127.0.0.1:${CONN_PORT}/kchat/v1/auth/wallet/connect?id=${CHAL_ID}"
curl -fsS "$WALLET_URL" >/dev/null

"$BOMBADIL_BIN" browser fuzz \
  --headless \
  --no-screenshots \
  --time-limit-fuzz 15s \
  --time-limit-run 8s \
  --exit-on-violation \
  --output-path "$TRACE_DIR/$RUN_ID/wallet-fuzz.bin" \
  "$WALLET_URL" \
  "$ROOT/tests/bombadil/kchat-wallet.spec.ts"

echo "[bombadil-e2e] ALL 3 BOMBADIL E2E CAMPAIGNS PASSED! Traces in $TRACE_DIR/$RUN_ID"
