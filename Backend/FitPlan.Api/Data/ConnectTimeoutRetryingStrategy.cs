using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;

namespace FitPlan.Api.Data;

// EF never retries error -2, because a command that timed out may still have done its work.
// A connection that timed out never ran a command, so trying it again is safe.
public class ConnectTimeoutRetryingStrategy(ExecutionStrategyDependencies dependencies, int maxRetryCount, TimeSpan maxRetryDelay)
    : SqlServerRetryingExecutionStrategy(dependencies, maxRetryCount, maxRetryDelay, errorNumbersToAdd: null)
{
    protected override bool ShouldRetryOn(Exception exception) =>
        base.ShouldRetryOn(exception)
        || (exception is SqlException { Number: -2 } && IsConnectTimeout(exception.Message));

    // both timeouts are -2 and only the text tells them apart
    public static bool IsConnectTimeout(string message) =>
        message.StartsWith("Connection Timeout Expired", StringComparison.Ordinal);
}
