# Index timings

22.6 million simulated rows, SQL Server 2022 with 3 GB of memory and 4 cores, fastest of six runs.

| Design | Size | One bus, one stop, one day | One day by route |
|---|---|---|---|
| Heap | 1,070 MB | 548 ms | 659 ms |
| Clustered rowstore, page compressed | 420 MB | 662 ms | 1,765 ms |
| Rowstore + covering index | 901 MB | 0.1 ms | 1,756 ms |
| Columnstore | 255 MB | 133 ms | 63 ms |
| Columnstore, partitioned by day | 162 MB | 2.5 ms | 12 ms |
| Partitioned columnstore + covering index | 711 MB | 0.1 ms | 13 ms |

Saving 2 ms on the single bus query wasn't worth a table four times the size, so I left the covering index off.

This was a bulk load. The collector adds about 3,400 rows at a time, so the newest few hours of live data will probably be bigger and slower to read.

Deleting a day from the plain columnstore took 22.8 seconds. Truncating a one-day partition took 4 ms.

Passing `nvarchar` parameters, the .NET default for strings, took the covering index lookup from 0.1 ms to 849 ms because the columns are `varchar` and it could no longer seek.

To run it again, after `run-tests.ps1`:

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
