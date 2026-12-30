namespace {{project_class_name}}.Api.Functions;

using Amazon.Lambda.Annotations;
using Amazon.Lambda.APIGatewayEvents;
using {{project_class_name}}.Api.Utils;

public class Docs
{
    [LambdaFunction(ResourceName = "OpenApiFunction")]
    public APIGatewayProxyResponse Get(APIGatewayProxyRequest request) =>
        RouteGuard.Check(request, "GET", "/openapi.json") ?? ResponseHelper.Ok(ApiDescription.Document);
}
