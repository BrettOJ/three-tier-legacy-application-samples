using Microsoft.AspNetCore.Mvc;

var builder = WebApplication.CreateBuilder(args);
var cfg = builder.Configuration;
var appUrl = cfg["APP_URL"] ?? throw new InvalidOperationException("Set APP_URL.");
builder.WebHost.UseUrls($"http://{cfg["BIND_HOST"] ?? "0.0.0.0"}:{cfg["PORT"] ?? "8080"}");
builder.WebHost.ConfigureKestrel(options => options.Limits.MaxRequestBodySize = 8192);
builder.Services.AddControllersWithViews();
builder.Services.AddHttpClient("orders", client =>
{
    client.BaseAddress = new Uri(appUrl.TrimEnd('/') + "/");
    client.Timeout = TimeSpan.FromSeconds(5);
}).ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });

var app = builder.Build();
app.Use(async (context, next) =>
{
    try { await next(context); }
    catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException or System.Text.Json.JsonException)
    {
        app.Logger.LogWarning("Application request failed ({Kind})", ex.GetType().Name);
        context.Response.StatusCode = 503;
        await context.Response.WriteAsync("Work orders are unavailable. Please retry shortly.");
    }
});
app.UseStaticFiles();
app.MapGet("/live", () => Results.Text("ok"));
app.MapGet("/ready", async (IHttpClientFactory factory) =>
{
    using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(2));
    using var result = await factory.CreateClient("orders").GetAsync("ready", timeout.Token);
    return Results.StatusCode(result.IsSuccessStatusCode ? 200 : 503);
});
app.MapControllers();
app.Run();
