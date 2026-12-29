-- Copies the simulated predictions into six table designs. Takes about 10 minutes.
use $(db);
go
if db_name() <> 'BusTest' throw 50000, 'Use BusTest, not a real database.', 1;
drop table if exists dbo.p_heap, dbo.p_row, dbo.p_row_covering, dbo.p_columnstore, dbo.p_partitioned, dbo.p_both;
if exists (select 1 from sys.partition_schemes where name = 'ps_day') drop partition scheme ps_day;
if exists (select 1 from sys.partition_functions where name = 'pf_day') drop partition function pf_day;
create partition function pf_day (datetime2(0)) as range right for values ('20270104', '20270105', '20270106', '20270107', '20270108');
create partition scheme ps_day as partition pf_day all to ([PRIMARY]);
go
select * into dbo.p_heap from dbo.prediction option (maxdop 1);

select * into dbo.p_row from dbo.p_heap where 1 = 0;
create clustered index cx on dbo.p_row (captured_at, line_id, vehicle_id, stop_id) with (data_compression = page);
insert into dbo.p_row with (tablock) select * from dbo.p_heap;

select * into dbo.p_row_covering from dbo.p_heap where 1 = 0;
create clustered index cx on dbo.p_row_covering (captured_at, line_id, vehicle_id, stop_id) with (data_compression = page);
insert into dbo.p_row_covering with (tablock) select * from dbo.p_heap;
create index ix_bus_stop on dbo.p_row_covering (vehicle_id, stop_id, captured_at)
    include (line_id, expected_arrival, seconds_to_stop) with (data_compression = page);

select * into dbo.p_columnstore from dbo.p_heap where 1 = 0;
create clustered columnstore index cci on dbo.p_columnstore;
insert into dbo.p_columnstore with (tablock) select * from dbo.p_heap order by captured_at option (maxdop 1);

create table dbo.p_partitioned (captured_at datetime2(0) not null, line_id varchar(10) not null, vehicle_id varchar(12) not null,
    stop_id varchar(16) not null, expected_arrival datetime2(0) not null, seconds_to_stop int not null,
    index cci clustered columnstore) on ps_day (captured_at);
insert into dbo.p_partitioned with (tablock) select * from dbo.p_heap order by captured_at option (maxdop 1);

create table dbo.p_both (captured_at datetime2(0) not null, line_id varchar(10) not null, vehicle_id varchar(12) not null,
    stop_id varchar(16) not null, expected_arrival datetime2(0) not null, seconds_to_stop int not null,
    index cci clustered columnstore) on ps_day (captured_at);
insert into dbo.p_both with (tablock) select * from dbo.p_heap order by captured_at option (maxdop 1);
create index ix_bus_stop on dbo.p_both (vehicle_id, stop_id, captured_at)
    include (line_id, expected_arrival, seconds_to_stop) with (data_compression = page) on ps_day (captured_at);

-- A load can leave its last rows uncompressed, which changes the timings from one run to the next.
alter index cci on dbo.p_columnstore reorganize with (compress_all_row_groups = on);
alter index cci on dbo.p_partitioned reorganize with (compress_all_row_groups = on);
alter index cci on dbo.p_both        reorganize with (compress_all_row_groups = on);
go
