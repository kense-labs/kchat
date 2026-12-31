---------------------- MODULE KChatPluginDispatch ----------------------
EXTENDS Naturals
CONSTANT Fault
VARIABLES outboxState, attempts, wsBlocked, botReplySent, botSelfEcho, cardsDelivered

\* Outbox states match server/domain/types.k:
\* 0 = UNUSED, 1 = PENDING, 2 = PROCESSING, 3 = DELIVERED, 4 = DEAD
MaxAttempts == 3
Events == {1, 2}

Init == /\ outboxState = [e \in Events |-> 0]
        /\ attempts = [e \in Events |-> 0]
        /\ wsBlocked = FALSE
        /\ botReplySent = [e \in Events |-> FALSE]
        /\ botSelfEcho = FALSE
        /\ cardsDelivered = 0

\* User publishes plugin command message; WS reactor persists & enqueues outbox row non-blockingly.
UserPublish(e) ==
    /\ outboxState[e] = 0
    /\ outboxState' = [outboxState EXCEPT ![e] = 1]
    /\ wsBlocked' = IF Fault = 1 THEN TRUE ELSE wsBlocked
    /\ UNCHANGED <<attempts, botReplySent, botSelfEcho, cardsDelivered>>

\* Broker claims a pending outbox row (status 0 -> 1 in SQLite).
BrokerClaim(e) ==
    /\ outboxState[e] = 1
    /\ outboxState' = [outboxState EXCEPT ![e] = 2]
    /\ UNCHANGED <<attempts, wsBlocked, botReplySent, botSelfEcho, cardsDelivered>>

\* Broker delivers event to registered plugin and posts kchat:card reply as plugin-bot.
\* Bot card messages are filtered out by enqueue_matching_plugin_events (no self-echo).
BrokerDeliverOk(e) ==
    /\ outboxState[e] = 2
    /\ cardsDelivered < 4
    /\ outboxState' = [outboxState EXCEPT ![e] = IF Fault = 4 THEN 1 ELSE 3]
    /\ botReplySent' = [botReplySent EXCEPT ![e] = TRUE]
    /\ cardsDelivered' = cardsDelivered + 1
    /\ botSelfEcho' = IF Fault = 2 THEN TRUE ELSE botSelfEcho
    /\ UNCHANGED <<attempts, wsBlocked>>

\* Broker encounters transient failure; retries up to MaxAttempts then transitions to DEAD.
BrokerDeliverFail(e) ==
    /\ outboxState[e] = 2
    /\ attempts[e] <= MaxAttempts
    /\ LET nextAtt == attempts[e] + 1 IN
       /\ attempts' = [attempts EXCEPT ![e] = nextAtt]
       /\ outboxState' = [outboxState EXCEPT ![e] =
            IF nextAtt >= MaxAttempts /\ Fault /= 3 THEN 4 ELSE 1]
    /\ UNCHANGED <<wsBlocked, botReplySent, botSelfEcho, cardsDelivered>>

vars == <<outboxState, attempts, wsBlocked, botReplySent, botSelfEcho, cardsDelivered>>

Terminal ==
    /\ ( (\A e \in Events : outboxState[e] \in {3, 4})
         \/ (\E e \in Events : attempts[e] > MaxAttempts)
         \/ cardsDelivered >= 4 )
    /\ UNCHANGED vars

Next ==
    \/ Terminal
    \/ \E e \in Events :
        \/ UserPublish(e)
        \/ BrokerClaim(e)
        \/ BrokerDeliverOk(e)
        \/ BrokerDeliverFail(e)

Spec == Init /\ [][Next]_vars /\ WF_vars(Next)

ReactorNonBlocking == ~wsBlocked
NoBotSelfEcho == ~botSelfEcho
BoundedRetries == \A e \in Events : attempts[e] <= MaxAttempts
CardDeliveryAtMostOnce == \A e \in Events : botReplySent[e] => outboxState[e] = 3
========================================================================
