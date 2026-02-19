using Microsoft.AspNetCore.Mvc;
using racecondition_api.Contracts;
using racecondition_api.Data;

namespace racecondition_api.Controllers;

[ApiController]
[Route("api/apibll-notx")]
public class ArchApiBllNoTxController : ControllerBase
{
    private readonly ApiBllNoTxRepo _repo;
    public ArchApiBllNoTxController(ApiBllNoTxRepo repo) => _repo = repo;

    // Reuse strict free seats
    [HttpGet("free-seats")]
    public async Task<IActionResult> GetFreeSeats([FromQuery] DateTime date)
        => Ok(await _repo.GetFreeSeats(date.Date));

    [HttpPost("reserve")]
    public async Task<IActionResult> Reserve([FromBody] ReserveRequest req)
    {
        Response.Headers["X-Queue-Wait-Ms"] = "0";
        
        var (ok, msg) = await _repo.ReserveNoTx(req);

        if (ok)
            return Ok(new { message = msg });

        // 409 gør det nemt for UI at vise “optaget/konflikt”
        return Conflict(new { message = msg });
    }
}