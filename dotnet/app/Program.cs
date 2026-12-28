using Npgsql;

var builder = WebApplication.CreateBuilder(args);
var cfg = builder.Configuration;
string Required(string name) => cfg[name] ?? throw new InvalidOperationException($"Set {name}.");
builder.WebHost.UseUrls($"http://{cfg["BIND_HOST"] ?? "0.0.0.0"}:{cfg["PORT"] ?? "8081"}");
builder.WebHost.ConfigureKestrel(options => options.Limits.MaxRequestBodySize = 8192);
var database = new NpgsqlConnectionStringBuilder
{
    Host = Required("DB_HOST"),
    Port = int.Parse(cfg["DB_PORT"] ?? "5432"),
    Database = Required("DB_NAME"),
    Username = Required("DB_USER"),
    Password = Required("DB_PASSWORD"),
    Timeout = 2,
    CommandTimeout = 3,
    MaxPoolSize = 10
};
builder.Services.AddSingleton(_ => NpgsqlDataSource.Create(database.ConnectionString));
var app = builder.Build();
const string Fields = "id, title, location, priority, status, version";

app.Use(async (context, next) =>
{
    try { await next(context); }
    catch (Exception ex) when (ex is NpgsqlException or TimeoutException)
    {
        app.Logger.LogWarning("Database request failed ({Kind})", ex.GetType().Name);
        context.Response.StatusCode = 503;
    }
});

app.MapGet("/live", () => Results.Text("ok"));
app.MapGet("/ready", async (NpgsqlDataSource db, CancellationToken ct) =>
{
    await using var cmd = db.CreateCommand($"SELECT {Fields} FROM work_orders LIMIT 0");
    await cmd.ExecuteNonQueryAsync(ct);
    return Results.Text("ok");
});

app.MapGet("/orders", async (NpgsqlDataSource db, CancellationToken ct) =>
{
    await using var cmd = db.CreateCommand($"SELECT {Fields} FROM work_orders ORDER BY id DESC");
    await using var reader = await cmd.ExecuteReaderAsync(ct);
    var orders = new List<Order>();
    while (await reader.ReadAsync(ct)) orders.Add(ReadOrder(reader));
    return orders;
});

app.MapPost("/orders", async Task<IResult> (NewOrder input, NpgsqlDataSource db, CancellationToken ct) =>
{
    var title = input.Title?.Trim() ?? "";
    var location = input.Location?.Trim() ?? "";
    if (title.EnumerateRunes().Count() is < 3 or > 120 || location.EnumerateRunes().Count() is < 1 or > 60
        || title.Contains('\0') || location.Contains('\0') || input.Priority is not ("High" or "Medium" or "Low"))
        return Results.BadRequest();

    await using var cmd = db.CreateCommand($"""
        INSERT INTO work_orders (title, location, priority)
        VALUES ($1, $2, $3) RETURNING {Fields}
        """);
    cmd.Parameters.AddWithValue(title);
    cmd.Parameters.AddWithValue(location);
    cmd.Parameters.AddWithValue(input.Priority);
    await using var reader = await cmd.ExecuteReaderAsync(ct);
    await reader.ReadAsync(ct);
    return Results.Json(ReadOrder(reader), statusCode: 201);
});

app.MapPost("/orders/{id:int}/advance", async Task<IResult> (int id, Advance input,
    NpgsqlDataSource db, CancellationToken ct) =>
{
    if (input.Version < 1) return Results.BadRequest();

    // Only one concurrent request can match the version shown in the browser.
    await using var cmd = db.CreateCommand($"""
        UPDATE work_orders
        SET status = CASE status WHEN 'New' THEN 'In progress'
                                 WHEN 'In progress' THEN 'Completed'
                                 ELSE 'New' END,
            version = version + 1
        WHERE id = $1 AND version = $2 RETURNING {Fields}
        """);
    cmd.Parameters.AddWithValue(id);
    cmd.Parameters.AddWithValue(input.Version);
    await using (var reader = await cmd.ExecuteReaderAsync(ct))
    {
        if (await reader.ReadAsync(ct)) return Results.Ok(ReadOrder(reader));
    }
    await using var exists = db.CreateCommand("SELECT 1 FROM work_orders WHERE id = $1");
    exists.Parameters.AddWithValue(id);
    return await exists.ExecuteScalarAsync(ct) is null ? Results.NotFound() : Results.Conflict();
});

app.Run();

static Order ReadOrder(NpgsqlDataReader row) => new(
    row.GetInt32(0), row.GetString(1), row.GetString(2),
    row.GetString(3), row.GetString(4), row.GetInt32(5));

record NewOrder(string? Title, string? Location, string? Priority);
record Advance(int Version);
record Order(int Id, string Title, string Location, string Priority, string Status, int Version);
