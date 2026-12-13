% Locked installation of host configuration into the Prolog dispatch catalog.
%
% host_dispatch_config.py parses and validates the JSON configuration and calls
% these predicates by name through Janus. Policies and bindings are validated
% by the MeTTa typed-policy checks before one atomic replacement.

% Validate every record, then replace policies, completion policy, bindings and
% owner in one transaction. An unbound Owner installs no task owner.
mm_install_config(Source, CompletionSource, Owner) :-
    sread(Source, Parsed),
    Parsed = ['HostDispatchConfig', Global, Frame, Bindings],
    oc_dispatch_hooks(mm_dispatch_snapshot, mm_dispatch_resolve,
                      mm_dispatch_gate, mm_dispatch_execute),
    Frame = ['PolicyScope', [target, Target]|_],
    eval([tpScopeValid, [quote, Global], 'Global'], true),
    eval([tpScopeValid, [quote, Frame], [quote, Target]], true),
    forall(member(['HostCommandBinding', Command, Request, Operation], Bindings),
           ( ground(Command-Request-Operation),
             eval([tpOperationValid, [quote, Operation]], true) )),
    oc_dispatch_mutate(transaction((
        mm_dispatch_set_policies(Global, Frame),
        mm_completion_install(CompletionSource),
        retractall(mm_dispatch_binding(_, _, _)),
        forall(member(['HostCommandBinding', Command2, Request2, Operation2], Bindings),
               mm_dispatch_register(Command2, Request2, Operation2)),
        retractall(mm_dispatch_owner(_)),
        ( var(Owner) -> true ; assertz(mm_dispatch_owner(Owner)) )
    ))),
    mm_set_relation_verification(Bindings).

% Relation verification gates the cycle only when the host can run it: a
% verify-relation binding is installed. The flag lives in the MeTTa relation
% module; without that module loaded there is nothing to gate.
mm_set_relation_verification(Bindings) :-
    (   memberchk(['HostCommandBinding',['verify-relation'],_,_], Bindings)
    ->  Available = true
    ;   Available = false
    ),
    catch(eval(['change-state!','&relation-verification-available',Available], _), _, true).

% Example: hostInstallConfig(Source, CompletionSource) replaces the session's
% policies and bindings from trusted configuration.
hostInstallConfig(Source, CompletionSource) :-
    mm_install_config(Source, CompletionSource, _).

% Example: hostStartupFrame(Frame, Channel, Symbolic) reads the active Core frame
% and channel; Symbolic is 1 for a native symbol frame ID.
hostStartupFrame(Frame, Channel, Symbolic) :-
    with_mutex(omegaclaw_dispatch,
      (   eval(['cfv2-root-current-frame-id'], Frame),
          eval([commchannel], Channel),
          ( atom(Frame) -> Symbolic = 1 ; Symbolic = 0 )
      )).

% Janus may pass an empty Python string as a string, an atom or a code list.
mm_empty_source(Source) :- ( Source == "" ; Source == '' ; Source == [] ), !.

% Example: hostInstallStartupConfig(Source, Completion, "") installs for the active
% frame; a nonempty OwnerSource also requires that task owner and no outstanding
% invocation. A changed frame or owner installs nothing.
hostInstallStartupConfig(Source, CompletionSource, OwnerSource) :-
    with_mutex(omegaclaw_dispatch,
      (   sread(Source, Parsed),
          Parsed = ['HostDispatchConfig', _,
                    ['PolicyScope', [target, ['FrameTarget', Expected]]|_], _],
          eval(['cfv2-root-current-frame-id'], Actual), Actual == Expected,
          (   mm_empty_source(OwnerSource)
          ->  true
          ;   sread(OwnerSource, Owner),
              mm_dispatch_task_owner(ActualOwner), ActualOwner == Owner,
              \+ mm_dispatch_busy
          ),
          mm_install_config(Source, CompletionSource, Owner)
      )).

% Example: hostTaskOwnerState(State, Source) reports whether the admitted task
% owner is Retained, Ready, NoAdmittedCommitment or OutstandingInvocation.
hostTaskOwnerState(State, Source) :-
    with_mutex(omegaclaw_dispatch,
      (   mm_dispatch_busy
      ->  State = 'OutstandingInvocation', Source = ''
      ;   mm_dispatch_task_owner(Owner)
      ->  swrite(Owner, Source),
          (   mm_dispatch_owner(Prior), Prior == Owner
          ->  State = 'Retained'
          ;   State = 'Ready'
          )
      ;   State = 'NoAdmittedCommitment', Source = ''
      )).

% Example: hostClearTaskPolicy revokes automatic task bindings and policies.
hostClearTaskPolicy :-
    with_mutex(omegaclaw_dispatch,
      (   \+ mm_dispatch_busy,
          (   mm_dispatch_owner(_)
          ->  oc_dispatch_mutate((retractall(mm_dispatch_binding(_,_,_)),
                                  retractall(mm_dispatch_owner(_)),
                                  mm_dispatch_set_policies([],[]))),
              mm_set_relation_verification([])
          ;   true
          )
      )).

% Example: hostRevokeIdleMaintenance removes session-owned idle maintenance.
hostRevokeIdleMaintenance :-
    with_mutex(omegaclaw_dispatch, mm_maintenance_revoke_idle).

% Example: hostIdleOwner(Session, Owner) reads the session maintenance owner.
hostIdleOwner(Session, Owner) :-
    with_mutex(omegaclaw_dispatch,
      (   mm_maintenance_idle_owner(OwnerTerm),
          OwnerTerm = ['SessionMaintenanceOwner',Session,_],
          swrite(OwnerTerm, Owner)
      )).

% Example: hostInstallIdle(OwnerSource, Source) installs idle maintenance only for
% the owner that was read before the configuration was built.
hostInstallIdle(OwnerSource, Source) :-
    with_mutex(omegaclaw_dispatch,
      (   sread(OwnerSource, Expected),
          mm_maintenance_idle_owner(Current), Expected == Current,
          mm_maintenance_install_idle(Source)
      )).
