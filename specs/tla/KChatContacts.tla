------------------------ MODULE KChatContacts ------------------------
EXTENDS Naturals
CONSTANT Fault
VARIABLES sender, linked, consent, aliases, intended
Users == {1,2}

Init == /\ sender = 0
        /\ linked = {}
        /\ consent = FALSE
        /\ aliases = {}
        /\ intended = {}

Apply(u) ==
    /\ linked = {} /\ sender = 0
    /\ sender' = u
    /\ UNCHANGED <<linked, consent, aliases, intended>>

Decide(u, accept) ==
    /\ sender # 0 /\ (sender # u \/ Fault = 1)
    /\ sender' = 0
    /\ consent' = (accept /\ sender # u)
    /\ linked' = IF accept THEN (IF Fault = 2 THEN {u} ELSE Users) ELSE {}
    /\ UNCHANGED <<aliases, intended>>

Note(u) ==
    /\ u \in linked
    /\ intended' = intended \cup {u}
    /\ aliases' = IF Fault = 3 THEN Users ELSE aliases \cup {u}
    /\ UNCHANGED <<sender, linked, consent>>

Remove ==
    /\ linked # {}
    /\ sender' = 0
    /\ linked' = {}
    /\ consent' = FALSE
    /\ aliases' = {}
    /\ intended' = {}

Next == Remove \/ (\E u \in Users : Apply(u) \/ Note(u) \/ (\E ok \in BOOLEAN : Decide(u,ok)))
RecipientConsent == linked # {} => consent
MutualContacts == linked = {} \/ linked = Users
PrivateNotes == aliases = intended
======================================================================
