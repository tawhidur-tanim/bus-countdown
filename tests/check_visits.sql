-- Run after simulate.sql. Cuts a 20-minute outage out of the data and loads it in
-- uneven slices. The result should match one full run and the known arrivals.
use $(db);
go
if db_name() <> 'BusTest' throw 50000, 'Use BusTest, not a real database.', 1;
set nocount on;

delete from dbo.prediction where captured_at >= '20270105 12:00' and captured_at < '20270105 12:20';
delete from dbo.poll       where captured_at >= '20270105 12:00' and captured_at < '20270105 12:20';
truncate table dbo.visit;
update dbo.load_state set done_to = '20000101';

exec dbo.update_visits '20270104 07:13';
exec dbo.update_visits '20270104 07:14';
exec dbo.update_visits '20270105 11:59';
exec dbo.update_visits '20270105 12:21';
exec dbo.update_visits '20270106 18:00';
exec dbo.update_visits;
exec dbo.update_visits;
drop table if exists #sliced, #outcome;
select * into #sliced from dbo.visit;

truncate table dbo.visit;
update dbo.load_state set done_to = '20000101';
exec dbo.update_visits;

declare @differences int =
       (select count(*) from (select * from #sliced except select * from dbo.visit) x)
     + (select count(*) from (select * from dbo.visit except select * from #sliced) x);

select (select count(*) from #sliced)   as sliced_visits,
       (select count(*) from dbo.visit) as full_run_visits,
       @differences as differences;

-- A bus stops here on several trips, so compare with the arrival closest to the last prediction.
select v.outcome, t.vanishes as really_vanished, count(*) as visits,
       max(abs(datediff(second, v.last_expected, t.arrived_at))) as max_error_sec
into #outcome
from dbo.visit v
cross apply (select top (1) vanishes, dateadd(second, arrive_sec, '20270104') as arrived_at
             from dbo.true_visit t
             where t.vehicle_id = v.vehicle_id and t.stop_id = v.stop_id
             order by abs(datediff(second, v.last_expected, dateadd(second, arrive_sec, '20270104')))) t
group by v.outcome, t.vanishes;

select * from #outcome order by outcome, really_vanished;

if @differences > 0
    throw 50001, 'The sliced run does not match the full run.', 1;
if exists (select 1 from #outcome
           where (outcome = 'arrived' and really_vanished = 1) or (outcome = 'vanished' and really_vanished = 0)
              or (outcome = 'arrived' and max_error_sec > 60))
    throw 50002, 'Some visits have the wrong outcome.', 1;
if not exists (select 1 from #outcome where outcome = 'arrived')
   or not exists (select 1 from #outcome where outcome = 'vanished')
    throw 50003, 'No arrived or no vanished visits to check.', 1;
if exists (select 1 from dbo.true_visit t
           where t.arrive_sec < 4 * 86400
             and not exists (select 1 from dbo.visit v
                             where v.vehicle_id = t.vehicle_id and v.stop_id = t.stop_id
                               and abs(datediff(second, v.last_expected, dateadd(second, t.arrive_sec, '20270104'))) < 1800))
    throw 50004, 'Some visits are missing.', 1;
print 'All checks passed.';
go
