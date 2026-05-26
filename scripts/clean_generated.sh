#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

rm -rf "$PROJECT_ROOT/.venv" "$PROJECT_ROOT/.parlia" "$PROJECT_ROOT/swift_app/.build" "$PROJECT_ROOT/build" "$PROJECT_ROOT/dist" "$PROJECT_ROOT/temp"
find "$PROJECT_ROOT" -maxdepth 1 -type d \( -name '*_smoke' -o -name 'edge_debug*' \) -exec rm -rf {} +
find "$PROJECT_ROOT" -path "$PROJECT_ROOT/.venv" -prune -o -type d -name __pycache__ -prune -exec rm -rf {} +
find "$PROJECT_ROOT" -path "$PROJECT_ROOT/.venv" -prune -o -type f \( -name '*.pyc' -o -name '.DS_Store' -o -iname '*.dll' -o -iname '*.pyd' \) -delete

for runtime_dir in "$PROJECT_ROOT/data/temp" "$PROJECT_ROOT/data/logs" "$PROJECT_ROOT/data/outputs"; do
  if [[ -d "$runtime_dir" ]]; then
    find "$runtime_dir" -mindepth 1 -delete
  fi
done

echo "Generated files cleaned. Source folders and run.py were kept."