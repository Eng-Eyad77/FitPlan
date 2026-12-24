using System.Text.Json;
using FitPlan.Api.Common.Exceptions;
using FitPlan.Api.Data;
using FitPlan.Api.Extensions;
using Microsoft.AspNetCore.Http;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting.Internal;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace FitPlan.Api.Tests;

// No database is opened here. A real paused database is only checked on Dev.
public class DatabaseUnavailableTests
{
    [Theory]
    [InlineData("Development", DatabaseExtensions.MinConnectTimeoutSeconds)] // must outlast a database resume
    [InlineData("Production", DatabaseExtensions.ProductionConnectTimeoutSeconds)] // never pauses: retry a stuck login soon
    public void Retry_is_enabled_for_the_API_database(string environment, int connectTimeout)
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["ConnectionStrings:FitPlanDb"] = "Server=localhost;Database=NotOpened;Trusted_Connection=True;"
            })
            .Build();

        var services = new ServiceCollection();
        services.AddDatabase(configuration, new HostingEnvironment { EnvironmentName = environment });
        using var provider = services.BuildServiceProvider();
        using var context = provider.GetRequiredService<FitPlanDbContext>();

        Assert.True(context.Database.CreateExecutionStrategy().RetriesOnFailure);

        var used = new SqlConnectionStringBuilder(context.Database.GetConnectionString());
        Assert.Equal(connectTimeout, used.ConnectTimeout);
    }

    // A real login timeout, so the test fails if SqlClient ever changes the text we look for.
    [Fact]
    public async Task A_login_timeout_is_told_apart_from_a_command_timeout()
    {
        // accepts the connection and never answers
        using var silent = new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback, 0);
        silent.Start();
        var port = ((System.Net.IPEndPoint)silent.LocalEndpoint).Port;
        await using var connection = new SqlConnection(
            $"Server=tcp:127.0.0.1,{port};Database=x;User ID=x;Password=x;Connect Timeout=1;Encrypt=False;Pooling=False");

        var error = await Assert.ThrowsAsync<SqlException>(() => connection.OpenAsync());

        Assert.Equal(-2, error.Number);
        Assert.True(ConnectTimeoutRetryingStrategy.IsConnectTimeout(error.Message), error.Message);
        Assert.False(ConnectTimeoutRetryingStrategy.IsConnectTimeout("Execution Timeout Expired.  The timeout period elapsed"));
    }

    [Theory]
    [InlineData("Server=x;Database=y;", 60)]
    [InlineData("Server=x;Database=y;Connect Timeout=30;", 60)]
    [InlineData("Server=x;Database=y;Connection Timeout=120;", 120)]
    public void The_connect_timeout_is_raised_but_never_lowered(string connectionString, int expected)
    {
        var result = new SqlConnectionStringBuilder(DatabaseExtensions.WithWakeUpTime(connectionString));

        Assert.Equal(expected, result.ConnectTimeout);
        Assert.Equal("x", result.DataSource);
        Assert.Equal("y", result.InitialCatalog);
    }

    [Fact]
    public void Managed_Identity_sign_in_survives_the_rewrite()
    {
        var result = new SqlConnectionStringBuilder(DatabaseExtensions.WithWakeUpTime(
            "Server=tcp:x,1433;Database=y;Authentication=Active Directory Managed Identity;Encrypt=True;"));

        Assert.Equal(SqlAuthenticationMethod.ActiveDirectoryManagedIdentity, result.Authentication);
        Assert.Empty(result.Password);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    public void A_missing_connection_string_is_left_alone(string? connectionString)
    {
        Assert.Equal(connectionString, DatabaseExtensions.WithWakeUpTime(connectionString));
    }

    [Fact]
    public void Giving_up_after_retries_means_the_database_is_unavailable()
    {
        Assert.True(GlobalExceptionHandler.IsDatabaseUnavailable(new RetryLimitExceededException("gave up")));
    }

    [Fact]
    public void A_wrapped_retry_failure_is_still_found()
    {
        var wrapped = new DbUpdateException("save failed", new RetryLimitExceededException("gave up"));

        Assert.True(GlobalExceptionHandler.IsDatabaseUnavailable(wrapped));
    }

    [Fact]
    public void Other_errors_are_not_treated_as_an_unavailable_database()
    {
        Assert.False(GlobalExceptionHandler.IsDatabaseUnavailable(new InvalidOperationException("bug")));
        Assert.False(GlobalExceptionHandler.IsDatabaseUnavailable(new DbUpdateException("constraint")));
    }

    [Fact]
    public async Task An_unavailable_database_returns_503_with_its_code_and_Retry_After()
    {
        var (status, headers, body) = await HandleAsync(new RetryLimitExceededException("gave up"));

        Assert.Equal(StatusCodes.Status503ServiceUnavailable, status);
        Assert.Equal(GlobalExceptionHandler.RetryAfterSeconds.ToString(), headers.RetryAfter.ToString());
        Assert.Equal(GlobalExceptionHandler.DatabaseUnavailableCode, body.GetProperty("errorCode").GetString());
    }

    [Fact]
    public async Task Any_other_failure_stays_a_500()
    {
        var (status, headers, body) = await HandleAsync(new InvalidOperationException("bug"));

        Assert.Equal(StatusCodes.Status500InternalServerError, status);
        Assert.False(headers.ContainsKey("Retry-After"));
        Assert.Equal("InternalServerError", body.GetProperty("errorCode").GetString());
    }

    private static async Task<(int Status, IHeaderDictionary Headers, JsonElement Body)> HandleAsync(Exception exception)
    {
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddErrorHandling();
        await using var provider = services.BuildServiceProvider();

        var context = new DefaultHttpContext { RequestServices = provider };
        context.Request.Method = "GET";
        context.Request.Path = "/api/exercises";
        context.Request.Headers.Accept = "application/json";
        context.Response.Body = new MemoryStream();

        var handler = new GlobalExceptionHandler(
            NullLogger<GlobalExceptionHandler>.Instance,
            provider.GetRequiredService<IProblemDetailsService>(),
            // no database here: recording the error fails quietly, as it must
            new FitPlan.Api.Services.Admin.ServerEventLog(provider.GetRequiredService<IServiceScopeFactory>(), TimeProvider.System, NullLogger<FitPlan.Api.Services.Admin.ServerEventLog>.Instance));

        Assert.True(await handler.TryHandleAsync(context, exception, CancellationToken.None));

        context.Response.Body.Position = 0;
        using var document = await JsonDocument.ParseAsync(context.Response.Body);
        return (context.Response.StatusCode, context.Response.Headers, document.RootElement.Clone());
    }
}
