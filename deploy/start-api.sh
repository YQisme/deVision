#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="${DEVICE:-cpu}"
PORT="${PORT:-8000}"
# 0.0.0.0 = allow LAN; use 127.0.0.1 for local-only
HOST="${HOST:-0.0.0.0}"

echo "[deVision] starting resident API ..."
echo "Local:  http://127.0.0.1:${PORT}/predict"
echo "LAN:    http://<this-pc-ip>:${PORT}/predict"
echo "Health: http://127.0.0.1:${PORT}/health"
echo "Bind:   ${HOST}:${PORT}  Device: ${DEVICE}"
echo
echo "Loading model, please wait (first start may take ~30s) ..."
echo

# --no-sync keeps CUDA/CPU torch installed by deploy/setup.sh
exec uv run --no-sync python deploy/server.py --host "${HOST}" --device "${DEVICE}" --port "${PORT}"
