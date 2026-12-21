#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../specs/tla"
jar="${TLA2TOOLS_JAR:-$HOME/.cache/model-check-design/tla2tools-1.7.4.jar}"
JAVA_BIN="${JAVA_BIN:-}"
if [ -z "$JAVA_BIN" ] || ! "$JAVA_BIN" -version >/dev/null 2>&1; then
    JAVA_BIN=""
    for cand in "$(command -v java || true)" /opt/homebrew/opt/openjdk@21/bin/java /opt/homebrew/opt/openjdk/bin/java /usr/local/opt/openjdk@21/bin/java; do
        if [ -n "$cand" ] && [ -x "$cand" ] && "$cand" -version >/dev/null 2>&1; then
            JAVA_BIN="$cand"
            break
        fi
    done
fi
if [ -z "$JAVA_BIN" ]; then
    echo "ERROR: java not found (install openjdk@21 or set JAVA_BIN)" >&2
    exit 1
fi
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
model=KChatHistory
run_model() {
    "$JAVA_BIN" -XX:+UseParallelGC -cp "$jar" tlc2.TLC -workers 1 -metadir "$work/states-$model-$1" -config "$2" "$model"
}
run_model 0 KChatHistory.cfg
check_counterexample() {
    sed "s/Fault = 0/Fault = $1/" "$model.cfg" >"$work/fault.cfg"
    if run_model "$1" "$work/fault.cfg" >"$work/output" 2>&1 ||
       ! grep -q "Invariant $2 is violated" "$work/output"; then
        cat "$work/output"
        exit 1
    fi
    echo "PASS counterexample $2"
}
check_counterexample 1 PersonalHistory
check_counterexample 2 CurrentView
model=KChatGroup
run_model 0 KChatGroup.cfg
check_counterexample 1 AtomicEnrollment
check_counterexample 2 MembersInvite
check_counterexample 3 NoticeAuthority
check_counterexample 4 OwnerPresent
check_counterexample 5 ActiveAdmins
check_counterexample 6 OwnerNeverMuted
check_counterexample 7 MuteHierarchy
model=KChatContacts
run_model 0 KChatContacts.cfg
check_counterexample 1 RecipientConsent
check_counterexample 2 MutualContacts
check_counterexample 3 PrivateNotes
model=KChatSearch
run_model 0 KChatSearch.cfg
check_counterexample 1 LatestFilter
check_counterexample 2 VisibleContext
model=KChatSession
run_model 0 KChatSession.cfg
check_counterexample 1 RevokedTokenRejected
check_counterexample 2 ExpiredTokenRejected
check_counterexample 3 OutboxIdempotentDelivery
