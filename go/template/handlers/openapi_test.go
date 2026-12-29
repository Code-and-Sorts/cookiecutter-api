package handlers

import (
	"encoding/json"
	"net/http"
{%- if cloud_service != 'AWS Lambda' %}
	"net/http/httptest"
{%- endif %}
	"os"
	"strings"
	"testing"
{% if cloud_service == 'AWS Lambda' %}
	"github.com/aws/aws-lambda-go/events"
{%- endif %}
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestOpenAPIRoutes(t *testing.T) {
	document, err := os.ReadFile("../openapi.json")
	require.NoError(t, err)
	router := NewRouter()
	RegisterOpenAPIRoute(router, string(document))
{%- if health_endpoint %}
	RegisterHealthRoute(router)
{%- endif %}
{%- for resource in resources %}
	Register{{ resource.name }}Routes(router, &fake{{ resource.name }}Controller{})
{%- endfor %}

	call := func(method, path string) (int, string) {
		t.Helper()
{%- if cloud_service == 'AWS Lambda' %}
		response, err := router.ServeRequest(t.Context(), events.APIGatewayProxyRequest{
			HTTPMethod: method,
			Resource:   path,
			Body:       `{"name":"Example"}`,
		})
		require.NoError(t, err)
		assert.Equal(t, "application/json", response.Headers["Content-Type"])
		return response.StatusCode, response.Body
{%- else %}
		w := httptest.NewRecorder()
		target := {% if cloud_service == 'Azure Function App' %}"/api" + {% endif %}strings.ReplaceAll(path, "{id}", "a581ac6b-79a6-4c2d-8832-a3c06bbe27c9")
		router.ServeHTTP(w, httptest.NewRequest(method, target, strings.NewReader(`{"name":"Example"}`)))
		assert.Equal(t, "application/json", w.Header().Get("Content-Type"))
		return w.Code, w.Body.String()
{%- endif %}
	}
	status, body := call(http.MethodGet, "/openapi.json")
	require.Equal(t, http.StatusOK, status)
	require.JSONEq(t, string(document), body)

	var spec struct {
		Paths map[string]map[string]json.RawMessage `json:"paths"`
	}
	require.NoError(t, json.Unmarshal([]byte(body), &spec))
	// Probe both path shapes, including any missing from the document.
	paths := []string{
		"/openapi.json",
{%- if health_endpoint %}
		"/{{ health_endpoint }}",
{%- endif %}
{%- for resource in resources %}
		"/{{ resource.endpoint }}", "/{{ resource.endpoint }}/{id}",
{%- endfor %}
	}
	for path := range spec.Paths {
		assert.Contains(t, paths, path)
	}
	for _, path := range paths {
		for _, method := range []string{"GET", "POST", "PUT", "PATCH", "DELETE"} {
			_, documented := spec.Paths[path][strings.ToLower(method)]
			code, _ := call(method, path)
			if documented {
				assert.True(t, code >= 200 && code < 300, "%s %s returned %d", method, path, code)
			} else {
				assert.Equal(t, http.StatusMethodNotAllowed, code, "%s %s", method, path)
			}
		}
	}
}
