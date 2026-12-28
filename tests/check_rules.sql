-- A few buses made up by hand, one for each rule in update_visits.
use $(db);
go
if db_name() <> 'BusTest' throw 50000, 'Use BusTest, not a real database.', 1;
set nocount on;
truncate table dbo.prediction;
truncate table dbo.poll;
truncate table dbo.visit;
update dbo.load_state set done_to = '20000101';

declare @start datetime2(0) = '20270104 09:00';

-- A poll every minute from 9:00 to 10:30, except 9:20.
insert into dbo.poll
select dateadd(minute, value, @start), 1
from (select top (91) row_number() over (order by object_id) - 1 as value from sys.all_objects) m
where value <> 20;

-- On the board from one minute to another, and due this many seconds after 9:00.
drop table if exists #bus;
create table #bus (bus varchar(12), from_minute int, to_minute int, due int);
insert into #bus values
('119 LEFT',   0, 10,  719),
('121 LEFT',   0, 10,  721),
('POLL MISSED', 5, 19, 1380),
('OFF 11 MIN', 0, 10, 2460), ('OFF 11 MIN', 21, 40, 2460),
('OFF 20 MIN', 0, 10, 2460), ('OFF 20 MIN', 30, 40, 2460),
('NEXT TRIP',  0,  5,  330), ('NEXT TRIP',   6, 29, 1800);

insert into dbo.prediction (captured_at, line_id, vehicle_id, stop_id, expected_arrival, seconds_to_stop)
select p.captured_at, 'R1', b.bus, 'STOP', dateadd(second, b.due, @start),
       datediff(second, p.captured_at, dateadd(second, b.due, @start))
from #bus b
join dbo.poll p on p.captured_at between dateadd(minute, b.from_minute, @start) and dateadd(minute, b.to_minute, @start);

exec dbo.update_visits '20280101';   -- a date in the future should stop at the last poll

drop table if exists #answer;
select e.bus, e.expected, v.actual
into #answer
from (values ('119 LEFT', 'arrived'), ('121 LEFT', 'vanished'), ('POLL MISSED', 'interrupted'),
             ('OFF 11 MIN', 'arrived'), ('OFF 20 MIN', 'vanished, arrived'), ('NEXT TRIP', 'arrived, arrived')) e (bus, expected)
left join (select vehicle_id, string_agg(outcome, ', ') within group (order by first_seen) as actual
           from dbo.visit group by vehicle_id) v on v.vehicle_id = e.bus;

select * from #answer;
if exists (select 1 from #answer where actual is null or actual <> expected)
    throw 50010, 'A visit rule gave the wrong answer.', 1;
if (select done_to from dbo.load_state) <> '20270104 10:30'
    throw 50011, 'Loading went past the last poll.', 1;
print 'Rule checks passed.';
go
