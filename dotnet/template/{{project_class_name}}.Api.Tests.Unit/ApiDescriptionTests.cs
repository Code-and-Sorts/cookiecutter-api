namespace {{project_class_name}}.Api.Tests.Unit;

using System.Text.Json;
{%- if cloud_service == 'GCP Cloud Function' %}
using System.Threading.Tasks;
using {{project_class_name}}.Api.Handlers;
{%- else %}
using {{project_class_name}}.Api.Functions;
{%- endif %}
{%- if cloud_service == 'Azure Function App' %}
using System.Linq;
using System.Reflection;
using Microsoft.Azure.Functions.Worker;
{%- endif %}
using Xunit;

public class ApiDescriptionTests
{
    [Fact]
{%- if cloud_service == 'GCP Cloud Function' %}
    public async Task Get_ReturnsOpenApiDocument()
    {
        var context = Mocks.CreateHttpContext("GET", "/openapi.json");
        var docs = new Docs();
        Assert.Equal("openapi.json", docs.Endpoint);
        await docs.HandleAsync(context, null);
        Assert.Equal(200, context.Response.StatusCode);
        Assert.Equal("application/json", context.Response.ContentType);
        var body = Mocks.ReadResponseBody(context);
{%- elif cloud_service == 'AWS Lambda' %}
    public void Get_ReturnsOpenApiDocument()
    {
        var request = Mocks.CreateApiGatewayRequest();
        request.Resource = "/openapi.json";
        var response = new Docs().Get(request);
        Assert.Equal(200, response.StatusCode);
        Assert.Equal("application/json", response.Headers["Content-Type"]);
        var body = response.Body;
{%- else %}
    public void Get_ReturnsOpenApiDocument()
    {
        var (status, body) = Mocks.ReadJsonResult(new Docs().Get(Mocks.CreateHttpRequestData()));
        Assert.Equal(200, status);
{%- endif %}
        using var document = JsonDocument.Parse(body);
        Assert.StartsWith("3.1.", document.RootElement.GetProperty("openapi").GetString());
        var paths = document.RootElement.GetProperty("paths");
        Assert.True(paths.GetProperty("/openapi.json").TryGetProperty("get", out _));
{%- if cloud_service == 'Azure Function App' %}

        var registered = typeof(Docs).Assembly.GetTypes()
            .SelectMany(type => type.GetMethods())
            .Where(method => method.GetCustomAttribute<FunctionAttribute>() != null)
            .SelectMany(method => method.GetParameters())
            .SelectMany(parameter => parameter.GetCustomAttributes<HttpTriggerAttribute>())
            .SelectMany(trigger => (trigger.Methods ?? []).Select(method => $"{method.ToLowerInvariant()} /{trigger.Route}"));
        var described = paths.EnumerateObject()
            .SelectMany(path => path.Value.EnumerateObject()
                .Where(property => property.Name != "parameters")
                .Select(property => $"{property.Name} {path.Name}"));
        Assert.Equal(registered.Order(), described.Order());
{%- endif %}
    }
{%- if cloud_service != 'Azure Function App' %}

    [Theory]
    [InlineData("POST", "/openapi.json", 405)]
    [InlineData("GET", "/openapi.json/extra", 404)]
{%- if cloud_service == 'AWS Lambda' %}
    public void Get_RejectsOtherRoutes(string method, string path, int expected)
    {
        var request = Mocks.CreateApiGatewayRequest(method);
        request.Path = path;
        Assert.Equal(expected, new Docs().Get(request).StatusCode);
    }
{%- else %}
    public async Task Get_RejectsOtherRoutes(string method, string path, int expected)
    {
        var context = Mocks.CreateHttpContext(method, path);
        await new Docs().HandleAsync(context, expected == 404 ? "extra" : null);
        Assert.Equal(expected, context.Response.StatusCode);
    }
{%- endif %}
{%- endif %}
}
