% Locked views and publications for provider-backed preparation and capture.
%
% host_operations.py calls each public predicate by name through Janus; nothing
% else crosses. Every public predicate takes Core's omegaclaw_dispatch mutex.
% hostCaptureOperations is also imported into MeTTa by host/dispatch.metta.

% The current response owner and its accumulated task requirements. Follow-ups
% keep the same commitment's work; replacements have a different owner.
mm_requirements_view(Context, OwnerTerm, Owner, Prior, Continuation, RequiredWork, Cached) :-
    mm_response_context(Context, OwnerTerm),
    OwnerTerm = [Session,Frame,Commitment,_Task,_Input,_ResponseInput,_TransportInput],
    swrite(OwnerTerm, Owner),
    eval(['get-state','&host-task-requirements'], Prior),
    eval(['get-state','&host-continuation'], Continuation),
    (   Prior = ['HostTaskRequirements',[Session,Frame,Commitment|_],_,['RequiredWork',Inherited],_,_]
    ->  true
    ;   Inherited = []
    ),
    (   Commitment = ['CommitmentSnapshot',Id,Frame,Revision,'Open',_],
        Continuation = ['HostContinuation',Session,Id,Frame,Revision|_]
    ->  sort(['Files'|Inherited], RequiredWork)
    ;   RequiredWork = Inherited
    ),
    (   Prior = ['HostTaskRequirements',OwnerTerm,Continuation,['RequiredWork',RequiredWork],_,_]
    ->  Cached = true
    ;   Cached = false
    ).

% Example: hostRequirementsView(Context, Owner, Prior, Continuation, Work, Cached)
% reads the owner (serialized) and its requirements at one consistent point.
hostRequirementsView(Context, Owner, Prior, Continuation, RequiredWork, Cached) :-
    with_mutex(omegaclaw_dispatch,
        mm_requirements_view(Context, _, Owner, Prior, Continuation, RequiredWork, Cached)).

% Example: hostRetainReadRequirement(OwnerSource) records Files for the owner
% after a successful read is queued, so later no-tool checks keep it.
hostRetainReadRequirement(ExpectedSource) :-
    with_mutex(omegaclaw_dispatch,
      (   mm_requirements_view(_, OwnerTerm, _, _, Continuation, RequiredWork, _),
          sread(ExpectedSource, Expected), OwnerTerm == Expected,
          sort(['Files'|RequiredWork], Work),
          Value = ['HostTaskRequirements',OwnerTerm,Continuation,['RequiredWork',Work],
                   ['RequirementAssessment','RequiresTools','HostReadRequirement'],
                   ['AssessedRequest',""]],
          oc_dispatch_mutate(eval(['change-state!','&host-task-requirements',[quote,Value]],_))
      )).

% Example: hostPublishRequirements(...) publishes a provider classification only if
% the owner, epoch, dispatch snapshot, prior requirements and plan are unchanged.
hostPublishRequirements(ExpectedSource, Epoch, Snapshot, PriorSource, ContinuationSource,
                        WorkSource, AssessmentSource, RequestSource) :-
    with_mutex(omegaclaw_dispatch,
      (   mm_requirements_view(_, OwnerTerm, _, Prior, Continuation, _, _),
          sread(ExpectedSource, Expected), OwnerTerm == Expected,
          oc_dispatch_epoch(Epoch),
          mm_dispatch_snapshot(CurrentSnapshot), term_string(ExpectedSnapshot, Snapshot),
          CurrentSnapshot == ExpectedSnapshot,
          sread(PriorSource, ExpectedPrior), Prior == ExpectedPrior,
          sread(ContinuationSource, ExpectedContinuation), Continuation == ExpectedContinuation,
          sread(WorkSource, Work), sread(AssessmentSource, Assessment),
          sread(RequestSource, Request),
          Value = ['HostTaskRequirements',OwnerTerm,Continuation,['RequiredWork',Work],
                   Assessment,['AssessedRequest',Request]],
          oc_dispatch_mutate(eval(['change-state!','&host-task-requirements',[quote,Value]],_))
      )).

% Example: hostReadPlanView(...) captures what read-plan extraction needs at the
% cleared cycle boundary, including the provider and constitutional mode.
hostReadPlanView(Context, Owner, Prior, Continuation, RequiredWork, Cached, Request,
                 Snapshot, Epoch, Provider, Mode, ContextSource, PriorSource, ContinuationSource) :-
    with_mutex(omegaclaw_dispatch,
      (   mm_requirements_view(Context, OwnerTerm, Owner, Prior, Continuation, RequiredWork, Cached),
          mm_read_plan_context(OwnerTerm, Context, Request, Snapshot, Epoch),
          eval([provider], Provider), eval([constitutionalMode], Mode),
          swrite(Context, ContextSource), swrite(Prior, PriorSource),
          swrite(Continuation, ContinuationSource)
      )).

% Example: hostAutomaticResponseView(...) succeeds only for admitted input of the
% provisioned open commitment while no invocation is outstanding.
hostAutomaticResponseView(Context, Owner, Prior, Continuation, RequiredWork, Cached, Kind,
                          Message, Summary, Provider, Epoch, Snapshot, PriorSource,
                          ContinuationSource) :-
    with_mutex(omegaclaw_dispatch,
      (   mm_requirements_view(Context, OwnerTerm, Owner, Prior, Continuation, RequiredWork, Cached),
          OwnerTerm = [_,Frame,Commitment,_,_,ResponseInput,_],
          mm_dispatch_task_owner(Commitment), mm_dispatch_owner(Commitment),
          \+ mm_dispatch_busy,
          ResponseInput = ['HostResponseInput',Frame,Kind,Message],
          memberchk(Kind, ['NewTask','Replace','FollowUp']),
          Commitment = ['CommitmentSnapshot',_,_,_,'Open',Summary],
          eval([provider], Provider),
          oc_dispatch_epoch(Epoch), mm_dispatch_snapshot(CurrentSnapshot),
          term_string(CurrentSnapshot, Snapshot),
          swrite(Prior, PriorSource), swrite(Continuation, ContinuationSource)
      )).

% Example: hostCaptureOperations(Rows) resolves every configured binding for the
% published bundle and captures one Core ticket per row. Rows are data; nothing
% is invoked. A changed bundle or an outstanding read yields no rows.
hostCaptureOperations(Rows) :-
    with_mutex(omegaclaw_dispatch,
      (   eval(['get-state','&active-frame-bundle'], Bundle),
          oc_dispatch_hooks(mm_dispatch_snapshot, mm_dispatch_resolve,
                            mm_dispatch_gate, mm_dispatch_execute),
          eval([frameStateForMetaMo], Current), Current == Bundle,
          \+ mm_dispatch_busy(['read-file',_]),
          mm_dispatch_live_policies(Global, Frame, _Accounting)
      ->  findall([Candidate,Command,Operation],
                  mm_dispatch_resolve(
                      ['AdmissionRequest','propose-candidate','current-frame',Candidate],
                      Command, Operation),
                  Bindings),
          length(Bindings, Count),
          (   Count =< 128
          ->  findall(['HostOperation',Candidate,Command,Operation,Global,Frame,Ticket],
                      ( member([Candidate,Command,Operation], Bindings),
                        mm_dispatch_operation_route(Operation),
                        coreDispatchCapture(
                            ['AdmissionRequest','propose-candidate','current-frame',Candidate],
                            Ticket) ),
                      Rows)
          ;   Rows = []
          )
      ;   Rows = []
      )).

% Example: hostRelationQuestionView(Owner, Contract, Type, First, Second) succeeds
% when an Unresolved relation still awaits its one user question and a response
% owner exists. First and Second describe the two frames for the question text.
hostRelationQuestionView(Owner, Contract, Type, First, Second) :-
    with_mutex(omegaclaw_dispatch,
      (   mm_relation_question_current(A, B, Type, Revision, 'Pending'),
          mm_response_context(_, OwnerTerm), swrite(OwnerTerm, Owner),
          swrite(['RelationQuestion',A,B,Type,Revision], Contract),
          eval([hostRelationSummary, A], First),
          eval([hostRelationSummary, B], Second)
      )).
