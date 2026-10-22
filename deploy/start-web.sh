#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="${DEVICE:-cpu}"
PORT="${PORT:-8000}"
CKPT="checkpoints/devision"

if [[ ! -f "${CKPT}/model.safetensors" ]]; then
  echo "Local checkpoint not found: ${CKPT}"
  echo "Falling back to lukbit/devision"
  CKPT="lukbit/devision"
fi

echo "[deVision] starting Web Demo ..."
echo "Browser: http://127.0.0.1:${PORT}"
echo "Checkpoint: ${CKPT}"
echo "Device: ${DEVICE}"
echo
echo "Loading model, please wait (first start may take ~30s) ..."
echo

exec uv run devision-serve --checkpoint "${CKPT}" --device "${DEVICE}" --port "${PORT}"
