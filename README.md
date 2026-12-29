# London bus prediction accuracy

TfL publishes live bus predictions but not when the buses actually arrived. A small C# program saves the predictions for ten routes every minute, and SQL Server works out how far out they were and how often a bus dropped off the board early.

There are no accuracy results yet, as the collector has only run live for a few minutes. The SQL is tested on simulated data, which is tidier than the real feed.

## Running it

You need SQL Server 2019 or later, `sqlcmd`, the .NET 9 SDK and a free [TfL API key](https://api-portal.tfl.gov.uk/). In PowerShell:

```powershell
sqlcmd -S localhost -E -C -I -b -W -v db=BusTimes -i sql/01_tables.sql
sqlcmd -S localhost -E -C -I -b -W -v db=BusTimes -i sql/02_visits.sql
$env:TFL_APP_KEY = '<your key>'
dotnet run --project collector
```

The collector uses `localhost` and your Windows login, and Ctrl+C stops it. To change the server or the routes, set `BUS_DB` (a connection string) or `BUS_LINES`. Only use a server you trust, because the scripts don't check its certificate. Ten routes is a few million rows a day.

Leave it for a few hours, then get the results:

```powershell
sqlcmd -S localhost -E -C -I -b -W -v db=BusTimes -i sql/03_accuracy.sql
```

## How arrivals are worked out

`sql/02_visits.sql` groups the predictions into visits (one bus, one stop, one trip), reading only what is new since the last run. If a bus was two minutes away or less when last seen, I count it as arrived at the predicted time. Any that dropped off earlier are counted as vanished, though they may still have come. Visits cut off by a gap in collection are left out.

TfL can send the same reply for up to a minute, so the time left is worked out from the predicted arrival, not TfL's own countdown.

Short countdowns look better than they are, because the arrival time is TfL's own last prediction.

## Table design

The predictions table is a columnstore with weekly partitions. I timed six designs on the simulated data, and partitioned by day it took about 150 MB against 1,070 MB for a plain heap. The timings are in [performance](performance/README.md).

## Tests

`dotnet test collector-tests` covers the parsing. The SQL tests take a few minutes and use their own database, `BusTest`:

```powershell
powershell -ExecutionPolicy Bypass -File run-tests.ps1
```

A few hand-made buses check each rule. On simulated buses with a 20-minute outage, every arrived or vanished visit was right, and loading in slices matched one full run.

Powered by TfL Open Data. Contains OS data © Crown copyright and database rights 2016 and Geomni UK Map data © and database rights 2019.
