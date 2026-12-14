% Test-only views of write resolution, imported into MeTTa by write_plan_test.

% Example: writeFixtureResolvedWrites(Rows) lists the write commands that
% resolution offers for execute-skill; a bare root binding must offer none.
writeFixtureResolvedWrites(Rows) :-
    findall(Command,
            ( mm_dispatch_resolve(['AdmissionRequest','propose-candidate',
                                   'current-frame','execute-skill'], Command, _),
              Command = [Skill|_], memberchk(Skill, ['write-file','append-file']) ),
            Rows).
