-- Run load_designs.sql first.
use $(db);
go
if db_name() <> 'BusTest' throw 50000, 'Use BusTest, not a real database.', 1;
drop table if exists dbo.timing;
create table dbo.timing (query varchar(30), design varchar(30), elapsed_ms decimal(10, 1), reads bigint,
                         segments_read bigint, segments_skipped bigint, answer varchar(60));
go
-- Runs each query seven times. The newid comment is there to find the query again in the stats view.
create or alter procedure dbo.time_query @query varchar(30), @design varchar(30), @sql nvarchar(max)
as
set nocount on;
declare @i int = 0, @answer varchar(60), @id varchar(36) = newid();
set @sql = concat('/* ', @id, ' */ ', replace(@sql, '{t}', concat('dbo.', @design)));
while @i < 7
begin
    exec sp_executesql @sql, N'@answer varchar(60) output', @answer output;
    insert into dbo.timing
    select @query, @design, s.last_elapsed_time / 1000.0, s.last_logical_reads,
           s.last_columnstore_segment_reads, s.last_columnstore_segment_skips, @answer
    from sys.dm_exec_query_stats s
    cross apply sys.dm_exec_sql_text(s.sql_handle) t
    where t.text like '%' + @id + '%' and t.text not like '%dm_exec_query_stats%';
    set @i += 1;
end;
go
declare @design varchar(30);
declare designs cursor local fast_forward for
    select name from (values ('p_heap'), ('p_row'), ('p_row_covering'), ('p_columnstore'), ('p_partitioned'), ('p_both')) d (name);
open designs;
fetch next from designs into @design;
while @@fetch_status = 0
begin
    exec dbo.time_query 'one bus, one stop', @design,
        N'select @answer = concat(count(*), '' '', max(expected_arrival)) from {t}
          where vehicle_id = ''BUS512'' and stop_id = ''STOP5-20'' and captured_at >= ''20270106'' and captured_at < ''20270107''';
    exec dbo.time_query 'one day by route', @design,
        N'select @answer = concat(count(*), '' '', sum(total)) from (
              select line_id, sum(convert(bigint, seconds_to_stop)) as total from {t}
              where captured_at >= ''20270106'' and captured_at < ''20270107'' group by line_id) d';
    exec dbo.time_query 'varchar parameter', @design,
        N'declare @bus varchar(12) = ''BUS512'', @stop varchar(16) = ''STOP5-20'';
          select @answer = concat(count(*), '' '', max(expected_arrival)) from {t}
          where vehicle_id = @bus and stop_id = @stop and captured_at >= ''20270106'' and captured_at < ''20270107''';
    exec dbo.time_query 'nvarchar parameter', @design,
        N'declare @bus nvarchar(12) = N''BUS512'', @stop nvarchar(16) = N''STOP5-20'';
          select @answer = concat(count(*), '' '', max(expected_arrival)) from {t}
          where vehicle_id = @bus and stop_id = @stop and captured_at >= ''20270106'' and captured_at < ''20270107''';
    fetch next from designs into @design;
end;
go
-- The middle run of the seven, with the fastest and slowest.
with ranked as (
    select *, row_number() over (partition by query, design order by elapsed_ms) as position,
           min(elapsed_ms) over (partition by query, design) as fastest,
           max(elapsed_ms) over (partition by query, design) as slowest
    from dbo.timing
)
select query, design, elapsed_ms, fastest, slowest, reads, segments_read, segments_skipped, answer
from ranked where position = 4 order by query, design;

select object_name(object_id) as design, cast(sum(used_page_count) / 128.0 as int) as size_mb
from sys.dm_db_partition_stats
where object_name(object_id) like 'p[_]%'
group by object_id
order by design;
go
-- Remove the oldest day both ways. Partition 2 is 4 January.
declare @t datetime2 = sysdatetime();
delete from dbo.p_columnstore where captured_at < '20270105';
declare @delete_ms int = datediff(millisecond, @t, sysdatetime());
set @t = sysdatetime();
truncate table dbo.p_partitioned with (partitions (2));
select @delete_ms as delete_ms, datediff(millisecond, @t, sysdatetime()) as truncate_partition_ms,
       (select count(*) from dbo.p_columnstore) as rows_left_after_delete,
       (select count(*) from dbo.p_partitioned) as rows_left_after_truncate;
go
