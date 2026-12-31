----------------------- MODULE KChatPushDelivery -----------------------
EXTENDS Naturals
CONSTANT Fault
\* One committed message, one device registration. Two broker executions
\* can overlap after a crash, timeout, or lease expiry. The model covers
\* local dispatch decisions, not delivery guarantees inside the provider.
VARIABLES phase, attempts, active, online, invalidDispatch, staleCompletion
vars == <<phase, attempts, active, online, invalidDispatch, staleCompletion>>
final == {"delivered","dead","suppressed"}

Init == /\ phase = "queued"
        /\ attempts = 0
        /\ active = TRUE /\ online = FALSE
        /\ invalidDispatch = FALSE /\ staleCompletion = FALSE

Claim == /\ phase \in {"queued","expired"}
         /\ IF attempts < 5 \/ (Fault = 1 /\ attempts = 5)
            THEN /\ phase' = "claimed" /\ attempts' = attempts + 1
            ELSE /\ phase' = "dead" /\ attempts' = attempts
         /\ UNCHANGED <<active, online, invalidDispatch, staleCompletion>>

Change == /\ phase \notin final
          /\ (\/ /\ active /\ active' = FALSE /\ UNCHANGED online
              \/ /\ ~online /\ online' = TRUE /\ UNCHANGED active)
          /\ UNCHANGED <<phase, attempts, invalidDispatch, staleCompletion>>

Dispatch == /\ phase = "claimed"
            /\ LET eligible == active /\ ~online
                   send == eligible \/ Fault = 2
               IN /\ phase' = IF send THEN "sending" ELSE "suppressed"
                  /\ invalidDispatch' = (invalidDispatch \/ (send /\ ~eligible))
            /\ UNCHANGED <<attempts, active, online, staleCompletion>>

Expire == /\ phase \in {"claimed","sending"} /\ phase' = "expired"
          /\ UNCHANGED <<attempts, active, online, invalidDispatch, staleCompletion>>

Complete == /\ phase = "sending"
            /\ phase' \in (IF attempts < 5 THEN {"delivered","dead","queued"}
                           ELSE {"delivered","dead"})
            /\ UNCHANGED <<attempts, active, online, invalidDispatch, staleCompletion>>

LateAck == /\ attempts > 1 /\ phase \in {"claimed","sending"}
           /\ Fault = 3
           /\ phase' = "delivered" /\ staleCompletion' = TRUE
           /\ UNCHANGED <<attempts, active, online, invalidDispatch>>

Progress == Claim \/ Dispatch \/ Expire \/ Complete
Next == Progress \/ Change \/ LateAck \/ (phase \in final /\ UNCHANGED vars)
Spec == Init /\ [][Next]_vars /\ (Fault = 4 \/ WF_vars(Progress))

AttemptBound == attempts <= 5
EligibleDispatch == ~invalidDispatch
CurrentLease == ~staleCompletion
Terminates == <>(phase \in final)
==========================================================================
