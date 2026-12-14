% Trusted test adapter: queue failure evidence through the production queue.
% Example: evidenceFixtureQueue("cause-1", ["episode-1","episode-2"], R)
evidenceFixtureQueue(Id, Episodes, Result) :-
    mm_maintenance_queue('evidence-restructuring', Id, [['FailureEvidence',Episodes]], Result).
