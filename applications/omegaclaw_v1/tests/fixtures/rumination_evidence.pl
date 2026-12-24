% Trusted test adapter: queue failure evidence through the production queue.
% Example: evidenceFixtureQueue("cause-1", ["episode-1","episode-2"], R)
evidenceFixtureQueue(Id, Episodes, Result) :-
    mm_maintenance_queue('evidence-restructuring', Id, [['FailureEvidence',Episodes]], Result).

% Records two failed reads of each of Count new files and queues one batch with
% one evidence item per file, through the production queue.
% Example: evidenceFixtureGroups("cause-many", 9, R) queues nine evidence items.
evidenceFixtureGroups(Id, Count, Result) :-
    numlist(1, Count, Numbers),
    maplist(evidence_fixture_group, Numbers, Items),
    mm_maintenance_queue('evidence-restructuring', Id, Items, Result).

% Example: evidence_fixture_group(3, ['FailureEvidence',[E1,E2]]) for two failed reads of "g3.txt".
evidence_fixture_group(N, ['FailureEvidence',[First,Second]]) :-
    format(string(Path), "g~d.txt", [N]),
    Ticket is 100 + 2*N, Next is Ticket + 1,
    replayFixtureEpisode('Failure', Path, Ticket, ['EpisodeRecorded',First,_]),
    replayFixtureEpisode('Failure', Path, Next, ['EpisodeRecorded',Second,_]).
