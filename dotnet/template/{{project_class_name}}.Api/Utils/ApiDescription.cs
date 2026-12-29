namespace {{project_class_name}}.Api.Utils;

using System.Text.Json;

internal static class ApiDescription
{
    public static JsonElement Document { get; } = Load();

    private static JsonElement Load()
    {
        using var stream = typeof(ApiDescription).Assembly.GetManifestResourceStream("openapi.json")!;
        return JsonSerializer.Deserialize<JsonElement>(stream);
    }
}
