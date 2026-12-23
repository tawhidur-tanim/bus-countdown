using System.Data;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Data.SqlClient;

string Setting(string name, string? fallback = null) =>
    Environment.GetEnvironmentVariable(name) is { Length: > 0 } value ? value
    : fallback ?? throw new InvalidOperationException($"Set the {name} environment variable.");

var connectionString = Setting("BUS_DB");
var apiBase = Setting("TFL_API", "https://api.tfl.gov.uk");
var appKey = Setting("TFL_APP_KEY", "none");
var lines = Setting("BUS_LINES");
var interval = TimeSpan.FromSeconds(int.Parse(Setting("POLL_SECONDS", "60")));

using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
if (appKey != "none") http.DefaultRequestHeaders.Add("app_key", appKey);

using var stop = new CancellationTokenSource();
Console.CancelKeyPress += (_, e) => { e.Cancel = true; stop.Cancel(); };
// docker stop sends SIGTERM
using var sigterm = PosixSignalRegistration.Create(PosixSignal.SIGTERM, c => { c.Cancel = true; stop.Cancel(); });

using var timer = new PeriodicTimer(interval);
try
{
    do
    {
        try
        {
            var now = DateTime.UtcNow;
            var capturedAt = new DateTime(now.Ticks - now.Ticks % TimeSpan.TicksPerSecond, DateTimeKind.Utc);
            var rows = await FetchAsync(capturedAt);
            await SaveAsync(capturedAt, rows);
            Console.WriteLine($"{capturedAt:u} saved {rows.Rows.Count} predictions");
        }
        catch (Exception ex) when (!stop.IsCancellationRequested)
        {
            Console.Error.WriteLine($"{DateTime.UtcNow:u} poll failed: {ex.Message}");
        }
    }
    while (await timer.WaitForNextTickAsync(stop.Token));
}
catch (OperationCanceledException) { Console.WriteLine("Stopped."); }

async Task<DataTable> FetchAsync(DateTime capturedAt)
{
    using var response = await http.GetAsync($"{apiBase}/Line/{lines}/Arrivals", stop.Token);
    response.EnsureSuccessStatusCode();
    await using var body = await response.Content.ReadAsStreamAsync(stop.Token);
    using var json = await JsonDocument.ParseAsync(body, cancellationToken: stop.Token);

    var table = new DataTable();
    table.Columns.Add("captured_at", typeof(DateTime));
    table.Columns.Add("line_id", typeof(string));
    table.Columns.Add("vehicle_id", typeof(string));
    table.Columns.Add("stop_id", typeof(string));
    table.Columns.Add("expected_arrival", typeof(DateTime));
    table.Columns.Add("seconds_to_stop", typeof(int));

    foreach (var p in json.RootElement.EnumerateArray())
    {
        table.Rows.Add(
            capturedAt,
            p.GetProperty("lineId").GetString(),
            p.GetProperty("vehicleId").GetString(),
            p.GetProperty("naptanId").GetString(),
            p.GetProperty("expectedArrival").GetDateTime().ToUniversalTime(),
            p.GetProperty("timeToStation").GetInt32());
    }
    return table;
}

// The poll row is written with the predictions, so a missing poll always means a gap in the data.
async Task SaveAsync(DateTime capturedAt, DataTable rows)
{
    await using var connection = new SqlConnection(connectionString);
    await connection.OpenAsync(stop.Token);
    await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(stop.Token);

    using (var bulk = new SqlBulkCopy(connection, SqlBulkCopyOptions.Default, transaction))
    {
        bulk.DestinationTableName = "dbo.prediction";
        foreach (DataColumn column in rows.Columns) bulk.ColumnMappings.Add(column.ColumnName, column.ColumnName);
        await bulk.WriteToServerAsync(rows, stop.Token);
    }

    await using var poll = new SqlCommand("INSERT INTO dbo.poll (captured_at, row_count) VALUES (@at, @rows)", connection, transaction);
    poll.Parameters.Add("@at", SqlDbType.DateTime2).Value = capturedAt;
    poll.Parameters.Add("@rows", SqlDbType.Int).Value = rows.Rows.Count;
    await poll.ExecuteNonQueryAsync(stop.Token);
    await transaction.CommitAsync(stop.Token);
}
