-- Four days of made-up predictions where the real arrival is known.
-- 10 routes, 40 buses each, a 30-stop trip every 90 minutes. 1 trip in 10 vanishes part way.
use $(db);
go
if db_name() = 'BusTimes' throw 50000, 'Use a test database, not BusTimes.', 1;
go
truncate table dbo.prediction;
truncate table dbo.poll;
truncate table dbo.visit;
update dbo.load_state set done_to = '20000101';
drop table if exists dbo.true_visit;

declare @start datetime2(0) = '20270104', @minutes int = 4 * 1440;

drop table if exists #number;
create table #number (value int not null primary key);   -- 0 to 5759, also used for the minutes
insert into #number
select top (@minutes) row_number() over (order by (select null)) - 1
from sys.all_objects a cross join sys.all_objects b;

with trip as (
    select l.value as line_no, b.value as bus_no, t.value as trip_no,
           t.value * 5400 + b.value * 135 as start_sec,
           convert(binary(4), hashbytes('MD5', concat(l.value, '-', b.value, '-', t.value))) as h
    from #number l
    cross join #number b
    cross join #number t
    where l.value between 1 and 10 and b.value < 40 and t.value < 64
),
trip2 as (
    select line_no, bus_no, trip_no, start_sec,
           convert(int, substring(h, 1, 1)) / 255.0 * 0.35 as late,
           case when convert(int, substring(h, 2, 1)) < 26
                then 5 + convert(int, substring(h, 3, 1)) % 20 else 99 end as gone_from_stop
    from trip
)
select concat('R', line_no) as line_id, concat('BUS', line_no * 100 + bus_no) as vehicle_id,
       concat('STOP', line_no, '-', s.value) as stop_id, trip_no, late,
       convert(int, start_sec + s.value * 120 * (1 + late)) as arrive_sec,
       case when s.value >= gone_from_stop then 1 else 0 end as vanishes
into dbo.true_visit
from trip2
join #number s on s.value between 1 and 30;

-- Late buses look too early at first, less so as they get close.
-- Vanishing buses drop out six minutes before they were due.
insert into dbo.prediction with (tablock) (captured_at, line_id, vehicle_id, stop_id, expected_arrival, seconds_to_stop)
select dateadd(minute, m.value, @start), v.line_id, v.vehicle_id, v.stop_id,
       dateadd(second, m.value * 60 + p.seconds, @start), p.seconds
from dbo.true_visit v
join #number m on m.value between (v.arrive_sec - 1800) / 60 + 1 and v.arrive_sec / 60
cross apply (select v.arrive_sec - m.value * 60 as remaining) r
cross apply (select convert(int, r.remaining / (1 + v.late * r.remaining / 1800)) as seconds) p
where v.arrive_sec < @minutes * 60 + 1800
  and (v.vanishes = 0 or r.remaining >= 360)
order by m.value;

insert into dbo.poll
select captured_at, count(*) from dbo.prediction group by captured_at;
select count(*) as polls, sum(row_count) as predictions from dbo.poll;
go
create clustered index cx_true_visit on dbo.true_visit (vehicle_id, stop_id, arrive_sec);
go
