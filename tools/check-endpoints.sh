#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

binary=$(mktemp "${TMPDIR:-/tmp}/salehman-endpoints.XXXXXX")
trap 'rm "$binary"' EXIT
trap 'exit 1' HUP INT TERM

swiftc -swift-version 6 "Salehman AI/App/PublicAccess.swift" \
    tools/CheckEndpoints.swift -o "$binary"
"$binary"
