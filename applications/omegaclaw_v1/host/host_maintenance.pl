% Trusted task/session-owned maintenance queue. No setters are exported as model skills.
:- use_module(library(time)).
:- dynamic mm_maintenance_handler/3, mm_maintenance_job/5, mm_maintenance_done/4.
:- dynamic mm_maintenance_held/2, mm_maintenance_rent_total/2.
:- dynamic mm_maintenance_idle/4.
:- dynamic mm_maintenance_used/2.

% Example: dispatcher initialization installs a local accounting handler, not work.
mm_maintenance_init :-
    retractall(mm_maintenance_handler(_,_,_)), retractall(mm_maintenance_job(_,_,_,_,_)),
    retractall(mm_maintenance_done(_,_,_,_)), retractall(mm_maintenance_held(_,_)),
    retractall(mm_maintenance_rent_total(_,_)),
    retractall(mm_maintenance_idle(_,_,_,_)),
    retractall(mm_maintenance_used(_,_)),
    assertz(mm_maintenance_handler('memory-rent','Host',mm_maintenance_rent)),
    assertz(mm_maintenance_handler('recharge-accounting','Host',mm_maintenance_recharge)),
    assertz(mm_maintenance_handler('episode-replay','Host',mm_maintenance_replay)),
    assertz(mm_maintenance_handler('evidence-restructuring','Host',mm_maintenance_restructure)),
    mm_episodes_init,
    eval(['change-state!','&maintenance-view-hook',hostMaintenanceStatuses],_).

% Example: limits and candidate identity come from registry classes, never queued data.
mm_maintenance_policy(Op, Candidate, Limits) :-
    \+ match('&self',['MaintenanceCapability',Op,_,_,'BookkeepingOnly',_],Op,Op),
    mm_maintenance_contract(Op,_,_,_),
    findall([C,L], (match('&self',['MaintenanceWork',Op,Class,L],L,L),
        match('&self',['MaintenanceCandidate',Class,C],C,C)), [[Candidate,Limits]]).

% Example: memory-rent requires one unique declared permission/cost/result contract.
mm_maintenance_contract(Op,Permissions,Costs,Tag) :-
    findall([P,C,T],match('&self',['MaintenanceOperationContract',Op,P,C,T],[P,C,T],[P,C,T]),
        [[Permissions,Costs,Tag]]).

% Example: a configured binding cannot omit the operation's catalog permission or cost.
mm_maintenance_operation(Op,Operation) :-
    mm_maintenance_contract(Op,Permissions,Costs,_), mm_maintenance_policy(Op,Candidate,_),
    Operation=['PolicyOperation',[candidate,Candidate],[target,_],[skill,"host-maintenance"],
        [permissions,Permissions],[egress,[]],[costs,Costs]].

% Example: a queue belongs to one operation session and exact open commitment.
mm_maintenance_owner([Session,Owner]) :-
    nb_current('&operation-context',['OperationContext',Session,_,_]),
    mm_dispatch_task_owner(Owner).
mm_maintenance_owner([Session,Owner]) :-
    mm_maintenance_idle_current(Owner), Owner=['SessionMaintenanceOwner',Session,_].

% Example: an idle owner is the actual session/root, never an invented task frame.
mm_maintenance_idle_owner(['SessionMaintenanceOwner',Session,Root]) :-
    nb_current('&operation-context',['OperationContext',Session,_,_]), string(Session),
    nb_current('&cfv2-root-id',Root), Root \== [],
    nb_current('&cfv2-current-frame-id',[]), nb_current('&new-msg-flag',false).
% Example: only an explicitly installed policy activates the current session owner.
mm_maintenance_idle_current(Owner) :-
    mm_maintenance_idle_owner(Owner), mm_maintenance_idle(Owner,_,_,_).

% Sleep sweeps that may run without a task frame, under the session's own scope.
mm_idle_sweep(Op) :- memberchk(Op, ['memory-rent','recharge-accounting','episode-replay']).

% Example: repeated polling cannot replenish budgets or invalidate an existing ticket.
mm_maintenance_install_idle(Source) :-
    sread(Source,Parsed), !,
    Parsed=['IdleMaintenanceConfig',Global,Scope,Bindings],
    is_list(Bindings), Bindings \== [],
    mm_maintenance_idle_owner(Owner), Owner=['SessionMaintenanceOwner',Session,_],
    memberchk([target,['SessionTarget',Session]],Scope),
    maplist(mm_idle_binding_valid(Session,Global,Scope), Bindings),
    eval([tpScopeValid,[quote,Global],'Global'],true),
    eval([tpScopeValid,[quote,Scope],[quote,['SessionTarget',Session]]],true),
    (mm_maintenance_idle(Owner,Global,Scope,Bindings) -> true
     ; mm_budget_prepare(Global,Scope,Accounts),
       oc_dispatch_mutate((mm_budget_install(Accounts), retractall(mm_maintenance_idle(_,_,_,_)),
           assertz(mm_maintenance_idle(Owner,Global,Scope,Bindings))))).

% Example: an idle binding is one declared sweep with exactly its own permission.
mm_idle_binding_valid(Session, Global, Scope, Binding) :-
    Binding=['HostCommandBinding',['host-maintenance',Op],
        ['AdmissionRequest','propose-candidate','current-frame',defer],Operation],
    mm_idle_sweep(Op), atom_string(Op, Name), string_concat("maintenance.", Name, Permission),
    Operation=['PolicyOperation',[candidate,defer],[target,['SessionTarget',Session]],
        [skill,"host-maintenance"],[permissions,[Permission]],[egress,[]],
        [costs,[['ResourceCost',"commands","units",1]]]],
    eval([typedOperationPolicyGate,[quote,Global],[quote,Scope],[quote,Operation],
          defer,[quote,['SessionTarget',Session]]],['GateDecision',_,_]),
    eval([tpOperationValid,[quote,Operation]],true).

% Example: revoking idle grants retains queued observations and previously spent/reserved costs.
mm_maintenance_revoke_idle :-
    (mm_maintenance_idle(_,_,_,_)
     -> oc_dispatch_mutate(retractall(mm_maintenance_idle(_,_,_,_))) ; true).

% Example: task profiles never become idle profiles merely because the frame disappears.
mm_maintenance_bindings(Command,Request,Operation) :-
    (mm_maintenance_idle_current(Owner)
     -> mm_maintenance_idle(Owner,_,_,Bindings), member(['HostCommandBinding',Command,Request,Operation],Bindings)
     ; mm_dispatch_binding(Command,Request,Operation)).

% Example: idle accounting uses only the supplied local host worker, without an engine dependency.
mm_maintenance_idle_resolve(Request,Command,Operation) :-
    mm_maintenance_idle_current(Owner),
    mm_maintenance_idle(Owner,_,_,Bindings), member(['HostCommandBinding',Command,Request,Operation],Bindings),
    Command=['host-maintenance',Op], mm_idle_sweep(Op),
    mm_maintenance_handler(Op,'Host',_), mm_maintenance_selected(Op).

% Trusted adapters own their worker semantics and enforcement of engine/provider allowances.
% Example: register a worker with dependency "pln"; absence of that selected adapter disables it.
mm_maintenance_register(Op, Dependency, Worker) :-
    mm_maintenance_policy(Op,_,_),
    (Dependency == 'Host' ; string(Dependency)), atom(Worker), current_predicate(Worker/3),
    with_mutex(omegaclaw_dispatch, oc_dispatch_mutate((
        retractall(mm_maintenance_handler(Op,_,_)), assertz(mm_maintenance_handler(Op,Dependency,Worker))))).

% Example: declared classes without installed workers remain unavailable.
mm_maintenance_available(Op, true) :-
    mm_maintenance_handler(Op,Dependency,_),
    (mm_maintenance_idle_current(_)
     -> mm_idle_sweep(Op), Dependency == 'Host'
     ; Dependency == 'Host' -> true
     ; catch(eval([hostReasonerSelection],Selected),_,fail), Selected == Dependency), !.
mm_maintenance_available(_, false).

% Example: identical queue delivery is idempotent; changed ownership/payload is rejected.
% A completed identical batch is a duplicate even when its items are now consumed.
mm_maintenance_queue(Op,Id,Items,Result) :-
    with_mutex(omegaclaw_dispatch,
        (once(mm_maintenance_owner(Owner)), mm_maintenance_done(Op,Id,Original,Actual),
         Original-Actual == Items-Owner
         -> Result=['MaintenanceDuplicate',Id]
         ; mm_maintenance_queue_valid(Op,Id,Items,Owner)
         -> mm_maintenance_enqueue(Op,Id,Items,Owner,Result)
         ; Result=['MaintenanceRejected','InvalidBatch'])).
mm_maintenance_queue_valid(Op,Id,Items,Owner) :-
    mm_maintenance_policy(Op,_,_),
    string(Id), string_length(Id,N), between(1,256,N),
    ground(Items), is_list(Items), length(Items,Count), between(1,128,Count),
    term_size(Items,Nodes), Nodes =< 4096, write_length(Items,Chars,[max_length(16384)]), Chars =< 16384,
    mm_maintenance_items_valid(Op,Items), mm_maintenance_owner(Owner).
mm_maintenance_items_valid('memory-rent',Items) :- !,
    maplist(mm_maintenance_charge,Items), findall(Id,member(['MemoryRentCharge',Id,_],Items),Ids),
    sort(Ids,Unique), same_length(Ids,Unique).
mm_maintenance_items_valid('recharge-accounting',[['RechargeRequest',Cycle]]) :- !,
    integer(Cycle), Cycle >= 0.
mm_maintenance_items_valid('episode-replay',Items) :- !,
    maplist(mm_episode_replay_item,Items), findall(Id,member(['ReplayEpisode',Id],Items),Ids),
    sort(Ids,Unique), same_length(Ids,Unique).
mm_maintenance_items_valid('evidence-restructuring',Items) :- !,
    maplist(mm_failure_item,Items).
mm_maintenance_items_valid(_, _).
mm_maintenance_charge(['MemoryRentCharge',Id,Units]) :-
    string(Id), string_length(Id,N), between(1,256,N),
    integer(Units), Units >= 0, Units =< 9007199254740991.
mm_maintenance_enqueue(Op,Id,Items,Owner,Result) :-
    (mm_maintenance_job(Op,Id,Original,_,Actual)
     -> (Original-Actual == Items-Owner -> Result=['MaintenanceQueued',Id]
         ; Result=['MaintenanceRejected','ConflictingBatch'])
     ; mm_maintenance_done(Op,Id,Original,Actual)
     -> (Original-Actual == Items-Owner -> Result=['MaintenanceDuplicate',Id]
         ; Result=['MaintenanceRejected','ConflictingBatch'])
     ; mm_maintenance_job(Op,_,_,_,Owner)
     -> Result=['MaintenanceRejected','PendingBatch']
     ; \+ mm_maintenance_audit_room
     -> Result=['MaintenanceRejected','AuditLimit']
     ; oc_dispatch_mutate(assertz(mm_maintenance_job(Op,Id,Items,Items,Owner))),
       Result=['MaintenanceQueued',Id]).

% Keeps the audit log below 128 records so a long-running session never stalls.
% The oldest completed batches leave first; pending batches are never evicted, so
% duplicate detection covers the retained records only.
% Example: 128 completed records -> the oldest is retracted, leaving room for one more.
mm_maintenance_audit_room :-
    aggregate_all(count,(mm_maintenance_done(_,_,_,_);mm_maintenance_job(_,_,_,_,_)),Count),
    Count < 128, !.
mm_maintenance_audit_room :-
    once(mm_maintenance_done(Op,Id,Items,Owner)),
    oc_dispatch_mutate(retract(mm_maintenance_done(Op,Id,Items,Owner))),
    mm_maintenance_audit_room.

% Example: snapshots expose counts/identity only, never raw queued evidence or memories.
hostMaintenanceStatuses(Rows) :-
    with_mutex(omegaclaw_dispatch,
        findall(['MaintenanceStatus',Op,Candidate,Available,Count,Id],
            (mm_maintenance_bindings(['host-maintenance',Op],_,_),
             mm_maintenance_policy(Op,Candidate,_),
             mm_maintenance_available(Op,Ready),
             nb_current('&operation-context',Context),
             ((mm_maintenance_held(Op,_);mm_maintenance_used(Op,Context)) -> Available=false ; Available=Ready),
             (mm_maintenance_job(Op,Job,_,Items,Owner), mm_maintenance_owner(Current), Current == Owner
              -> length(Items,Count), Id=Job ; Count=0, Id=[])),Rows)).

% Example: choose the first available pending binding for this candidate, retaining host order.
mm_maintenance_selected(Op) :-
    hostMaintenanceStatuses(Rows), member(['MaintenanceStatus',Op,Candidate,true,Count,_],Rows), Count > 0,
    once((member(['MaintenanceStatus',First,Candidate,true,N,_],Rows),N > 0)), First == Op,
    eval([maintenanceWorkFitsMode,Op,[constitutionalMode]],true).

% Example: final dispatch rechecks posture, engine availability and the exact live queue owner.
hostMaintenanceRun(Op,Result) :-
    mm_maintenance_dispatching(Op),
    mm_maintenance_selected(Op),
    mm_maintenance_handler(Op,_,Worker), mm_maintenance_policy(Op,_,Limits),
    nb_current('&operation-context',Context), \+ mm_maintenance_used(Op,Context),
    Limits=['MaintenanceWorkLimits',Max,Steps,Providers,Ms],
    maplist(integer,[Max,Steps,Providers,Ms]), Max > 0, Max =< 128,
    Steps >= 0, Providers >= 0, Ms > 0, Ms =< 1000,
    mm_maintenance_job(Op,Id,Original,Items,Owner), mm_maintenance_owner(Current), Current == Owner,
    length(Items,N), Count is min(N,Max), length(Batch,Count), append(Batch,Rest,Items),
    Seconds is Ms/1000,
    (catch(call_with_time_limit(Seconds,transaction(
        mm_maintenance_apply(Op,Id,Original,Items,Rest,Owner,Batch,Worker,Limits,Context,Details))),_,fail)
     -> true ; assertz(mm_maintenance_held(Op,'Uncertain')),fail),
    Result=['MaintenanceCompleted',Op,Id,Count,Details].

% Example: direct expression evaluation cannot bypass Core's ticket/reservation boundary.
mm_maintenance_dispatching(Op) :-
    Command=['host-maintenance',Op],
    nb_current('&operation-context',Context),
    nb_current('&selected-operation-decision',['OperationDecision',Context,_,Command,Ticket]),
    Pending=['DispatchResult','Unobserved','ExecutionUncertain',none],
    oc_dispatch_result(Ticket,Command,Pending),
    \+ (oc_dispatch_result(Other,_,Pending), Other \== Ticket).

% Example: successful batches consume their queued items once; a failed transaction consumes none.
mm_maintenance_apply(Op,Id,Original,Items,Rest,Owner,Batch,Worker,Limits,Context,Details) :-
    call(Worker,Batch,Limits,Details), ground(Details),
    mm_maintenance_contract(Op,_,_,Tag), Details=[Tag|_],
    write_length(Details,Chars,[max_length(4096)]), Chars =< 4096,
    oc_dispatch_mutate((retract(mm_maintenance_job(Op,Id,Original,Items,Owner)),
        retractall(mm_maintenance_used(Op,_)), assertz(mm_maintenance_used(Op,Context)),
        (Rest == [] -> assertz(mm_maintenance_done(Op,Id,Original,Owner))
         ; assertz(mm_maintenance_job(Op,Id,Original,Rest,Owner))))).

% Observed charge amounts are supplied by trusted host code; no rent law or deletion is invented.
% Example: two charges of 2 and 3 units add five observed retention units to this owner's ledger.
mm_maintenance_rent(Items,['MaintenanceWorkLimits',_,0,0,_],['MemoryRentAccounted',Total]) :-
    mm_maintenance_owner(Owner), maplist(mm_maintenance_charge,Items),
    findall(Units,member(['MemoryRentCharge',_,Units],Items),Charges), sum_list(Charges,Delta),
    (mm_maintenance_rent_total(Owner,Before) -> true ; Before=0),
    Total is Before+Delta, Total =< 9007199254740991,
    retractall(mm_maintenance_rent_total(Owner,_)), assertz(mm_maintenance_rent_total(Owner,Total)).

% The update law lives in MetaMo; this worker applies one bounded recharge step.
% Example: energy 0.5, fatigue 0.6 -> ['RechargeAccounted',0.5,0.75,0.6,0.35].
mm_maintenance_recharge([['RechargeRequest',_]],['MaintenanceWorkLimits',_,0,0,_],Details) :-
    eval([selfModelNeedsRecharge],true),
    eval([rechargeSelfModel],Details).

% Producers: each cycle's preparation queues real work for configured workers.
% Example: in Sleep with energy 0.5, hostProduceMaintenance(R) queues one recharge.
hostProduceMaintenance(Results) :-
    with_mutex(omegaclaw_dispatch,
        findall(Result, (mm_produce(Op, Id, Items), mm_maintenance_queue(Op, Id, Items, Result)), Results)).

% A producer runs only for a configured, available operation with no pending batch.
mm_produce_ready(Op) :-
    mm_maintenance_bindings(['host-maintenance',Op],_,_), !,
    mm_maintenance_available(Op, true),
    once(mm_maintenance_owner(Owner)), \+ mm_maintenance_job(Op,_,_,_,Owner).

% Example: Sleep, energy below its seed, cycle 7 -> "recharge-7".
mm_produce('recharge-accounting', Id, [['RechargeRequest',Cycle]]) :-
    mm_produce_ready('recharge-accounting'),
    eval([constitutionalMode], 'Sleep'), eval([selfModelNeedsRecharge], true),
    eval(['get-state','&cycle-count'], Cycle), integer(Cycle),
    format(string(Id), "recharge-~d", [Cycle]).
% Example: Sleep with unreplayed episode-1 and episode-4 -> "replay-episode-1".
mm_produce('episode-replay', Id, Items) :-
    mm_produce_ready('episode-replay'),
    eval([constitutionalMode], 'Sleep'),
    findall(E, mm_episode_replayable(E), Replayable), Replayable = [First|_],
    length(Replayable, Count), Take is min(Count, 2), length(Ids, Take), append(Ids, _, Replayable),
    findall(['ReplayEpisode',E], member(E, Ids), Items),
    format(string(Id), "replay-~w", [First]).
% Example: a third uncited failed read of a.txt -> "cause-episode-5" citing the group.
mm_produce('evidence-restructuring', Id, [['FailureEvidence',Ids]]) :-
    mm_produce_ready('evidence-restructuring'),
    once(mm_maintenance_owner([Session,_])),
    once(mm_failure_group(Session, Ids)),
    last(Ids, Last), format(string(Id), "cause-~w", [Last]).

% Up to the 16 latest failures of one command for one reason, with one not yet cited.
mm_failure_group(Session, Ids) :-
    setof(C-R, I^T^K^mm_episode(I,Session,T,C,'Failure',R,K), Groups),
    member(Command-Reason, Groups),
    findall(I, mm_episode(I,Session,_,Command,'Failure',Reason,_), All),
    length(All, N), N >= 2,
    (mm_failure_cause(Session, Command, Reason, Cited) -> true ; Cited = []),
    subtract(All, Cited, [_|_]),
    Skip is max(0, N-16), length(Prefix, Skip), append(Prefix, Ids, All).
