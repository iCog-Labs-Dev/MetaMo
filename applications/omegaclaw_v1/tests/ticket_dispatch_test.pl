:- ensure_loaded('../host/ticket_dispatch.pl').
:- ensure_loaded('../../../../src/parser.pl').
:- use_module(library(plunit)).
:- dynamic test_policy/1, test_revision/1, test_effect/1.

test_snapshot(context(R)) :- test_revision(R).
test_resolve(work, [read, Path], operation(read, Path)) :- string(Path).
test_resolve(work, [switch, Target], operation(switch, Target)) :- string(Target).
test_gate(_, _, _, ['GateDecision', Admission, Reason]) :-
    test_policy(P), (P == allow -> Admission='Admitted', Reason='Feasible';
    Admission='Rejected', Reason='PermissionDenied').
test_execute(Op, _, done) :- assertz(test_effect(Op)).
setup_dispatch :-
    retractall(test_policy(_)), assertz(test_policy(allow)),
    retractall(test_revision(_)), assertz(test_revision(1)),
    retractall(test_effect(_)),
    oc_dispatch_configure(test_snapshot, test_resolve, test_gate, test_execute).
revoke :- retractall(test_policy(_)), assertz(test_policy(deny)).
advance :- retractall(test_revision(_)), assertz(test_revision(2)).
test_gate_bad(_,_,_,unexpected).
test_execute_partial(Op,_,_) :- assertz(test_effect(Op)), throw(partial_failure).
test_gate_locked(I,C,O,R) :-
    thread_self(Self), mutex_property(omegaclaw_dispatch,status(locked(Self,_))),
    test_gate(I,C,O,R).
test_execute_locked(Op,C,R) :-
    thread_self(Self), mutex_property(omegaclaw_dispatch,status(locked(Self,_))),
    test_execute(Op,C,R).
test_gate_paused(Queue, I,C,O,R) :-
    test_gate(I,C,O,R), thread_send_message(Queue,checked),
    thread_get_message(Queue,continue,[timeout(3)]).

% Substitute only the random ID, retaining the production ticket's type and
% captured intent/revision/context. Numeric-looking prefixes must be tested
% deterministically rather than waiting for the UUID generator to produce one.
test_uuid_ticket(RawId, Ticket) :-
    coreDispatchCapture(work, Original), Original=['DispatchTicket',Generated],
    (string(Generated) -> atom_string(RawId, Id); Id=RawId),
    retract(oc_dispatch_ticket(Original,Intent,Epoch,Context)),
    Ticket=['DispatchTicket',Id],
    assertz(oc_dispatch_ticket(Ticket,Intent,Epoch,Context)).
test_ticket_roundtrip(Ticket, Parsed) :-
    once(swrite(Ticket, Text)), once(sread(Text, Parsed)).

:- begin_tests(dispatch, [setup(setup_dispatch)]).
test(ticket_id_is_string, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work, ['DispatchTicket',Id]), assertion(string(Id)).
test(uuid_roundtrip_and_replay,
     [setup(setup_dispatch),
      forall(member(Id, ['18e99999-1234-4567-89ab-123456789abc',
                        '12345678-1234-4567-89ab-123456789abc',
                        'abcdefab-1234-4567-89ab-123456789abc']))]) :-
    test_uuid_ticket(Id, Ticket), test_ticket_roundtrip(Ticket, Parsed),
    assertion(Parsed == Ticket),
    coreDispatch(Parsed,[read,"a"],R),
    assertion(R == ['DispatchResult','Executed','Feasible',done]),
    coreDispatch(Ticket,[read,"a"],Replay), assertion(Replay == R),
    coreDispatch(Parsed,[read,"b"],Conflict),
    assertion(Conflict == ['DispatchResult','Blocked','ConflictingReplay',none]),
    findall(E,test_effect(E),Effects), assertion(Effects == [operation(read,"a")]).
test(uuid_roundtrip_stale, [setup(setup_dispatch)]) :-
    test_uuid_ticket('18e99999-1234-4567-89ab-123456789abc', Ticket),
    test_ticket_roundtrip(Ticket, Parsed), oc_dispatch_mutate(advance),
    coreDispatch(Parsed,[read,"a"],R),
    assertion(R == ['DispatchResult','Blocked','StaleSnapshot',none]),
    assertion(\+ test_effect(_)).
test(current, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work, T), coreDispatch(T, [read,"a"], R),
    assertion(R == ['DispatchResult','Executed','Feasible',done]),
    assertion(test_effect(operation(read,"a"))).
test(stale, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), advance, coreDispatch(T,[read,"a"],R),
    assertion(R == ['DispatchResult','Blocked','StaleSnapshot',none]),
    assertion(\+ test_effect(_)).
test(revoked_without_revision, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), revoke, coreDispatch(T,[read,"a"],R),
    assertion(R == ['DispatchResult','Blocked','PermissionDenied',none]),
    assertion(\+ test_effect(_)).
test(frame_mutation_revoked, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), revoke, coreDispatch(T,[switch,"frame-b"],R),
    assertion(R == ['DispatchResult','Blocked','PermissionDenied',none]),
    assertion(\+ test_effect(_)).
test(unsupported, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), coreDispatch(T,[eval,[shell,"bad"]],R),
    assertion(R == ['DispatchResult','Blocked','UnsupportedOperation',none]),
    assertion(\+ test_effect(_)).
test(replay, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), coreDispatch(T,[read,"a"],R), coreDispatch(T,[read,"a"],R2),
    assertion(R == R2), findall(E,test_effect(E),Es), assertion(Es == [operation(read,"a")]).
test(changed_command_replay, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), coreDispatch(T,[read,"a"],_), coreDispatch(T,[read,"b"],R),
    assertion(R == ['DispatchResult','Blocked','ConflictingReplay',none]),
    assertion(\+ test_effect(operation(read,"b"))).
test(stale_requires_new_decision, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), advance, coreDispatch(T,[read,"a"],_),
    coreDispatchCapture(work,Fresh), coreDispatch(Fresh,[read,"a"],R),
    assertion(R == ['DispatchResult','Executed','Feasible',done]).
test(blocked_replay_does_not_revive, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), revoke, coreDispatch(T,[read,"a"],R),
    retractall(test_policy(_)), assertz(test_policy(allow)), coreDispatch(T,[read,"a"],R2),
    assertion(R == R2), assertion(\+ test_effect(_)).
test(new_session, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), setup_dispatch, coreDispatch(T,[read,"a"],R),
    assertion(R == ['DispatchResult','Blocked','UnknownDecision',none]).
test(mutation_epoch, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), oc_dispatch_mutate(true), coreDispatch(T,[read,"a"],R),
    assertion(R == ['DispatchResult','Blocked','StaleSnapshot',none]).
test(execution_invalidates_other_ticket, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,A), coreDispatchCapture(work,B), coreDispatch(A,[read,"a"],_),
    coreDispatch(B,[switch,"frame-b"],R),
    assertion(R == ['DispatchResult','Blocked','StaleSnapshot',none]).
test(check_and_invocation_share_lock, [setup(setup_dispatch)]) :-
    oc_dispatch_configure(test_snapshot,test_resolve,test_gate_locked,test_execute_locked),
    coreDispatchCapture(work,T), coreDispatch(T,[read,"a"],R),
    assertion(R == ['DispatchResult','Executed','Feasible',done]).
test(invalid_gate, [setup(setup_dispatch)]) :-
    oc_dispatch_configure(test_snapshot,test_resolve,test_gate_bad,test_execute),
    coreDispatchCapture(work,T), coreDispatch(T,[read,"a"],R),
    assertion(R == ['DispatchResult','Blocked','InvalidPolicyDecision',none]),
    assertion(\+ test_effect(_)).
test(partial_failure_not_reported_blocked_or_retried, [setup(setup_dispatch)]) :-
    oc_dispatch_configure(test_snapshot,test_resolve,test_gate,test_execute_partial),
    coreDispatchCapture(work,T), coreDispatch(T,[read,"a"],R), coreDispatch(T,[read,"a"],R2),
    assertion(R == ['DispatchResult','Unobserved','ExecutionUncertain',none]),
    assertion(R2 == R), findall(E,test_effect(E),Es), assertion(Es == [operation(read,"a")]).
test(missing_configuration_cannot_eval, [setup(setup_dispatch)]) :-
    coreDispatchCapture(work,T), retractall(user:oc_dispatch_hooks(_,_,_,_)),
    coreDispatchCommand(T,[read,"a"],R),
    assertion(R == ['DispatchResult','Blocked','MissingPolicyContext',none]),
    assertion(\+ test_effect(_)).
test(policy_writer_serialized_with_start, [setup(setup_dispatch)]) :-
    message_queue_create(Q),
    oc_dispatch_configure(test_snapshot,test_resolve,test_gate_paused(Q),test_execute),
    coreDispatchCapture(work,T),
    thread_create((coreDispatch(T,[read,"a"],R),thread_send_message(Q,result(R))),D,[]),
    thread_get_message(Q,checked,[timeout(3)]),
    thread_create((thread_send_message(Q,attempting),oc_dispatch_mutate(revoke),
                   thread_send_message(Q,changed)),W,[]),
    thread_get_message(Q,attempting,[timeout(3)]),
    assertion(\+ thread_get_message(Q,changed,[timeout(0)])),
    thread_send_message(Q,continue),
    thread_get_message(Q,result(Result),[timeout(3)]),
    assertion(Result == ['DispatchResult','Executed','Feasible',done]),
    thread_get_message(Q,changed,[timeout(3)]),
    thread_join(D,true), thread_join(W,true), message_queue_destroy(Q).
:- end_tests(dispatch).
:- initialization((run_tests -> halt(0); halt(1)), main).
