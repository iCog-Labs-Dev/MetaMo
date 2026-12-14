% Trusted test adapter: queue recharge work through the production queue.
% Example: sleepFixtureRecharge("recharge-1", 3, R) queues one request for cycle 3.
sleepFixtureRecharge(Id, Cycle, Result) :-
    mm_maintenance_queue('recharge-accounting', Id, [['RechargeRequest',Cycle]], Result).
