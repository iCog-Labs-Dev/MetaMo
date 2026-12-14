% Trusted test adapter: real episode log and replay worker, local memory store.
:- dynamic replay_fixture_stored/2.

% Example: replayFixtureEpisode('Failure', "a.txt", 7, R) records a failed read with ticket 7.
replayFixtureEpisode(Status, Path, Ticket, Result) :-
    nb_current('&operation-context', Context),
    replay_fixture_dispatch(Status, Dispatch),
    hostRecordEpisode(['OperationOutcome',['OperationDecision',Context,respond,['read-file',Path],Ticket],
        ['attempted-command',['read-file',Path]],Status,Dispatch], Result).
replay_fixture_dispatch('Failure', ['DispatchResult','Executed','Feasible',['Error',"FileUnavailable",'read-file']]).
replay_fixture_dispatch('Success', ['DispatchResult','Executed','Feasible',"contents"]).

% Example: a maintenance outcome never becomes an episode.
replayFixtureMaintenanceEpisode(Result) :-
    nb_current('&operation-context', Context),
    hostRecordEpisode(['OperationOutcome',['OperationDecision',Context,defer,['host-maintenance','memory-rent'],1],
        ['attempted-command',['host-maintenance','memory-rent']],'Success',
        ['DispatchResult','Executed','Feasible',['MaintenanceCompleted','memory-rent',"r",1,['MemoryRentAccounted',1]]]],
        Result).

% Example: replayFixtureQueue("replay-1", ["episode-1"], R) queues one replay item.
replayFixtureQueue(Id, Episodes, Result) :-
    findall(['ReplayEpisode',E], member(E, Episodes), Items),
    mm_maintenance_queue('episode-replay', Id, Items, Result).

% Local store: returns record-N and keeps the text for inspection.
replayFixtureStore(Text, Id) :-
    aggregate_all(count, replay_fixture_stored(_,_), Count), N is Count+1,
    format(string(Id), "record-~d", [N]), assertz(replay_fixture_stored(Id, Text)).
replayFixtureStored(Count) :- aggregate_all(count, replay_fixture_stored(_,_), Count).
replayFixtureStoredText(Id, Text) :- replay_fixture_stored(Id, Text).
% A store that fails, as an unavailable backend would.
replayFixtureFailingStore(_, _) :- fail.
