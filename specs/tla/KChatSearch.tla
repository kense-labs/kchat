------------------------- MODULE KChatSearch -------------------------
EXTENDS Naturals
CONSTANT Fault
VARIABLES query, pending, hit, locating, visible, opened
vars == <<query, pending, hit, locating, visible, opened>>

Init == /\ query = 1 /\ pending = {} /\ hit = 0
        /\ locating = 0 /\ visible = TRUE /\ opened = 0

\* A filter change retires the active tag even when older replies are in flight.
Change == /\ query < 3 /\ query' = query+1
          /\ hit' = 0 /\ opened' = 0
          /\ UNCHANGED <<pending, locating, visible>>
Send == /\ query \notin pending /\ opened = 0
        /\ pending' = pending \cup {query}
        /\ UNCHANGED <<query, hit, locating, visible, opened>>
Reply(q) == /\ q \in pending
            /\ pending' = pending \ {q}
            /\ hit' = IF visible /\ (q = query \/ Fault = 1) THEN q ELSE hit
            /\ UNCHANGED <<query, locating, visible, opened>>
Select == /\ hit = query /\ locating = 0 /\ opened = 0
          /\ locating' = query
          /\ UNCHANGED <<query, pending, hit, visible, opened>>
\* A hit may have disappeared between returning the summary and fetching context.
Hide == /\ visible /\ opened = 0 /\ visible' = FALSE
        /\ UNCHANGED <<query, pending, hit, locating, opened>>
Context == /\ locating # 0 /\ locating' = 0
           /\ opened' = IF locating = query /\ (visible \/ Fault = 2) THEN locating ELSE 0
           /\ UNCHANGED <<query, pending, hit, visible>>
Close == /\ opened # 0 /\ opened' = 0
         /\ UNCHANGED <<query, pending, hit, locating, visible>>

Next == Change \/ Send \/ (\E q \in pending : Reply(q)) \/ Select \/ Hide \/ Context \/ Close
LatestFilter == hit \in {0,query} /\ opened \in {0,query}
VisibleContext == opened # 0 => visible
=====================================================================
