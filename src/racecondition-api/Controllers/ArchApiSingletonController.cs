using Microsoft.AspNetCore.Mvc;
using racecondition_api.Contracts;
using racecondition_api.Data;

namespace racecondition_api.Controllers;

[ApiController]
[Route("api/singleton")]
public class ArchApiSingletonController : ControllerBase
{
    private readonly ApiBllNoTxRepo _repo;

    public ArchApiSingletonController(ApiBllNoTxRepo repo) => _repo = repo;

    // Reuse strict free seats SP
    [HttpGet("free-seats")]
    public async Task<IActionResult> GetFreeSeats([FromQuery] DateTime date)
        => Ok(await _repo.GetFreeSeats(date.Date));

    [HttpPost("reserve")]
    public async Task<IActionResult> Reserve([FromBody] ReserveRequest req)
    {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        await BookingMutex.Global.WaitAsync();
        sw.Stop();

        // Overskriv/ sæt ventetiden (ms)
        Response.Headers["X-Queue-Wait-Ms"] = sw.ElapsedMilliseconds.ToString();
        Response.Headers["X-Instance"] = Environment.MachineName;

        try
        {
            var (ok, msg) = await _repo.ReserveNoTx(req);

            if (ok)
                return Ok(new { message = "Reservation attempted (check DB for effects)" });

            return Conflict(new { message = msg });
        }
        finally
        {
            BookingMutex.Global.Release();
        }
    }
}