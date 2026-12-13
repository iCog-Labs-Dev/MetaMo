% Relation verification helpers imported into MeTTa by host/host_relation_verification.metta.

% Example: relationCreatedBefore("2026-12-01 10:00:00", "2026-12-02 09:00:00", R) gives true.
% Core writes creation times as fixed-width UTC text, so standard text order is
% chronological order. Missing, equal or non-text times are never "before".
relationCreatedBefore(First, Second, Result) :-
    (   string(First), string(Second),
        string_length(First, FirstLength), FirstLength > 0,
        string_length(Second, SecondLength), SecondLength > 0,
        First @< Second
    ->  Result = true
    ;   Result = false
    ).
