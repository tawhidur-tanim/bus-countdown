# Index timings

22.6 million simulated rows on my laptop (SQL Server 2019, i5-11400H, 16 GB of memory). I loaded the tables three times and ran each query seven times per load. These are the middle times.

| Design | Size | One bus, one stop, one day | One day by route |
|---|---|---|---|
| Heap | 1,070 MB | 449 ms | 521 ms |
| Clustered rowstore, page compressed | 420 MB | 579 ms | 1,286 ms |
| Rowstore + covering index | 901 MB | 0.2 ms | 1,149 ms |
| Columnstore | 255 MB | 9.5 ms | 17.7 ms |
| Columnstore, partitioned by day | 149 MB | 2.9 ms | 7.5 ms |
| Partitioned columnstore + covering index | 697 MB | 0.2 ms | 7.2 ms |

Saving about 3 ms on the single bus query wasn't worth a table more than four times the size, so I left the covering index off.

This was a bulk load, with every columnstore row compressed before timing. The collector adds about 3,400 rows at a time, so the newest few hours of live data will probably be bigger and slower to read.

Deleting a day from the plain columnstore took 20.6 seconds. Truncating a one-day partition took 4 ms.

Passing `nvarchar` parameters, the .NET default for strings, slowed the single bus query on the partitioned columnstore from 2.8 ms to 139 ms, because the columns are `varchar` and SQL Server has to convert them. On the rowstore with the covering index it went from 0.2 ms to 12.5 ms.

To run it again, after `run-tests.ps1` and with an administrator login:

```powershell
sqlcmd -S localhost -E -C -I -b -W -v db=BusTest -i performance/load_designs.sql
sqlcmd -S localhost -E -C -I -b -W -v db=BusTest -i performance/compare_indexes.sql
```

## Loading visits

On SQL Server 2019, `update_visits` was slow when a big load followed a small one. It reused the plan and the memory from the small load, so the sorts spilled to disk.

It now gets a new plan for each load and sorts fewer rows. I timed one 12-hour load of 2.8 million predictions, straight after a one-minute load:

| Version | Time |
|---|---|
| Before | stopped after 2 minutes |
| After | 5 seconds |
