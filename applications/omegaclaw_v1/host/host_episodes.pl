% Bounded host episode log and the Sleep episode-replay worker.
%
% An episode is one accepted task outcome (never maintenance) with its own ID and
% source ticket. Replay stores one compact summary of an important episode in
% long-term memory and marks it replayed, so it is never replayed twice.
:- dynamic mm_episode/7, mm_episode_replayed/2, mm_episode_next/1.

% Example: dispatcher initialization starts an empty log at episode-1.
mm_episodes_init :-
    retractall(mm_episode(_,_,_,_,_,_,_)), retractall(mm_episode_replayed(_,_)),
    retractall(mm_episode_next(_)), assertz(mm_episode_next(1)).

% Example: hostRecordEpisode(Outcome, ['EpisodeRecorded',"episode-1",'Failure'])
% for a failed read; maintenance and unobserved outcomes give 'EpisodeIgnored'.
hostRecordEpisode(Outcome, Result) :-
    with_mutex(omegaclaw_dispatch, mm_episode_record(Outcome, Result)).

mm_episode_record(Quoted, Result) :-
    mm_unquote(Quoted, Outcome),
    Outcome = ['OperationOutcome',['OperationDecision',['OperationContext',Session,_,_],_,Quoted0,Ticket],
               _,Status,Dispatch],
    mm_unquote(Quoted0, Command), Command = [Head|_], Head \== 'host-maintenance',
    memberchk(Status, ['Success','Failure']), ground(Outcome), !,
    mm_episode_importance(Session, Status, Importance),
    retract(mm_episode_next(N)), Next is N+1, assertz(mm_episode_next(Next)),
    format(string(Id), "episode-~d", [N]),
    mm_episode_detail(Dispatch, Detail),
    assertz(mm_episode(Id,Session,Ticket,Command,Status,Detail,Importance)),
    mm_episode_bound,
    Result = ['EpisodeRecorded',Id,Importance].
mm_episode_record(_, 'EpisodeIgnored').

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
