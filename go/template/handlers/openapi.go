package handlers

import (
{%- if cloud_service == 'AWS Lambda' %}
	"context"
{%- else %}
	"io"
{%- endif %}
	"net/http"
{%- if cloud_service == 'AWS Lambda' %}

	"github.com/aws/aws-lambda-go/events"
{%- endif %}
)
{%- if cloud_service == 'AWS Lambda' %}

func RegisterOpenAPIRoute(router *Router, document string) {
	router.Handle("/openapi.json", func(ctx context.Context, request events.APIGatewayProxyRequest) events.APIGatewayProxyResponse {
		if request.HTTPMethod != http.MethodGet {
			return methodNotAllowed()
		}
		return events.APIGatewayProxyResponse{
			StatusCode: http.StatusOK,
			Headers:    map[string]string{"Content-Type": "application/json"},
			Body:       document,
		}
	})
}
{%- else %}

func RegisterOpenAPIRoute(mux *http.ServeMux, document string) {
	const path = "{{ '/api' if cloud_service == 'Azure Function App' else '' }}/openapi.json"
	mux.HandleFunc("GET "+path, func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		io.WriteString(w, document)
	})
	mux.HandleFunc(path, methodNotAllowed)
}
{%- endif %}
