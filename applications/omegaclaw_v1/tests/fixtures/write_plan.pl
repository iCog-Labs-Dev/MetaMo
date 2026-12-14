% Test-only views of write resolution, imported into MeTTa by write_plan_test.

% Example: writeFixtureResolvedWrites(Rows) lists the write commands that
% resolution offers for execute-skill; a bare root binding must offer none.
writeFixtureResolvedWrites(Rows) :-
    findall(Command,
            ( mm_dispatch_resolve(['AdmissionRequest','propose-candidate',
                                   'current-frame','execute-skill'], Command, _),
              Command = [Skill|_], memberchk(Skill, ['write-file','append-file']) ),
            Rows).

% Example: writeFixtureExecute(['write-file',"/etc/x","a"], R) runs the dispatch
% execute hook directly, as Core does after admission.
writeFixtureExecute(Quoted, Result) :-
    ( Quoted = [quote,Command] -> true ; Command = Quoted ),
    mm_dispatch_execute(_, Command, Result).

% Example: writeFixtureEpisodeCommands(Rows) lists recorded write commands; each
% keeps its path but never its content.
writeFixtureEpisodeCommands(Rows) :-
    findall(Command,
            ( mm_episode(_,_,_,Command,_,_,_), Command = [Skill|_],
              memberchk(Skill, ['write-file','append-file']) ),
            Rows).

% Example: writeFixtureEvidencePaths(Paths) gives the paths of the completed
% plan's answer evidence, reads and writes alike, in plan order.
writeFixtureEvidencePaths(Paths) :-
    mm_response_context(_, Owner),
    mm_response_continuation(Owner, _, Paths, _, _).
