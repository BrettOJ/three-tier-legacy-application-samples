using System.Text.Json;
using Microsoft.AspNetCore.Mvc;

public record Order(int Id, string Title, string Location, string Priority, string Status, int Version);

public class OrdersController(IHttpClientFactory factory) : Controller
{
    private readonly HttpClient api = factory.CreateClient("orders");

    [HttpGet("/")]
    [ResponseCache(NoStore = true)]
    public async Task<IActionResult> Index(CancellationToken ct)
    {
        var orders = await api.GetFromJsonAsync<Order[]>("orders", ct);
        return View(orders ?? []);
    }

    [HttpPost("/orders")]
    [Consumes("application/json")]
    public Task<IActionResult> Create([FromBody] JsonElement body, CancellationToken ct)
        => Submit("orders", body, ct);

    [HttpPost("/orders/{id:int}/advance")]
    [Consumes("application/json")]
    public Task<IActionResult> Advance(int id, [FromBody] JsonElement body, CancellationToken ct)
        => Submit($"orders/{id}/advance", body, ct);

    private async Task<IActionResult> Submit(string path, JsonElement body, CancellationToken ct)
    {
        if (!ModelState.IsValid || body.ValueKind != JsonValueKind.Object) return BadRequest();
        using var result = await api.PostAsJsonAsync(path, body, ct);
        int status = (int)result.StatusCode;
        return StatusCode(status is 200 or 201 or 400 or 404 or 409 ? status : 503);
    }
}
