using System.Data;
using System.Runtime.InteropServices;
using System.Text.Json;

string Setting(string name, string? fallback = null) =>
    Environment.GetEnvironmentVariable(name) is { Length: > 0 } value ? value
    : fallback ?? throw new InvalidOperationException($"Set the {name} environment variable.");

var apiBase = Setting("TFL_API", "https://api.tfl.gov.uk");
var appKey = Setting("TFL_APP_KEY", "none");
var lines = Setting("BUS_LINES");

using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
if (appKey != "none") http.DefaultRequestHeaders.Add("app_key", appKey);

using var stop = new CancellationTokenSource();
Console.CancelKeyPress += (_, e) => { e.Cancel = true; stop.Cancel(); };
// docker stop sends SIGTERM
using var sigterm = PosixSignalRegistration.Create(PosixSignal.SIGTERM, c => { c.Cancel = true; stop.Cancel(); });

var now = DateTime.UtcNow;
var capturedAt = new DateTime(now.Ticks - now.Ticks % TimeSpan.TicksPerSecond, DateTimeKind.Utc);
var rows = await FetchAsync(capturedAt);
Console.WriteLine($"{capturedAt:u} fetched {rows.Rows.Count} predictions");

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
