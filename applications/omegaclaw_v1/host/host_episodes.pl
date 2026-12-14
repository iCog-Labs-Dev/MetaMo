% Bounded host episode log and the Sleep episode-replay worker.
%
% An episode is one accepted task outcome (never maintenance) with its own ID and
% source ticket. Replay stores one compact summary of an important episode in
% long-term memory and marks it replayed, so it is never replayed twice.
:- dynamic mm_episode/7, mm_episode_replayed/2, mm_episode_next/1.

% Example: dispatcher initialization starts an empty log at episode-1.
mm_episodes_init :-
    retractall(mm_episode(_,_,_,_,_,_,_)), retractall(mm_episode_replayed(_,_)),
    retractall(mm_episode_next(_)), assertz(mm_episode_next(1)),
    retractall(mm_failure_cause(_,_,_,_)).

% Example: hostRecordEpisode(Outcome, ['EpisodeRecorded',"episode-1",'Failure'])
% for a failed read; maintenance and unobserved outcomes give 'EpisodeIgnored'.
hostRecordEpisode(Outcome, Result) :-
    with_mutex(omegaclaw_dispatch, mm_episode_record(Outcome, Result)).

mm_episode_record(Quoted, Result) :-
    mm_unquote(Quoted, Outcome),
    Outcome = ['OperationOutcome',['OperationDecision',['OperationContext',Session,_,_],_,Quoted0,Ticket],
               _,Status,Dispatch],
    mm_unquote(Quoted0, Full), mm_episode_command(Full, Command),
    Command = [Head|_], Head \== 'host-maintenance',
    memberchk(Status, ['Success','Failure']), ground(Outcome), !,
    mm_episode_importance(Session, Status, Importance),
    retract(mm_episode_next(N)), Next is N+1, assertz(mm_episode_next(Next)),
    format(string(Id), "episode-~d", [N]),
    mm_episode_detail(Dispatch, Detail),
    assertz(mm_episode(Id,Session,Ticket,Command,Status,Detail,Importance)),
    mm_episode_bound,
    Result = ['EpisodeRecorded',Id,Importance].
mm_episode_record(_, 'EpisodeIgnored').

% Written content stays out of episodes, which are replayed into memory.
% Example: mm_episode_command(['write-file',"/w/a.txt","long text"], ['write-file',"/w/a.txt"]).
mm_episode_command([Skill,Path,_], [Skill,Path]) :-
    memberchk(Skill, ['write-file','append-file']), !.
mm_episode_command(Command, Command).

% Example: mm_unquote([quote,X], X); any other term is returned unchanged.
mm_unquote([quote,Term], Term) :- !.
mm_unquote(Term, Term).

% A failure is important; a success directly after this session's failure is a
% recovery; anything else is routine.
mm_episode_importance(_, 'Failure', 'Failure') :- !.
mm_episode_importance(Session, 'Success', 'Recovery') :-
    findall(Status, mm_episode(_,Session,_,_,Status,_,_), Statuses),
    last(Statuses, 'Failure'), !.
mm_episode_importance(_, _, 'Routine').

% Example: a failed dispatch keeps its error message; any other result keeps its status.
mm_episode_detail(['DispatchResult',_,_,['Error',Message|_]], Message) :- !.
mm_episode_detail(['DispatchResult',_,Reason,_], Reason).

% Keep at most 64 episodes; the oldest leave first with their replay markers.
mm_episode_bound :-
    aggregate_all(count, mm_episode(_,_,_,_,_,_,_), Count), Count > 64, !,
    once(mm_episode(Id,_,_,_,_,_,_)),
    retract(mm_episode(Id,_,_,_,_,_,_)), retractall(mm_episode_replayed(Id,_)),
    mm_episode_bound.
mm_episode_bound.

% Example: an unreplayed Failure in the current owner's session can be replayed.
mm_episode_replayable(Id) :-
    mm_maintenance_owner([Session,_]),
    mm_episode(Id,Session,_,_,_,_,Importance), Importance \== 'Routine',
    \+ mm_episode_replayed(Id,_).

% Example: ['ReplayEpisode',"episode-1"] names one replayable episode.
mm_episode_replay_item(['ReplayEpisode',Id]) :- string(Id), mm_episode_replayable(Id).

% One store call per episode, so the batch may use at most Providers calls.
% Example: two episodes -> ['EpisodesReplayed',[[ReplayedEpisode,...],...]].
mm_maintenance_replay(Items, ['MaintenanceWorkLimits',_,_,Providers,_], ['EpisodesReplayed',Rows]) :-
    length(Items, Count), Count =< Providers,
    maplist(mm_episode_replay_one, Items, Rows).

mm_episode_replay_one(['ReplayEpisode',Id], ['ReplayedEpisode',Id,Ticket,Record]) :-
    mm_episode_replay_item(['ReplayEpisode',Id]),
    mm_episode(Id,_,Ticket,Command,Status,Detail,Importance),
    swrite(Command, CommandText), swrite(Detail, DetailText), swrite(Ticket, TicketText),
    format(string(Text), "Episode ~w (~w): ~w ended ~w; detail ~w; source ticket ~w",
           [Id, Importance, CommandText, Status, DetailText, TicketText]),
    eval(['get-state','&episode-store'], Store),
    eval([Store, Text], Record), string(Record), Record \== "",
    assertz(mm_episode_replayed(Id, Record)).

% Rumination evidence restructuring: repeated failures of one command for one
% reason become a single FailureCause, citing every episode that supports it.
:- dynamic mm_failure_cause/4.

% Example: two failed reads of "a.txt" with "FileUnavailable" are one cause's evidence.
mm_failure_evidence(Ids, Session, Command, Reason) :-
    is_list(Ids), length(Ids, Count), between(2, 16, Count),
    sort(Ids, Unique), same_length(Ids, Unique),
    mm_maintenance_owner([Session,_]),
    maplist(mm_failure_episode(Session, Command, Reason), Ids).

mm_failure_episode(Session, Command, Reason, Id) :-
    string(Id), mm_episode(Id, Session, _, Command, 'Failure', Reason, _).

% Example: ['FailureEvidence',["episode-1","episode-2"]] is one queued item.
mm_failure_item(['FailureEvidence',Ids]) :- mm_failure_evidence(Ids, _, _, _).

% Example: a batch of one item -> ['FailureCausesRecorded',[['FailureCause',C,R,2,Ids]]].
mm_maintenance_restructure(Items, _, ['FailureCausesRecorded',Rows]) :-
    maplist(mm_failure_restructure_one, Items, Rows).

% Merge new evidence into the existing cause. The count must equal the old count
% plus the episodes not already cited, or the whole batch changes nothing.
mm_failure_restructure_one(['FailureEvidence',Ids], ['FailureCause',Command,Reason,Count,All]) :-
    mm_failure_evidence(Ids, Session, Command, Reason),
    (retract(mm_failure_cause(Session, Command, Reason, Old)) -> true ; Old = []),
    subtract(Ids, Old, New),
    append(Old, New, All), length(All, Count),
    length(Old, Before), length(New, Added), Count =:= Before + Added,
    assertz(mm_failure_cause(Session, Command, Reason, All)).

% Example: hostFailureCauses(Rows) lists this session's causes without episode IDs.
hostFailureCauses(Rows) :-
    with_mutex(omegaclaw_dispatch,
        (   nb_current('&operation-context', ['OperationContext',Session,_,_])
        ->  findall(['FailureCause',Command,Reason,Count],
                (mm_failure_cause(Session, Command, Reason, Ids), length(Ids, Count)), Rows)
        ;   Rows = []
        )).
