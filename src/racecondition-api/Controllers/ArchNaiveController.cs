using Microsoft.AspNetCore.Mvc;
using racecondition_api.Contracts;
using racecondition_api.Data;

namespace racecondition_api.Controllers;

[ApiController]
[Route("api/naive")]
public class ArchNaiveController : ControllerBase
{
    private readonly NaiveRepo _repo;

    public ArchNaiveController(NaiveRepo repo)
    {
        _repo = repo;
    }

    [HttpGet("free-seats")]
    public async Task<IActionResult> GetFreeSeats([FromQuery] DateTime date)
    {
        var result = await _repo.GetFreeSeats(date.Date);
        return Ok(result);
    }

    [HttpPost("reserve")]
    public async Task<IActionResult> Reserve([FromBody] ReserveRequest req)
    {
        var res = await _repo.Reserve(req);
        return Ok(res);
    }
}
