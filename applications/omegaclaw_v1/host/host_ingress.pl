% Locked ingress transactions, imported into MeTTa by host/host_ingress.metta.
%
% host_ingress.py parses text into data; these predicates apply it under Core's
% omegaclaw_dispatch mutex. Each returns a MeTTa record as its last argument.
:- use_module(library(uuid)).

% Example: hostIngressRoute('FollowUp', "follow-up: more", ['TransportInput',"host","",M], R)
% routes parsed input, applies the decision and retains its response ownership.
hostIngressRoute(Kind, Message, Transport, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   ( Kind == 'NewTask', mm_response_clarification_pending
          -> RoutedKind = 'FollowUp' ; RoutedKind = Kind ),
          eval(['get-state','&operation-context'], ['OperationContext',Session,_,_]),
          eval(['get-state','&host-transport-input'], PreviousTransport),
          mm_ingress_decision(RoutedKind, Transport, Session, PreviousTransport, Decision),
          eval([hostIngressApply, [quote,Decision], [quote,Message]], Result),
          mm_ingress_retain(Result, RoutedKind, Session, Message, Transport, PreviousTransport)
      )).

% New work waits for an outstanding invocation; an IRC follow-up must come from
% the sender who opened the commitment.
mm_ingress_decision(Kind, _, _, _, ['HostInput','Held','OutstandingInvocation']) :-
    memberchk(Kind, ['NewTask','Replace']), mm_dispatch_busy, !.
mm_ingress_decision(_, Transport, Session, PreviousTransport, ['HostInput','Held','SenderMismatch']) :-
    Transport = ['TransportInput',"irc",Sender,_],
    commitmentSnapshot(['CommitmentSnapshot',_,OwnerFrame,_,'Open',_]),
    PreviousTransport = ['HostTransportInput',Session,OwnerFrame,
                         ['TransportInput',"irc",PreviousSender,_],_],
    string_lower(Sender, NormalizedSender),
    string_lower(PreviousSender, NormalizedPreviousSender),
    NormalizedSender \== NormalizedPreviousSender, !.
mm_ingress_decision(Kind, _, _, _, Decision) :-
    eval([hostIngressDecision, [quote,Kind]], Decision).

% Accepted input records which frame and transport own the reply.
mm_ingress_retain(Result, Kind, Session, Message, Transport, PreviousTransport) :-
    (   Result = ['HostInput',Status|_],
        \+ memberchk(Status, ['Held','CorrectionRecorded','RelationAnswerRecorded'])
    ->  (   Kind == 'NewTask'
        ->  eval(['get-state','&cfv2-last-admitted-frame-id'], Frame)
        ;   eval(['get-state','&cfv2-current-frame-id'], Frame)
        ),
        Input = ['HostResponseInput',Frame,Kind,Message],
        TransportInput = ['HostTransportInput',Session,Frame,Transport,Message],
        eval(['get-state','&host-response-input'], Previous),
        (   Previous == Input, PreviousTransport == TransportInput
        ->  true
        ;   oc_dispatch_mutate((
                eval(['change-state!','&host-response-input',[quote,Input]], _),
                eval(['change-state!','&host-transport-input',[quote,TransportInput]], _)))
        )
    ;   true
    ).

% Example: hostIngressCorrect(Decision, Target, "report.txt", R) attaches a correction
% only while its commitment, revision and frame are still current.
hostIngressCorrect(Decision, Target, Path, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   Decision = ['HostInput','Correction',Id,Frame,Revision],
          commitmentSnapshot(['CommitmentSnapshot',Id,Frame,Revision,'Open',_]),
          eval(['get-state','&cfv2-current-frame-id'], Frame)
      ->  eval([hostCorrelateCorrection, [quote,Target], [quote,Path]], Result)
      ;   Result = ['HostInput','Held','StaleCommitment']
      )).

% Example: hostApplyTransition(Decision, 'Cancel', ['Abandoned',"done"], R) records the
% event and revokes the frame's bindings. A stale decision changes nothing.
hostApplyTransition(Decision, Kind, Change, Result) :-
    with_mutex(omegaclaw_dispatch,
      (   Kind == 'Replace', mm_dispatch_busy
      ->  Result = ['HostInput','Held','OutstandingInvocation']
      ;   Decision = ['HostInput',Kind,Id,Frame,Revision],
          commitmentSnapshot(['CommitmentSnapshot',Id,Frame,Revision,'Open',_]),
          eval(['get-state','&cfv2-current-frame-id'], Current), Current == Frame
      ->  uuid(EventAtom, [version(4)]), atom_string(EventAtom, EventId),
          mm_commitment_apply(['CommitmentEvent',EventId,Id,Revision,Change],
                              ['CommitmentApplied',EventId,Id,Status,Next]),
          findall(Command,
                  ( mm_dispatch_binding(Command,_,Operation),
                    memberchk([target,Frame],Operation) ),
                  Commands),
          maplist(mm_dispatch_revoke, Commands),
          eval(['change-state!','&prepared-host-operation',[]], _),
          (   Status == 'Abandoned'
          ->  Result = ['HostInput','Cancelled',Id,Frame,Next]
          ;   Change = ['Superseded',Successor,_,_],
              Result = ['HostInput','Replaced',Id,Successor,Frame,0]
          )
      ;   Result = ['HostInput','Held','StaleCommitment']
      )).

% Example: hostIngressMutate('FollowUp', "more detail", R) records the message
% through Core's existing API and advances the dispatch epoch.
hostIngressMutate(Kind, Message, 1) :-
    mm_ingress_handler(Kind, Handler),
    oc_dispatch_mutate(once(eval([Handler, [quote,Message]], _))).

mm_ingress_handler('FollowUp', 'cfv2-record-message-for-current-frame').
mm_ingress_handler('NewTask', 'ctx-ingest-user-message').
