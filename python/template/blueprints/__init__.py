{%- if cloud_service == 'Azure Function App' -%}
from . import (
    _openapi,
{%- if health_endpoint %}
    health,
{%- endif %}
{%- for resource in resources %}
    {{ resource.name | to_snake }},
{%- endfor %}
)

BLUEPRINTS = [
    _openapi.bp,
{%- if health_endpoint %}
    health.bp,
{%- endif %}
{%- for resource in resources %}
    {{ resource.name | to_snake }}.bp,
{%- endfor %}
]

__all__ = ["BLUEPRINTS"]
{%- else -%}
from . import (
    _openapi,
{%- if health_endpoint %}
    health,
{%- endif %}
{%- for resource in resources %}
    {{ resource.name | to_snake }},
{%- endfor %}
)

# endpoint (first path segment) -> (HTTP method, path has an item id) -> handler
ROUTES = {
    module.ENDPOINT: module.ROUTES
    for module in (
        _openapi,
{%- if health_endpoint %}
        health,
{%- endif %}
{%- for resource in resources %}
        {{ resource.name | to_snake }},
{%- endfor %}
    )
}

__all__ = ["ROUTES"]
{%- endif %}
