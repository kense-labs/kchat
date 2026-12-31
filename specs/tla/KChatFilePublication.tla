---------------------- MODULE KChatFilePublication ----------------------
EXTENDS Naturals, FiniteSets
CONSTANT Fault
\* A single ID is global. Writers 1 and 2 have the same owner and bytes.
\* Writer 3 has a different fingerprint. Store and database commits can
\* be separated by a crash. The model assumes eventual storage availability
\* and a retry of the original request, not a background repair service.
VARIABLES phase, reserved, stored, allowed, winners, partial, replaced
vars == <<phase, reserved, stored, allowed, winners, partial, replaced>>
Writers == 1..3
Fingerprint(i) == IF i = 3 THEN 2 ELSE 1

Init == /\ phase = "absent"
        /\ reserved = 0 /\ stored = 0
        /\ allowed = {} /\ winners = {}
        /\ partial = FALSE /\ replaced = FALSE

Reserve(i) ==
    /\ phase = "absent"
    /\ phase' = "pending"
    /\ reserved' = Fingerprint(i)
    /\ allowed' = {i}
    /\ UNCHANGED <<stored, winners, partial, replaced>>

Resume(i) ==
    /\ phase = "pending" /\ Fingerprint(i) = reserved
    /\ allowed' = allowed \cup {i}
    /\ UNCHANGED <<phase, reserved, stored, winners, partial, replaced>>

Store(i) ==
    /\ i \in allowed
    /\ stored = 0 \/ Fault = 1
    /\ stored' = Fingerprint(i)
    /\ replaced' = (replaced \/ stored # 0)
    /\ UNCHANGED <<phase, reserved, allowed, winners, partial>>

Crash(i) ==
    /\ i \in allowed
    /\ allowed' = allowed \ {i}
    /\ UNCHANGED <<phase, reserved, stored, winners, partial, replaced>>

Publish(i) ==
    /\ i \in allowed
    /\ phase = "pending" \/ Fault = 2
    /\ stored = reserved /\ stored # 0
    /\ phase' = "ready"
    /\ winners' = winners \cup {i}
    /\ UNCHANGED <<reserved, stored, allowed, partial, replaced>>

Read ==
    /\ phase = "ready" \/ (Fault = 3 /\ phase = "pending")
    /\ partial' = (partial \/ phase # "ready" \/ stored # reserved)
    /\ UNCHANGED <<phase, reserved, stored, allowed, winners, replaced>>

\* Once failures subside, repeated executions of the matching request can
\* put missing bytes or verify the already-written immutable object.
Obtain == /\ phase = "pending" /\ allowed = {}
          /\ \E i \in Writers: Resume(i)
Write == /\ phase = "pending" /\ stored = 0
         /\ \E i \in Writers: Store(i)
Commit == /\ phase = "pending"
          /\ \E i \in Writers: Publish(i)

Next == \/ Read
        \/ \E i \in Writers: Reserve(i) \/ Resume(i) \/ Store(i) \/ Crash(i) \/ Publish(i)
Spec == Init /\ [][Next]_vars
        /\ (Fault = 4 \/ (WF_vars(Obtain) /\ SF_vars(Write) /\ SF_vars(Commit)))
ImmutableObject == ~replaced
SingleWinner == Cardinality(winners) <= 1
ReadyOnly == ~partial /\ (phase = "ready" => stored = reserved /\ stored # 0)
Recovery == (phase = "pending") ~> (phase = "ready")
=============================================================================
