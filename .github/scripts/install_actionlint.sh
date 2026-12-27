#!/usr/bin/env bash
set -euo pipefail

version=1.7.12
archive="actionlint_${version}_linux_amd64.tar.gz"
sha256=8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8

cd "$RUNNER_TEMP"
curl -fsSL --retry 4 --connect-timeout 10 --max-time 60 --retry-max-time 120 \
  --output "$archive" "https://github.com/rhysd/actionlint/releases/download/v$version/$archive"
echo "$sha256  $archive" | sha256sum -c
tar -xzf "$archive" actionlint
./actionlint -version
