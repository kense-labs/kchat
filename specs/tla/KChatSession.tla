------------------------- MODULE KChatSession -------------------------
EXTENDS Naturals
CONSTANT Fault
VARIABLES active, revoked, expired, wsOpen, badRevoked, badExpired, outbox, storedCount

Sessions == {1, 2}
Uids == {1, 2}

Init == /\ active = {}
        /\ revoked = {}
        /\ expired = {}
        /\ wsOpen = {}
        /\ badRevoked = FALSE
        /\ badExpired = FALSE
        /\ outbox = {}
        /\ storedCount = [u \in Uids |-> 0]

Login(s) ==
    /\ s \notin active
    /\ s \notin revoked
    /\ s \notin expired
    /\ active' = active \cup {s}
    /\ wsOpen' = wsOpen \cup {s}
    /\ UNCHANGED <<revoked, expired, badRevoked, badExpired, outbox, storedCount>>

Revoke(s) ==
    /\ s \in active
    /\ active' = active \ {s}
    /\ revoked' = revoked \cup {s}
    /\ wsOpen' = IF Fault = 1 THEN wsOpen ELSE wsOpen \ {s}
    /\ UNCHANGED <<expired, badRevoked, badExpired, outbox, storedCount>>

Expire(s) ==
    /\ s \in active
    /\ active' = active \ {s}
    /\ expired' = expired \cup {s}
    /\ wsOpen' = IF Fault = 2 THEN wsOpen ELSE wsOpen \ {s}
    /\ UNCHANGED <<revoked, badRevoked, badExpired, outbox, storedCount>>

Request(s) ==
    /\ (s \in active \/ (Fault = 1 /\ s \in revoked) \/ (Fault = 2 /\ s \in expired))
    /\ badRevoked' = (badRevoked \/ (s \in revoked))
    /\ badExpired' = (badExpired \/ (s \in expired))
    /\ UNCHANGED <<active, revoked, expired, wsOpen, outbox, storedCount>>

EnqueueOutbox(u) ==
    /\ u \notin outbox
    /\ storedCount[u] = 0
    /\ outbox' = outbox \cup {u}
    /\ UNCHANGED <<active, revoked, expired, wsOpen, badRevoked, badExpired, storedCount>>

DeliverNoAck(u) ==
    /\ u \in outbox
    /\ storedCount[u] = 0
    /\ storedCount' = [storedCount EXCEPT ![u] = 1]
    /\ UNCHANGED <<active, revoked, expired, wsOpen, badRevoked, badExpired, outbox>>

FlushOutbox(u) ==
    /\ u \in outbox
    /\ storedCount' = IF storedCount[u] = 0 \/ (Fault = 3 /\ storedCount[u] < 2)
                      THEN [storedCount EXCEPT ![u] = @ + 1]
                      ELSE storedCount
    /\ outbox' = outbox \ {u}
    /\ UNCHANGED <<active, revoked, expired, wsOpen, badRevoked, badExpired>>

Idle ==
    /\ active = {}
    /\ outbox = {}
    /\ UNCHANGED <<active, revoked, expired, wsOpen, badRevoked, badExpired, outbox, storedCount>>

Next == (\E s \in Sessions : Login(s) \/ Revoke(s) \/ Expire(s) \/ Request(s)) \/
        (\E u \in Uids : EnqueueOutbox(u) \/ DeliverNoAck(u) \/ FlushOutbox(u)) \/
        Idle

RevokedTokenRejected == ~badRevoked /\ (wsOpen \cap revoked = {})
ExpiredTokenRejected == ~badExpired /\ (wsOpen \cap expired = {})
OutboxIdempotentDelivery == \A u \in Uids : storedCount[u] <= 1
===========================================================================
