{%- set azure = cloud_service == 'Azure Function App' -%}
{%- set gcp = cloud_service == 'GCP Cloud Function' -%}
{%- set aws = cloud_service == 'AWS Lambda' -%}
namespace {{project_class_name}}.Api;

using System;
using System.Collections.Generic;
{%- if gcp %}
using System.Threading;
using System.Threading.Tasks;
{%- endif %}
{%- if aws %}
using System.Diagnostics;
using System.Linq;
{%- endif %}
{%- if azure %}
using Azure.Monitor.OpenTelemetry.Exporter;
using Microsoft.Azure.Functions.Worker.OpenTelemetry;
{%- endif %}
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using OpenTelemetry;
using OpenTelemetry.Exporter;
using OpenTelemetry.Logs;
using OpenTelemetry.Resources;

public enum LogExporter
{
{%- if azure %}
    AzureMonitor,
{%- endif %}
    Otlp,
}

public static class Telemetry
{
    public static readonly IReadOnlyDictionary<string, object> Resource = new Dictionary<string, object>
    {
{%- for key, value in telemetry_resource | dictsort %}
        ["{{ key }}"] = "{{ value }}",
{%- endfor %}
    };

    public static IReadOnlyList<LogExporter> LogExporters(IConfiguration configuration)
    {
        var exporters = new List<LogExporter>();
{%- if azure %}
        if (!string.IsNullOrEmpty(configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
        {
            exporters.Add(LogExporter.AzureMonitor);
        }
{%- endif %}
        if (!string.IsNullOrEmpty(configuration["OTEL_EXPORTER_OTLP_ENDPOINT"]) || !string.IsNullOrEmpty(configuration["OTEL_EXPORTER_OTLP_LOGS_ENDPOINT"]))
        {
            exporters.Add(LogExporter.Otlp);
        }
        return exporters;
    }

    // Without an exporter the platform's own console logging is all there is to do.
    public static IServiceCollection AddTelemetry(this IServiceCollection services, IConfiguration configuration)
    {
        var exporters = LogExporters(configuration);
        if (exporters.Count == 0)
        {
            return services;
        }

        {% if azure %}var telemetry = {% endif %}services.AddOpenTelemetry()
            .ConfigureResource(resource => resource.Clear().AddAttributes(Resource).AddTelemetrySdk().AddEnvironmentVariableDetector())
            .WithLogging(logging =>
            {
{%- if azure %}
                if (exporters.Contains(LogExporter.AzureMonitor))
                {
                    logging.AddAzureMonitorLogExporter(options => options.ConnectionString = configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]);
                }
{%- endif %}
                if (exporters.Contains(LogExporter.Otlp))
                {
                    logging.AddOtlpExporter((exporter, processor) =>
                    {
                        ConfigureOtlp(exporter, configuration);
{%- if not azure %}
                        exporter.TimeoutMilliseconds = Math.Min(exporter.TimeoutMilliseconds, 500);
{%- if gcp %}
                        // A synchronous exporter serializes concurrent requests behind a slow collector.
                        processor.ExportProcessorType = ExportProcessorType.Batch;
{%- else %}
                        // Lambda can freeze the process as soon as the invocation returns.
                        processor.ExportProcessorType = ExportProcessorType.Simple;
{%- endif %}
{%- endif %}
                    });
                }
            });
        // ASP.NET Core logs every request at Information, and the platform records requests already.
        services.AddLogging(logging => logging.AddFilter<OpenTelemetryLoggerProvider>("Microsoft.AspNetCore", LogLevel.Warning));
{%- if azure %}
        // Runs each invocation in the trace the host started and stops the host exporting the worker's logs again.
        telemetry.UseFunctionsWorkerDefaults();
{%- elif gcp %}
        services.AddSingleton<LogFlusher>();
{%- endif %}
        return services;
    }

    // AddOtlpExporter reads the general OTLP settings but ignores the logs-specific overrides.
    private static void ConfigureOtlp(OtlpExporterOptions exporter, IConfiguration configuration)
    {
        if (configuration["OTEL_EXPORTER_OTLP_LOGS_ENDPOINT"] is { Length: > 0 } endpoint)
        {
            exporter.Endpoint = new Uri(endpoint);
        }
        var protocol = configuration["OTEL_EXPORTER_OTLP_LOGS_PROTOCOL"];
        if (string.IsNullOrEmpty(protocol))
        {
            protocol = configuration["OTEL_EXPORTER_OTLP_PROTOCOL"];
        }
        exporter.Protocol = string.Equals(protocol, "grpc", StringComparison.OrdinalIgnoreCase)
            ? OtlpExportProtocol.Grpc : OtlpExportProtocol.HttpProtobuf;
        if (configuration["OTEL_EXPORTER_OTLP_LOGS_HEADERS"] is { Length: > 0 } headers)
        {
            exporter.Headers = headers;
        }
        if (int.TryParse(configuration["OTEL_EXPORTER_OTLP_LOGS_TIMEOUT"], out var timeout) && timeout > 0)
        {
            exporter.TimeoutMilliseconds = timeout;
        }
        if (Enum.TryParse<OtlpExportCompression>(configuration["OTEL_EXPORTER_OTLP_LOGS_COMPRESSION"], true, out var compression))
        {
            exporter.Compression = compression;
        }
    }
{%- if aws %}

    // Logs carry the caller's trace and span ids when the request has a traceparent header, in any casing.
    public static Activity? StartRequestActivity(IDictionary<string, string>? headers)
    {
        string? Header(string name) => headers?.FirstOrDefault(header => string.Equals(header.Key, name, StringComparison.OrdinalIgnoreCase)).Value;

        if (!ActivityContext.TryParse(Header("traceparent"), Header("tracestate"), out var parent))
        {
            return null;
        }
        return new Activity("{{ project_endpoint }}").SetParentId(parent.TraceId, parent.SpanId, parent.TraceFlags).Start();
    }
{%- endif %}
}
{%- if gcp %}

// Only one worker waits on the SDK. Requests arriving during an export share the next flush.
public sealed class LogFlusher(LoggerProvider provider)
{
    private const int BudgetMs = 500;
    private readonly Lock _gate = new();
    private Task _last = Task.CompletedTask;
    private Task? _queued;

    public async Task FlushAsync()
    {
        Task flush;
        lock (_gate)
        {
            _queued ??= _last.ContinueWith(_ =>
            {
                lock (_gate)
                {
                    _queued = null;
                }
                provider.ForceFlush(BudgetMs);
            }, TaskScheduler.Default);
            _last = flush = _queued;
        }

        try
        {
            await flush.WaitAsync(TimeSpan.FromMilliseconds(BudgetMs));
        }
        catch (Exception)
        {
            // Export failures must never replace the HTTP response.
            Console.Error.WriteLine("OpenTelemetry log flush failed or timed out.");
        }
    }
}
{%- endif %}
