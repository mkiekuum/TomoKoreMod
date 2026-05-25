#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PYTHON_BIN="${PYTHON_BIN:-python3}"
VENV_PYTHON="$PROJECT_ROOT/.venv/bin/python"

cd "$PROJECT_ROOT"

echo "== TomoKoreMod setup =="
echo "Project: $PROJECT_ROOT"
echo "Python:  $($PYTHON_BIN --version 2>&1)"

if [[ ! -x "$VENV_PYTHON" ]]; then
  "$PYTHON_BIN" -m venv .venv
fi

"$VENV_PYTHON" -m pip install --upgrade pip
"$VENV_PYTHON" -m pip install -r requirements.txt
"$VENV_PYTHON" run.py bridge self-test

find "$PROJECT_ROOT" -path "$PROJECT_ROOT/.venv" -prune -o -type d -name __pycache__ -prune -exec rm -rf {} +
find "$PROJECT_ROOT" -path "$PROJECT_ROOT/.venv" -prune -o -type f -name '*.pyc' -delete

echo "Setup complete."