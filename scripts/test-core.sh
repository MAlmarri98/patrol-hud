#!/bin/sh
# Runs the PatrolCore package tests (no Apple frameworks needed).
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
if ! command -v swift >/dev/null 2>&1; then
  echo "swift not found on PATH. Install the Swift 6.2+ toolchain from https://www.swift.org/install/ then re-run." >&2
  exit 127
fi
exec swift test --package-path "$ROOT/PatrolCore" "$@"
