-------------------------- MODULE KChatHistory --------------------------
EXTENDS Naturals
CONSTANT Fault
VARIABLES last, through, visible, epoch, request, applied
vars == <<last, through, visible, epoch, request, applied>>
Users == {1, 2}

Init == /\ last = 0
        /\ through = [u \in Users |-> 0]
        /\ visible = [u \in Users |-> {}]
        /\ epoch = 1 /\ request = 0 /\ applied = 0

Publish == /\ last < 3
           /\ last' = last + 1
           /\ visible' = [u \in Users |-> visible[u] \cup {last + 1}]
           /\ UNCHANGED <<through, epoch, request, applied>>

\* Compare the storage cursor to a separate specification of each user's inbox.
Clear(u) == /\ through' = [v \in Users |-> IF v = u \/ Fault = 1 THEN last ELSE through[v]]
            /\ visible' = [visible EXCEPT ![u] = {}]
            /\ UNCHANGED <<last, epoch, request, applied>>

Load == /\ request = 0 /\ request' = epoch
        /\ UNCHANGED <<last, through, visible, epoch, applied>>
Switch == /\ epoch < 3 /\ epoch' = epoch + 1 /\ applied' = 0
          /\ UNCHANGED <<last, through, visible, request>>
Reply == /\ request > 0 /\ request' = 0
         /\ applied' = IF request = epoch \/ Fault = 2 THEN request ELSE applied
         /\ UNCHANGED <<last, through, visible, epoch>>

Next == Publish \/ (\E u \in Users : Clear(u)) \/ Load \/ Switch \/ Reply
PersonalHistory == \A u \in Users : visible[u] = (through[u] + 1)..last
CurrentView == applied = 0 \/ applied = epoch
=============================================================================
