#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob
for r in custom_nodes/*/requirements.txt; do
  uv pip install --system -q --no-cache-dir -r "$r"
done
exec "$@"
