
using Microsoft.Data.SqlClient;

namespace racecondition_api.Data;

public class Db
{
    private readonly string _conn;

    public Db(IConfiguration cfg)
    {
        _conn = cfg.GetConnectionString("Default")!;
    }

    public SqlConnection Open()
    {
        var c = new SqlConnection(_conn);
        c.Open();
        return c;
    }
}
