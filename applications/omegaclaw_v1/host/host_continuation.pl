% Locked continuation entry points, imported into MeTTa by host/dispatch.metta.
%
% Each predicate takes MeTTa data terms and returns a MeTTa record as Result.
% MeTTa calls them directly; no source strings cross into Python. Every entry
% point runs under Core's omegaclaw_dispatch mutex, which is reentrant, so the
% nested calls between these predicates and MeTTa stay serialized.

% Example: hostAdmitContinuation("plan", [['ExecutionStep',"1",['read-file',"a.txt"]]], R)
% checks the proposed reads against the live catalog; nothing is installed.
hostAdmitContinuation(PlanId, Steps, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   ground(PlanId-Steps),
          eval([hostPrepareContinuation, [quote,PlanId], [quote,Steps]], Prepared),
          Prepared = ['ContinuationPrepared',PlanId,Steps]
      ->  mm_continuation_admit_reads(PlanId, Steps, Result)
      ;   Result = ['ContinuationRejected','InvalidPlan']
      )).

% Admission needs the open commitment, its live policies and one published bundle.
mm_continuation_admit_reads(PlanId, Steps, Result) :-
    (   oc_dispatch_hooks(mm_dispatch_snapshot, mm_dispatch_resolve,
                          mm_dispatch_gate, mm_dispatch_execute),
        mm_dispatch_owner_current,
        commitmentSnapshot(['CommitmentSnapshot',_,OwnerFrame,_,'Open',_]),
        eval(['get-state','&cfv2-current-frame-id'], OwnerFrame),
        mm_dispatch_live_policies(Global, Frame, _Accounting),
        eval([frameStateForMetaMo], Bundle), Bundle = ['FrameStateBundle'|_]
    ->  findall(['HostCommandBinding',Command,Request,Operation],
                mm_dispatch_binding(Command,Request,Operation), Bindings),
        length(Bindings, Count),
        (   Count =< 128
        ->  eval([continuationAdmitReads, [quote,PlanId], [quote,Steps], [quote,Bindings],
                  [quote,Bundle], [quote,Global], [quote,Frame]], Result)
        ;   Result = ['ContinuationRejected','InvalidCatalog']
        )
    ;   Result = ['ContinuationRejected','MissingAdmissionContext']
    ).

% Example: hostAdmitCorrection(Correction, R) re-admits only the recorded correction.
hostAdmitCorrection(Correction, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   ground(Correction)
      ->  eval([continuationAdmitCorrection, [quote,Correction]], Result)
      ;   Result = ['ContinuationRejected','InvalidCorrection']
      )).

% Example: hostResumeContinuation(Admission, R) resumes an admitted correction once.
% A resumed plan invalidates earlier tickets.
hostResumeContinuation(Admission, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   ground(Admission)
      ->  (   mm_dispatch_busy
          ->  Result = ['ContinuationRejected','OutstandingInvocation']
          ;   eval([continuationResumeAdmission, [quote,Admission]], Result)
          ),
          (   Result = ['ContinuationResumed',_,_,_] -> oc_dispatch_mutate(true) ; true )
      ;   Result = ['ContinuationRejected','InvalidAdmission']
      )).

% Example: hostStartContinuation("plan", Steps, R) starts a validated plan in the session.
hostStartContinuation(PlanId, Steps, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   ground(PlanId-Steps),
          eval([hostPrepareContinuation, [quote,PlanId], [quote,Steps]], Prepared),
          Prepared = ['ContinuationPrepared',PlanId,Steps]
      ->  (   mm_dispatch_busy
          ->  Result = ['ContinuationRejected','OutstandingInvocation']
          ;   eval([continuationStartInSession, [quote,PlanId], [quote,Steps]], Result)
          )
      ;   Result = ['ContinuationRejected','InvalidPlan']
      )).

% Example: hostInstallAdmittedContinuation(Context, Owner, Admission, R) installs the
% admitted steps only for the context and commitment that requested them, after
% rechecking admission. Success invalidates earlier tickets once.
hostInstallAdmittedContinuation(Context, Owner, Admission, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   ground(Context-Owner-Admission),
          Admission = ['ContinuationAdmitted',PlanId,Steps]
      ->  mm_continuation_install(Context, Owner, PlanId, Steps, Result)
      ;   Result = ['ContinuationRejected','InvalidAdmission']
      )).

mm_continuation_install(Context, Owner, PlanId, Steps, Result) :-
    (   eval(['get-state','&operation-context'], Context),
        commitmentSnapshot(Owner)
    ->  hostAdmitContinuation(PlanId, Steps, Rechecked),
        (   Rechecked = ['ContinuationAdmitted',PlanId,Resolved]
        ->  eval([hostBeginContinuation, [quote,PlanId], [quote,Resolved]], Result),
            (   Result = ['ContinuationStarted',PlanId] -> oc_dispatch_mutate(true) ; true )
        ;   Result = Rechecked
        )
    ;   Result = ['ContinuationRejected','StaleOwnership']
    ).

% Example: observeHostUncertainty(R) publishes Core's retained uncertain result for
% the selected read, even when its original callback was lost.
observeHostUncertainty(Outcome) :-
    with_mutex(omegaclaw_dispatch,
      (   eval(['get-state','&selected-operation-decision'], Decision),
          Decision = ['OperationDecision',_,_,Command,Ticket],
          Command = ['read-file',_],
          oc_dispatch_result(Ticket, Command, DispatchResult),
          DispatchResult = ['DispatchResult','Unobserved','ExecutionUncertain',none]
      ->  eval([ingestOperationOutcome, [quote,['OperationOutcome',Decision,
                  ['attempted-command',Command],'Unobserved',DispatchResult]]], Outcome)
      ;   Outcome = ['OutcomeSkipped','NoUncertainInvocation']
      )).
