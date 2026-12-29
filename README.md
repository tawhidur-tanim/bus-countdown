# London bus prediction accuracy

How far out are the countdowns at London bus stops? TfL publishes live predictions, but not when the buses really came. This saves the predictions every minute and works out the arrivals.

C# and SQL Server.

![The collector saving live predictions from TfL](docs/collector.png)

There are no accuracy results yet. The collector has only run live for a few minutes, and the SQL is tested on simulated buses.

## How it works

How it decides whether a bus came:

```mermaid
flowchart LR
    gone[Bus drops off the board] --> gap{Did the collector<br>miss a minute?}
    gap -- yes --> skip[Left out]
    gap -- no --> near{Two minutes away<br>or less?}
    near -- yes --> came[Arrived]
    near -- no --> lost[Vanished]
```

The arrival time is TfL's own last prediction, so short countdowns look better than they are.

Ten routes make a few million rows a day, so I [timed six table designs](performance/README.md). On 22.6 million simulated rows, storing the data by column took 255 MB instead of 1,070 MB.

## Run it

You need SQL Server 2019 or later, `sqlcmd`, the .NET 9 SDK and a free [TfL API key](https://api-portal.tfl.gov.uk/).

```powershell
sqlcmd -S localhost -E -C -I -b -W -v db=BusTimes -i sql/01_tables.sql
sqlcmd -S localhost -E -C -I -b -W -v db=BusTimes -i sql/02_visits.sql
$env:TFL_APP_KEY = '<your key>'
dotnet run --project collector
```

Leave it for a few hours, press Ctrl+C, then get the results:

```powershell
sqlcmd -S localhost -E -C -I -b -W -v db=BusTimes -i sql/03_accuracy.sql
```

Tests, other routes and other servers are in the [notes](docs/notes.md).

Powered by TfL Open Data. Contains OS data © Crown copyright and database rights 2016 and Geomni UK Map data © and database rights 2019.
