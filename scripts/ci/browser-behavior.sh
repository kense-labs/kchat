#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
tool="${BOMBADIL:-tests/bombadil/node_modules/.bin/bombadil}"
if [[ ! -x "$tool" ]]; then tool=bombadil; fi
if ! command -v chrome-headless-shell >/dev/null && [[ -d "$HOME/.cache/bombadil-browsers" ]]; then
  shell=$(find "$HOME/.cache/bombadil-browsers" -type f -name chrome-headless-shell -print | head -1)
  if [[ -n "$shell" ]]; then export PATH="$(dirname "$shell"):$PATH"; fi
fi
port=${KACT_PORT:-10358}
python3 -B scripts/check_e2e_ports.py "$port"
mkdir -p build/checks
run=$(mktemp -d build/checks/browser.XXXXXXXX)
db=$(mktemp -d build/behavior-db.XXXXXXXX)
echo "Browser reports in $run"
KCHAT_ADMIN_INITIAL_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')" \
 KCHAT_STORAGE_DIR="$PWD/$db/objects" KCHAT_STORAGE_BACKEND=local KCHAT_DATABASE_URL="$db/test.db" \
 kact up --port "$port" --arg db_path="$db/test.db" >"$run/services.log" 2>&1 &
pid=$!
cleanup() {
  if kill -0 "$pid" 2>/dev/null; then kact down --port "$port" || kill "$pid"; fi
  wait "$pid" || true
  rm -r "$db"
}
trap cleanup EXIT
sleep 2
kill -0 "$pid"
kact wait --port "$port" --timeout 300
origin=http://127.0.0.1:9000
for page in admin wallet web; do
  url="$origin/admin/"
  if [[ "$page" == wallet ]]; then
    challenge=$(curl -fsS -H 'x-kchat-app: kchat' -H 'Content-Type: application/json' -d '{}' "$origin/kchat/v1/auth/wallet/challenge" |
      python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["challenge_id"])')
    url="$origin/kchat/v1/auth/wallet/connect?id=$challenge"
  elif [[ "$page" == web ]]; then
    url="$origin/"
  fi
  curl -fsS "$url" >/dev/null
  viewports="1024x768"
  if [[ "$page" == web ]]; then viewports="1440x900 1024x768 768x1024 390x844 430x932 320x568 844x390"; fi
  total=0
  for viewport in $viewports; do
    width="${viewport%x*}"
    height="${viewport#*x}"
    suffix="${width}x${height}"
    "$tool" browser test --headless --chrome-variant headless-shell --width "$width" --height "$height" --exit-on-violation --time-limit 12s --output-path "$run/$page-$suffix.trace" \
      "$url" "tests/bombadil/kchat-$page.spec.ts" >"$run/$page-$suffix.log" 2>&1 || { tail -14 "$run/$page-$suffix.log"; exit 1; }
    count=$(grep -c '^00:' "$run/$page-$suffix.log")
    [[ "$count" -gt 0 ]] || exit 1
    total=$((total + count))
  done
  echo "$page · $total actions"
done
python3 -B scripts/ci/check_web_authed.py "$origin"
