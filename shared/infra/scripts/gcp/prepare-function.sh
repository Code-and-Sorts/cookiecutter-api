#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
{% if language == 'python' -%}
make requirements
files=(main.py requirements.txt blueprints config controllers errors models repositories services utils)
{% elif language == 'go' -%}
go mod tidy
files=(function.go go.mod go.sum controllers handlers models repositories services utils)
{% elif language == 'typescript' -%}
files=(main.ts package.json tsconfig.json config controllers repositories routes services types utils)
{% else -%}
cd {{ project_class_name }}.Api
files=(*.cs *.csproj Controllers Handlers Interfaces Models Repositories Services Utils)
{% endif -%}
rsync -r --delete --delete-excluded --exclude='*_test.*' --exclude='__tests__' \
  --exclude='__pycache__' --exclude='bin' --exclude='obj' --exclude='.*' \
  openapi.json "${files[@]}" {{ '../' if language == 'dotnet' }}infra/.function/
