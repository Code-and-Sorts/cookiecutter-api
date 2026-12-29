namespace {{project_class_name}}.Api.Handlers;

using Microsoft.AspNetCore.Http;
using {{project_class_name}}.Api.Interfaces;
using {{project_class_name}}.Api.Utils;

public class Docs : IResourceHandler
{
    public string Endpoint => "openapi.json";

    public Task HandleAsync(HttpContext context, string? id) =>
        (context.Request.Method, id) switch
        {
            ("GET", null) => context.Response.WriteJsonAsync(StatusCodes.Status200OK, ApiDescription.Document),
            (_, null) => context.Response.WriteErrorAsync(StatusCodes.Status405MethodNotAllowed, ErrorMessages.MethodNotAllowed),
            _ => context.Response.WriteErrorAsync(StatusCodes.Status404NotFound, ErrorMessages.NotFound),
        };
}
