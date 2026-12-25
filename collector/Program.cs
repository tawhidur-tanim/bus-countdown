using System.Data;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Data.SqlClient;

string Setting(string name, string? fallback = null)
{
    var value = Environment.GetEnvironmentVariable(name);
    if (!string.IsNullOrEmpty(value))
        return value;
    if (fallback != null)
        return fallback;
    throw new InvalidOperationException($"Set the {name} environment variable.");
}

var connectionString = Setting("BUS_DB");
var apiBase = Setting("TFL_API", "https://api.tfl.gov.uk");
var appKey = Setting("TFL_APP_KEY", "none");
var lines = Setting("BUS_LINES");
var pollSeconds = int.Parse(Setting("POLL_SECONDS", "60"));

using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
if (appKey != "none")
    http.DefaultRequestHeaders.Add("app_key", appKey);

using var stop = new CancellationTokenSource();

// Cancel = true stops .NET killing the process straight away, so the loop can finish.
Console.CancelKeyPress += (sender, e) =>
{
    e.Cancel = true;
    stop.Cancel();
};

// docker stop sends SIGTERM, which CancelKeyPress doesn't catch
using var sigterm = PosixSignalRegistration.Create(PosixSignal.SIGTERM, context =>
{
    context.Cancel = true;
    stop.Cancel();
});

using var timer = new PeriodicTimer(TimeSpan.FromSeconds(pollSeconds));
try
{
    do
    {
        try
        {
            // captured_at is DATETIME2(0), so drop the fraction of a second here
            var now = DateTime.UtcNow;
            var ticksOverSecond = now.Ticks % TimeSpan.TicksPerSecond;
            var capturedAt = now.AddTicks(-ticksOverSecond);

            var rows = await FetchAsync(capturedAt);
            // an empty poll would make every bus look as if it had vanished
            if (rows.Rows.Count == 0)
                throw new InvalidOperationException("TfL returned no predictions.");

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
// Stopping in the middle of a save can throw SqlException as well as OperationCanceledException
catch (Exception) when (stop.IsCancellationRequested)
{
    Console.WriteLine("Stopped.");
}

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

// Same transaction for both tables, so if a poll row is missing its predictions are missing too.
async Task SaveAsync(DateTime capturedAt, DataTable rows)
{
    await using var connection = new SqlConnection(connectionString);
    await connection.OpenAsync(stop.Token);
    await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(stop.Token);

    using (var bulk = new SqlBulkCopy(connection, SqlBulkCopyOptions.Default, transaction))
    {
        bulk.DestinationTableName = "dbo.prediction";
        foreach (DataColumn column in rows.Columns)
            bulk.ColumnMappings.Add(column.ColumnName, column.ColumnName);

        await bulk.WriteToServerAsync(rows, stop.Token);
    }

    await using var poll = new SqlCommand("INSERT INTO dbo.poll (captured_at, row_count) VALUES (@at, @rows)", connection, transaction);
    poll.Parameters.Add("@at", SqlDbType.DateTime2).Value = capturedAt;
    poll.Parameters.Add("@rows", SqlDbType.Int).Value = rows.Rows.Count;
    await poll.ExecuteNonQueryAsync(stop.Token);

    await transaction.CommitAsync(stop.Token);
}
