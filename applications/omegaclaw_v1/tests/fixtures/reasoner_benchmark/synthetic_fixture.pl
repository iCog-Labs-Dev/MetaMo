% Example: install only the simulated executor; native ownership, policy and accounting stay real.
benchmarkSyntheticInstall(true) :-
    with_mutex(omegaclaw_dispatch,
        (retract(oc_dispatch_hooks(S,R,G,E)),
         nb_setval(benchmark_synthetic_executor,E),
         assertz(oc_dispatch_hooks(S,R,G,benchmarkSyntheticExecute)))).

% Example: restore the production executor after actual dispatch, before the next capture.
benchmarkSyntheticRestore(true) :-
    with_mutex(omegaclaw_dispatch,
        (retract(oc_dispatch_hooks(S,R,G,_)),
         nb_getval(benchmark_synthetic_executor,E),
         assertz(oc_dispatch_hooks(S,R,G,E)), nb_delete(benchmark_synthetic_executor))).

% Example: a definite simulated tool failure is an executed Error and consumes its unit charge.
benchmarkSyntheticExecute(_,['read-file',Path],Result) :-
    py_call(synthetic_world:execute(Path),[_Tag,Success,Value]),
    (string(Value) -> Text=Value ; atom_string(Value,Text)),
    (Success=:=1 -> Result=Text ; Result=['Error','SyntheticFailure',Text]).
