#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

{% if language == 'python' -%}
make build-{{ project_class_name }}Function ARTIFACTS_DIR="$build"
{% elif language == 'go' -%}
go mod tidy
GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -tags lambda.norpc -o "$build/bootstrap" .
{% elif language == 'typescript' -%}
corepack yarn install --no-immutable
corepack yarn build
corepack yarn workspaces focus --production
cp -R dist node_modules package.json "$build/"
{% else -%}
dotnet publish {{ project_class_name }}.Api -c Release -r linux-x64 --self-contained false -o "$build"
{% endif -%}
rsync -r --delete --delete-excluded --exclude='.bin' "$build/" infra/.function/
