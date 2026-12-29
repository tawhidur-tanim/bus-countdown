# Notes

## Visits

A visit is one bus at one stop on one trip. `sql/02_visits.sql` works them out, reading only what is new since the last run. A bus counted as vanished may still have come.

## Tests

```powershell
dotnet test collector-tests
powershell -ExecutionPolicy Bypass -File run-tests.ps1
```

The second takes a few minutes. It simulates four days of buses with a 20-minute outage, and checks every arrived or vanished visit against the true answer. It clears and refills its own database, `BusTest`.

## Other routes or another server

To change the routes, set `BUS_LINES`, for example `$env:BUS_LINES = '25,38,73'`.

For another server, set `BUS_DB` (a connection string) and use the same name after `-S`. The certificate isn't checked, so only use a server you trust.
