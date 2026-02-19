using Microsoft.AspNetCore.HttpOverrides;
using racecondition_api.Data;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();
builder.Services.AddSingleton<Db>();
builder.Services.AddScoped<NaiveRepo>();
builder.Services.AddScoped<StrictRepo>();
builder.Services.AddScoped<ApiBllNoTxRepo>();

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders =
        ForwardedHeaders.XForwardedFor |
        ForwardedHeaders.XForwardedProto;
});

builder.Services.AddCors(o =>
{
    o.AddPolicy("dev", p =>
        p.AllowAnyOrigin()
            .AllowAnyHeader()
            .AllowAnyMethod());
});

var app = builder.Build();

app.UseForwardedHeaders();
app.UseCors("dev");

app.MapControllers();

app.Use(async (ctx, next) =>
{
    ctx.Response.OnStarting(() =>
    {
        ctx.Response.Headers["X-Instance"] = Environment.MachineName;
        return Task.CompletedTask;
    });

    await next();
});

app.Run();