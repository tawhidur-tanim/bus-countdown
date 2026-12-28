use $(db);
go
-- A visit is one bus at one stop on one trip.
-- Open visits are read back in because the new rows may carry on from them.
create or alter procedure dbo.update_visits @to datetime2(0) = null
as
set nocount, xact_abort on;
begin transaction;

declare @from datetime2(0) = (select done_to from dbo.load_state with (updlock, holdlock));
declare @newest datetime2(0) = (select max(captured_at) from dbo.poll);
if @to is null or @newest is null or @to > @newest set @to = @newest;

with source as (
    select vehicle_id, stop_id, line_id, captured_at, expected_arrival, seconds_to_stop,
           convert(datetime2(0), null) as open_since
    from dbo.prediction
    where captured_at > @from and captured_at <= @to
    union all
    select vehicle_id, stop_id, line_id, last_seen, last_expected, last_seconds, first_seen
    from dbo.visit
    where outcome = 'open'
),
steps as (
    select *,
           lag(captured_at)       over (partition by vehicle_id, stop_id, line_id order by captured_at) as previous_capture,
           lag(expected_arrival)  over (partition by vehicle_id, stop_id, line_id order by captured_at) as previous_expected,
           lead(captured_at)      over (partition by vehicle_id, stop_id, line_id order by captured_at) as next_capture,
           lead(expected_arrival) over (partition by vehicle_id, stop_id, line_id order by captured_at) as next_expected
    from source
),
edges as (
    -- new visit if the bus was off the board for 15 minutes or its prediction jumped by 15.
    -- TfL only looks 30 minutes ahead, so a bigger jump would never show up
    select *,
           case when datediff(second, previous_capture, captured_at) <= 900
                 and abs(datediff(second, previous_expected, expected_arrival)) <= 900
                then 0 else 1 end as is_first,
           case when datediff(second, captured_at, next_capture) <= 900
                 and abs(datediff(second, expected_arrival, next_expected)) <= 900
                then 0 else 1 end as is_last
    from steps
),
visits as (
    -- only the first and last row of each visit are needed from here
    select *,
           case when is_first = 1 then coalesce(open_since, captured_at)
                else lag(coalesce(open_since, captured_at)) over (partition by vehicle_id, stop_id, line_id order by captured_at)
                end as first_seen
    from edges
    where is_first = 1 or is_last = 1
)
select vehicle_id, stop_id, line_id, first_seen, captured_at as last_seen,
       expected_arrival as last_expected, seconds_to_stop as last_seconds,
       case when next_capture is not null or datediff(second, captured_at, @to) > 900
            then 1 else 0 end as is_closed
into #visit
from visits
where is_last = 1
option (recompile);   -- load sizes vary a lot, and a plan made for a small one is very slow on a big one

-- The collector polls every minute. If the next poll was missed, we don't know if the bus came.
select v.vehicle_id, v.stop_id, v.line_id, v.first_seen, v.last_seen, v.last_expected, v.last_seconds,
       case when v.is_closed = 0 then 'open'
            when datediff(second, v.last_seen, n.next_poll) > 90 then 'interrupted'
            when v.last_seconds <= 120 then 'arrived'
            else 'vanished' end as outcome
into #result
from #visit v
join (select captured_at, lead(captured_at) over (order by captured_at) as next_poll from dbo.poll) n
  on n.captured_at = v.last_seen;

update v
set last_seen = r.last_seen, last_expected = r.last_expected, last_seconds = r.last_seconds, outcome = r.outcome
from dbo.visit v
join #result r on r.vehicle_id = v.vehicle_id and r.stop_id = v.stop_id
              and r.line_id = v.line_id and r.first_seen = v.first_seen;

insert into dbo.visit (vehicle_id, stop_id, line_id, first_seen, last_seen, last_expected, last_seconds, outcome)
select r.vehicle_id, r.stop_id, r.line_id, r.first_seen, r.last_seen, r.last_expected, r.last_seconds, r.outcome
from #result r
where not exists (select 1 from dbo.visit v
                  where v.vehicle_id = r.vehicle_id and v.stop_id = r.stop_id
                    and v.line_id = r.line_id and v.first_seen = r.first_seen);

update dbo.load_state set done_to = @to where done_to < @to;
commit;
go
