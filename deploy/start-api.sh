#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="${DEVICE:-cpu}"
PORT="${PORT:-8000}"

echo "[deVision] starting resident API ..."
echo "URL: http://127.0.0.1:${PORT}/predict"
echo "Health: http://127.0.0.1:${PORT}/health"
echo "Device: ${DEVICE}"
echo
echo "Loading model, please wait (first start may take ~30s) ..."
echo

exec uv run python deploy/server.py --device "${DEVICE}" --port "${PORT}"
