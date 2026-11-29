using System.Net;
using FitPlan.Api.Tests.Infrastructure;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Xunit;

namespace FitPlan.Api.Tests;

// F-16: apps older than App:MinimumVersion are told to update; everything else passes.
[Collection(ApiCollection.Name)]
public class MinimumVersionTests
{
    [Theory]
    [InlineData("1.1.9", true)]
    [InlineData("1.2.0", false)]
    [InlineData("1.10.0", false)]
    [InlineData(null, false)]
    [InlineData("garbage", false)]
    public async Task Only_apps_older_than_the_minimum_must_update(string? appVersion, bool mustUpdate)
    {
        using var factory = new WebApplicationFactory<Program>().WithWebHostBuilder(builder => builder
            .UseEnvironment(ApiFixture.TestEnvironment)
            .UseSetting("App:MinimumVersion", "1.2.0")
            .UseSetting("App:StoreUrl", "https://apps.apple.com/app/id1"));
        using var request = new HttpRequestMessage(HttpMethod.Get, "/health/live");
        if (appVersion is not null) request.Headers.Add("X-App-Version", appVersion);

        var response = await factory.CreateClient().SendAsync(request);

        Assert.Equal(mustUpdate ? HttpStatusCode.UpgradeRequired : HttpStatusCode.OK, response.StatusCode);
        if (mustUpdate)
        {
            var body = await response.Content.ReadAsStringAsync();
            Assert.Contains("\"errorCode\":\"UpdateRequired\"", body);
            Assert.Contains("\"storeUrl\":\"https://apps.apple.com/app/id1\"", body);
        }
    }
}
