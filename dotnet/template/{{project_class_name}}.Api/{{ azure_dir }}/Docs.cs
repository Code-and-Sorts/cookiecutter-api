namespace {{project_class_name}}.Api.Functions;

using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Azure.Functions.Worker.Http;
using {{project_class_name}}.Api.Utils;

public class Docs
{
    [Function("OpenApi")]
    public IActionResult Get([HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = "openapi.json")] HttpRequestData req) =>
        FunctionRunner.JsonResponse(200, ApiDescription.Document);
}
