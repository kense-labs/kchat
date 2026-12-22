-------------------------- MODULE KChatRotation --------------------------
EXTENDS Naturals, FiniteSets
CONSTANT Fault
VARIABLES pending, state, version, winners, sockets, stale, inactive, lateWrite
vars == <<pending, state, version, winners, sockets, stale, inactive, lateWrite>>

\* Concurrent refresh requests have both authenticated with version 0.
\* Version i names the new token proposed by request i.
Requests == {1, 2}
Withdrawals == {"revoked", "expired", "missing"}
Init == /\ pending = Requests
        /\ state = "live"
        /\ version = 0
        /\ winners = {}
        /\ sockets = {0}
        /\ stale = FALSE /\ inactive = FALSE /\ lateWrite = FALSE

\* The connect reactor completes the write and kicks old sockets before
\* dispatching the next operation. No response is issued before commit.
Complete(i) ==
    LET success == (state = "live" \/ Fault = 5) /\ (version = 0 \/ Fault = 2)
    IN /\ i \in pending
       /\ ~(Fault = 6 /\ i = 2)
       /\ pending' = pending \ {i}
       /\ version' = IF success THEN i ELSE version
       /\ winners' = IF success THEN winners \cup {i} ELSE winners
       /\ sockets' = IF success /\ Fault # 4 THEN {} ELSE sockets
       /\ lateWrite' = (lateWrite \/ (success /\ state # "live"))
       /\ UNCHANGED <<state, stale, inactive>>

\* A new HTTP, navigation or WS request can present any issued credential.
Check(v) ==
    /\ v \in ({0} \cup winners)
    /\ (v = version \/ Fault = 1)
    /\ (state = "live" \/ (Fault = 3 /\ state = "missing"))
    /\ stale' = (stale \/ (v # version))
    /\ inactive' = (inactive \/ (state # "live"))
    /\ UNCHANGED <<pending, state, version, winners, sockets, lateWrite>>

Reconnect ==
    /\ state = "live"
    /\ sockets' = {version}
    /\ UNCHANGED <<pending, state, version, winners, stale, inactive, lateWrite>>

Withdraw(reason) ==
    /\ state = "live"
    /\ state' = reason
    /\ sockets' = IF reason = "missing" THEN sockets ELSE {}
    /\ UNCHANGED <<pending, version, winners, stale, inactive, lateWrite>>

Next == (\E i \in Requests : Complete(i)) \/
        (\E v \in ({0} \cup winners) : Check(v)) \/
        (\E reason \in Withdrawals : Withdraw(reason)) \/
        Reconnect \/ UNCHANGED vars

Spec == Init /\ [][Next]_vars /\ (\A i \in Requests : WF_vars(Complete(i)))
StaleTokenRejected == ~stale
OneRefreshWins == Cardinality(winners) <= 1
InactiveTokenRejected == ~inactive
SocketVersionCurrent == sockets \subseteq {version}
NoLateWrite == ~lateWrite
RefreshTerminates == <>(pending = {})
=========================================================================
