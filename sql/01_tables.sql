if db_id('$(db)') is null create database $(db);
go
alter database $(db) set recovery simple;
go
use $(db);
go
-- Weekly partitions, so old weeks can be truncated instead of deleted.
-- Add boundaries before they run out: a columnstore partition with rows in it can't be split.
if not exists (select 1 from sys.partition_functions where name = 'pf_week')
begin
    declare @weeks nvarchar(max);
    select @weeks = string_agg(convert(nvarchar(max), quotename(convert(char(8), dateadd(week, value, '20261221'), 112), '''')), ', ')
                    within group (order by value)
    from (select top (104) row_number() over (order by object_id) - 1 as value from sys.all_objects) w;
    exec ('create partition function pf_week (datetime2(0)) as range right for values (' + @weeks + ')');
    create partition scheme ps_week as partition pf_week all to ([PRIMARY]);
end;
go
-- All times are UTC.
if object_id('dbo.prediction') is null
create table dbo.prediction (
    captured_at      datetime2(0) not null,
    line_id          varchar(10)  not null,
    vehicle_id       varchar(12)  not null,
    stop_id          varchar(16)  not null,
    expected_arrival datetime2(0) not null,
    seconds_to_stop  int          not null,
    index cci_prediction clustered columnstore
) on ps_week (captured_at);

-- One row per successful poll. A gap here means the collector was down.
if object_id('dbo.poll') is null
create table dbo.poll (
    captured_at datetime2(0) not null primary key,
    row_count   int          not null
);

if object_id('dbo.visit') is null
create table dbo.visit (
    vehicle_id    varchar(12)  not null,
    stop_id       varchar(16)  not null,
    line_id       varchar(10)  not null,
    first_seen    datetime2(0) not null,
    last_seen     datetime2(0) not null,
    last_expected datetime2(0) not null,
    last_seconds  int          not null,
    outcome       varchar(12)  not null,   -- open, arrived, vanished, interrupted
    constraint pk_visit primary key (vehicle_id, stop_id, line_id, first_seen),
    index ix_visit_open (last_seen) where outcome = 'open'
);

if object_id('dbo.load_state') is null
begin
    create table dbo.load_state (done_to datetime2(0) not null);
    insert into dbo.load_state values ('20000101');
end;
go
