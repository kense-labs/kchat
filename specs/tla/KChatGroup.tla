-------------------------- MODULE KChatGroup --------------------------
EXTENDS Naturals
CONSTANT Fault
VARIABLES members, inbox, admins, owner, muted, invalidWrite, invalidInvite, invalidMute
Users == {1, 2, 3, 4}

Init == /\ members = {1, 2}
        /\ inbox = members
        /\ admins = {}
        /\ owner = 1
        /\ muted = {}
        /\ invalidWrite = FALSE
        /\ invalidInvite = FALSE
        /\ invalidMute = FALSE

Invite(actor, batch, valid) ==
    /\ batch \subseteq (Users \ members)
    /\ batch # {}
    /\ actor \in members \/ Fault = 2
    /\ members' = IF valid \/ Fault = 1 THEN members \cup batch ELSE members
    /\ inbox' = IF valid THEN inbox \cup batch ELSE inbox
    /\ invalidInvite' = (invalidInvite \/ (valid /\ actor \notin members))
    /\ UNCHANGED <<admins, owner, muted, invalidWrite, invalidMute>>

Delegate(u) ==
    /\ u \in (members \ {owner})
    /\ admins' = IF u \in admins THEN admins \ {u} ELSE admins \cup {u}
    /\ UNCHANGED <<members, inbox, owner, muted, invalidWrite, invalidInvite, invalidMute>>

TransferOwner(u) ==
    /\ u \in (members \ {owner})
    /\ owner' = u
    /\ admins' = admins \ {u}
    /\ muted' = IF Fault = 6 THEN muted ELSE muted \ {u}
    /\ UNCHANGED <<members, inbox, invalidWrite, invalidInvite, invalidMute>>

SetMute(actor, target, muteOn) ==
    /\ actor \in (admins \cup {owner})
    /\ target \in members
    /\ IF muteOn THEN
           /\ (target # owner \/ Fault = 6)
           /\ ((actor = owner \/ (target # owner /\ target \notin admins)) \/ Fault = 7)
           /\ muted' = muted \cup {target}
           /\ invalidMute' = (invalidMute \/ (actor # owner /\ (target = owner \/ target \in admins)))
       ELSE
           /\ muted' = muted \ {target}
           /\ invalidMute' = invalidMute
    /\ UNCHANGED <<members, inbox, admins, owner, invalidWrite, invalidInvite>>

Leave(u) ==
    /\ u \in members
    /\ u # owner \/ Fault = 4
    /\ members' = members \ {u}
    /\ inbox' = inbox \ {u}
    /\ admins' = IF Fault = 5 THEN admins ELSE admins \ {u}
    /\ muted' = muted \ {u}
    /\ UNCHANGED <<owner, invalidWrite, invalidInvite, invalidMute>>

Notice(u) ==
    /\ u \in (admins \cup {owner}) \/ Fault = 3
    /\ invalidWrite' = (invalidWrite \/ (u # owner /\ u \notin admins))
    /\ UNCHANGED <<members, inbox, admins, owner, muted, invalidInvite, invalidMute>>

Next == \E u \in Users :
          Delegate(u) \/ TransferOwner(u) \/ Notice(u) \/ Leave(u) \/
          (\E target \in Users, muteOn \in BOOLEAN : SetMute(u, target, muteOn)) \/
          (\E batch \in SUBSET Users, valid \in BOOLEAN : Invite(u, batch, valid))
OwnerPresent == owner \in members
ActiveAdmins == admins \subseteq members
AtomicEnrollment == members = inbox
MembersInvite == ~invalidInvite
NoticeAuthority == ~invalidWrite
OwnerNeverMuted == owner \notin muted
MuteHierarchy == ~invalidMute
===========================================================================
