% Ticketed host dispatch: one ledger, epoch and mutex for MetaMo's checked
% execution. Hooks are trusted host code, never model data. All external
% state/policy writers must use oc_dispatch_mutate/1; the current MeTTa host runs
% its loop and handlers on one serialized interpreter. The host loop reaches this
% only through its dispatch callbacks (configureCoreLoopDispatch).
:- use_module(library(uuid)).
:- dynamic oc_dispatch_hooks/4, oc_dispatch_epoch/1, oc_dispatch_ticket/4,
           oc_dispatch_result/3, oc_dispatch_required/0, oc_dispatch_intent/1,
           oc_dispatch_guard/2, oc_dispatch_accounting/2,
           oc_dispatch_accounting_result/2.
:- meta_predicate oc_dispatch_mutate(0).

oc_dispatch_configure(Snapshot, Resolve, Gate, Execute) :-
    maplist(callable, [Snapshot,Resolve,Gate,Execute]),
    with_mutex(omegaclaw_dispatch,
      (retractall(oc_dispatch_hooks(_,_,_,_)),
       retractall(oc_dispatch_guard(_,_)),
       retractall(oc_dispatch_accounting(_,_)),
       retractall(oc_dispatch_accounting_result(_,_)),
       assertz(oc_dispatch_hooks(Snapshot,Resolve,Gate,Execute)),
       retractall(oc_dispatch_epoch(_)), assertz(oc_dispatch_epoch(0)),
       retractall(oc_dispatch_ticket(_,_,_,_)), retractall(oc_dispatch_result(_,_,_)),
       (oc_dispatch_required -> true; assertz(oc_dispatch_required)))).

oc_dispatch_advance :-
    (retract(oc_dispatch_epoch(N)) -> true; N=0), N1 is N+1,
    assertz(oc_dispatch_epoch(N1)).
oc_dispatch_mutate(Goal) :-
    with_mutex(omegaclaw_dispatch,
        setup_call_cleanup(true, once(Goal), oc_dispatch_advance)).

oc_dispatch_block(Reason, ['DispatchResult','Blocked',Reason,none]).
oc_dispatch_snapshot(Provider, Snapshot) :-
    findnsols(2, S, call(Provider,S), [Snapshot]), ground(Snapshot).

coreDispatchCapture(Intent, Ticket) :-
    with_mutex(omegaclaw_dispatch,
      (catch((ground(Intent), oc_dispatch_hooks(S,_,_,_),
              oc_dispatch_snapshot(S,Context)), _, fail)
       % Keep IDs as strings in both the ledger and wire representation.
       % Bare UUID atoms can overflow PeTTa's numeric parser (e.g. 18e99999-...).
       -> uuid(Uuid), atom_string(Uuid, Id),
          Ticket=['DispatchTicket',Id], oc_dispatch_epoch(Epoch),
          assertz(oc_dispatch_ticket(Ticket,Intent,Epoch,Context))
       ; Ticket=['DispatchUnavailable','MissingPolicyContext'])).

% Optional trusted transport guard. Lock order is Core dispatch, then transport;
% transport threads must never call into Core while holding their route lock.
% Keep the transport fixed across the final snapshot, gate and handler call.
oc_dispatch_configure_guard(Enter, Leave) :-
    maplist(callable, [Enter,Leave]),
    oc_dispatch_mutate((retractall(oc_dispatch_guard(_,_)),
                       assertz(oc_dispatch_guard(Enter,Leave)))).
oc_dispatch_no_guard(_).

% Example: an enabled host reserves before invocation and settles from Core results.
% Hooks run under the same dispatch/transport locks as the final policy checks.
oc_dispatch_configure_accounting(Reserve, Settle) :-
    maplist(callable,[Reserve,Settle]),
    oc_dispatch_mutate((retractall(oc_dispatch_accounting(_,_)),
                       assertz(oc_dispatch_accounting(Reserve,Settle)))).

% Example: unknown or malformed reservation decisions never start the handler.
oc_dispatch_reserve(Ticket, Operation, Command, Decision) :-
    (oc_dispatch_accounting(Reserve,_)
     -> (catch(once(call(Reserve,Ticket,Operation,Command,Value)),_,fail), ground(Value)
         -> Decision=Value
         ; Decision=['GateDecision','Rejected','BudgetReservationFailed'])
     ; Decision=['GateDecision','Admitted','Feasible']).

% Example: a failed settlement callback preserves the observed result and reservation.
% Keep a host diagnostic; model output never supplies settlement observations.
oc_dispatch_settle(Ticket, Operation, Command, Result) :-
    (oc_dispatch_accounting(_,Settle)
     -> (catch(once(call(Settle,Ticket,Operation,Command,Result,Value)),_,fail), ground(Value)
         -> Accounting=Value ; Accounting=['AccountingPending','SettlementUnavailable']),
        retractall(oc_dispatch_accounting_result(Ticket,_)),
        assertz(oc_dispatch_accounting_result(Ticket,Accounting))
     ; true).

% Example: only an admitted reservation reaches invocation; rejection is replayable.
oc_dispatch_start(Ticket, Operation, Execute, Command, Result) :-
    oc_dispatch_reserve(Ticket,Operation,Command,Decision),
    (Decision == ['GateDecision','Admitted','Feasible']
     -> oc_dispatch_invoke(Ticket,Operation,Execute,Command,Result)
     ; (Decision=['GateDecision','Rejected',Reason], atom(Reason)
         -> oc_dispatch_block(Reason,Result)
         ; oc_dispatch_block('InvalidBudgetDecision',Result)),
       assertz(oc_dispatch_result(Ticket,Command,Result))).

% Example: claim before invoking, publish the immutable outcome, then settle once.
oc_dispatch_invoke(Ticket, Operation, Execute, Command, Result) :-
    Pending=['DispatchResult','Unobserved','ExecutionUncertain',none],
    assertz(oc_dispatch_result(Ticket,Command,Pending)),
    (catch(once(call(Execute,Operation,Command,Value)),_,fail)
     -> Result=['DispatchResult','Executed','Feasible',Value] ; Result=Pending),
    retractall(oc_dispatch_result(Ticket,_,_)),
    assertz(oc_dispatch_result(Ticket,Command,Result)),
    oc_dispatch_settle(Ticket,Operation,Command,Result),
    oc_dispatch_advance.

oc_dispatch_enter_guard(Leave, Token, Ready) :-
    (oc_dispatch_guard(Enter, Exit)
     -> (catch(once(call(Enter, Acquired)),_,fail)
         -> Leave=Exit, Token=Acquired, Ready=true
         ; Leave=oc_dispatch_no_guard, Token=none, Ready=false)
     ; Leave=oc_dispatch_no_guard, Token=none, Ready=true).

coreDispatch(Ticket, Command, Result) :-
    with_mutex(omegaclaw_dispatch,
      setup_call_cleanup(oc_dispatch_enter_guard(Leave,Token,Ready),
        (Ready == true -> oc_dispatch_locked(Ticket,Command,Result)
         ; oc_dispatch_block('MissingPolicyContext',Result)),
        call(Leave,Token))).
oc_dispatch_locked(Ticket, Command, Result) :-
    ( \+ ground(Ticket-Command) -> oc_dispatch_block('InvalidDispatch',Result)
    ; oc_dispatch_result(Ticket,Prior,Recorded)
    -> (Command == Prior -> Result=Recorded; oc_dispatch_block('ConflictingReplay',Result))
    ; oc_dispatch_ticket(Ticket,Intent,Epoch,Context)
    -> oc_dispatch_check(Intent,Epoch,Context,Command,Checked),
       (Checked = admitted(Operation,Execute)
        -> oc_dispatch_start(Ticket,Operation,Execute,Command,Result)
        ; Result=Checked, assertz(oc_dispatch_result(Ticket,Command,Result)))
    ; oc_dispatch_block('UnknownDecision',Result)).

oc_dispatch_check(Intent,Epoch,Context,Command,Result) :-
    catch(oc_dispatch_check_current(Intent,Epoch,Context,Command,Result), _,
          oc_dispatch_block('PolicyEvaluationFailed',Result)).
oc_dispatch_check_current(Intent,Epoch,Context,Command,Result) :-
    (oc_dispatch_hooks(Snapshot,Resolve,Gate,Execute),
     oc_dispatch_snapshot(Snapshot,Current)
     -> (oc_dispatch_epoch(Epoch), Context == Current
         -> (findnsols(2,Op,call(Resolve,Intent,Command,Op),[Operation]), ground(Operation)
             -> (findnsols(2,G,call(Gate,Intent,Current,Operation,G),[Decision]), ground(Decision)
                 -> (Decision == ['GateDecision','Admitted','Feasible']
                     -> Result=admitted(Operation,Execute)
                     ; Decision = ['GateDecision','Rejected',Reason], atom(Reason)
                     -> oc_dispatch_block(Reason,Result)
                     ; oc_dispatch_block('InvalidPolicyDecision',Result))
                 ; oc_dispatch_block('InvalidPolicyDecision',Result))
             ; oc_dispatch_block('UnsupportedOperation',Result))
         ; oc_dispatch_block('StaleSnapshot',Result))
     ; oc_dispatch_block('MissingPolicyContext',Result)).

% The generic Core loop retains legacy behavior outside the explicitly enabled
% v1 integration. Once enabled, missing configuration never falls back to eval.
coreDispatchBegin(Ticket) :-
    (oc_dispatch_required
     -> (catch((oc_dispatch_intent(P), once(call(P,Intent))),_,fail)
         -> coreDispatchCapture(Intent,Ticket)
         ; Ticket=['DispatchUnavailable','MissingDecision'])
     ; Ticket='LegacyDispatch').
coreDispatchCommand(Ticket, Command, Result) :-
    (oc_dispatch_required -> coreDispatch(Ticket,Command,Result)
     ; once(eval(Command,Result))).
