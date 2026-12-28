use $(db);
go
exec dbo.update_visits;
go
-- Positive error = the bus came later than predicted.
-- The last prediction is used as the arrival time, and the one before may be the same reply,
-- so both are left out here.
create or alter view dbo.prediction_error as
select p.line_id, p.captured_at,
       case when p.seconds_to_stop <  300 then '1. under 5 min'
            when p.seconds_to_stop <  600 then '2. 5 to 10 min'
            when p.seconds_to_stop < 1200 then '3. 10 to 20 min'
            else '4. 20 min or more' end as countdown,
       datediff(second, p.expected_arrival, v.last_expected) / 60.0 as error_min
from dbo.visit v
join dbo.prediction p on p.vehicle_id = v.vehicle_id and p.stop_id = v.stop_id and p.line_id = v.line_id
                     and p.captured_at >= v.first_seen and p.captured_at < dateadd(second, -90, v.last_seen)
where v.outcome = 'arrived';
go
-- 90% of buses came no later than p90_error_min after the predicted time.
with ranked as (
    select countdown, error_min,
           row_number() over (partition by countdown order by error_min) as position,
           count(*)     over (partition by countdown) as predictions
    from dbo.prediction_error
)
select countdown, count(*) as predictions,
       cast(min(case when position >= 0.5 * predictions then error_min end) as decimal(5, 1)) as median_error_min,
       cast(min(case when position >= 0.9 * predictions then error_min end) as decimal(5, 1)) as p90_error_min
from ranked
group by countdown
order by countdown;

select line_id,
       count(*) as visits,
       sum(case when outcome = 'vanished' then 1 else 0 end) as vanished,
       cast(100.0 * sum(case when outcome = 'vanished' then 1 else 0 end) / count(*) as decimal(5, 1)) as pct_vanished
from dbo.visit
where outcome in ('arrived', 'vanished')
group by line_id
order by line_id;
go
