using Microsoft.AspNetCore.Mvc;
using racecondition_api.Contracts;
using racecondition_api.Data;

namespace racecondition_api.Controllers;

[ApiController]
[Route("api/strict")]
public class ArchStrictController : ControllerBase
{
    private readonly StrictRepo _repo;

    public ArchStrictController(StrictRepo repo) => _repo = repo;

    [HttpGet("free-seats")]
    public async Task<IActionResult> GetFreeSeats([FromQuery] DateTime date)
        => Ok(await _repo.GetFreeSeats(date.Date));

    [HttpPost("reserve")]
    public async Task<IActionResult> Reserve([FromBody] ReserveRequest req)
    {
        var r = await _repo.Reserve(req);

        if (r.Ok)
            return Ok(new { message = "Reservation succes" });

        // Conflict gives clean teaching signal: DB prevented overbooking
        return Conflict(new { message = $"Reservation failed: {r.Message ?? "Conflict"}" });
    }
}