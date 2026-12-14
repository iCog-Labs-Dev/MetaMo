% Test adapter: mark the prepared answer as already dispatched with an uncertain result.
% Example: answerFixtureAttempted(true) records one pending Core dispatch result.
answerFixtureAttempted(true) :-
    assertz(oc_dispatch_result('answer-fixture-ticket', [send,"No file tools are available here."],
        ['DispatchResult','Unobserved','ExecutionUncertain',none])).
