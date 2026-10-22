#!/usr/bin/env bash
# 在本机打发布包（不含 .venv）。目标机解压后运行 deploy/setup.sh。
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-devision-portable}"
STAMP="$(date +%Y%m%d)"
NAME="${OUT}-${STAMP}"
ROOT="$(pwd)"
TMP="$(mktemp -d)"
DEST="${TMP}/${NAME}"

mkdir -p "${DEST}"
echo "Packing into ${NAME}.tar.gz ..."

# 源码与脚本（排除虚拟环境、缓存、大数据集等）
rsync -a \
  --exclude '.venv/' \
  --exclude '__pycache__/' \
  --exclude '.git/' \
  --exclude '*.pyc' \
  --exclude 'data/' \
  --exclude 'runs/' \
  --exclude 'examples/pic/' \
  --exclude 'examples/train/shapes/' \
  ./ "${DEST}/"

# 本地模型（若存在）
if [[ -f checkpoints/devision/model.safetensors ]]; then
  mkdir -p "${DEST}/checkpoints/devision"
  rsync -a checkpoints/devision/ "${DEST}/checkpoints/devision/"
else
  echo "WARN: checkpoints/devision 不存在，目标机需能访问 Hugging Face 或自行放入模型。"
fi

chmod +x \
  "${DEST}/start-api.sh" "${DEST}/start-web.sh" \
  "${DEST}/deploy/setup.sh" "${DEST}/deploy/start-api.sh" "${DEST}/deploy/start-web.sh" \
  "${DEST}/deploy/pack.sh" 2>/dev/null || true
tar -C "${TMP}" -czf "${ROOT}/${NAME}.tar.gz" "${NAME}"
rm -rf "${TMP}"

echo "Done: ${ROOT}/${NAME}.tar.gz"
echo "On target: tar -xzf ${NAME}.tar.gz && cd ${NAME} && ./deploy/setup.sh cpu|cuda && DEVICE=cpu|cuda ./start-api.sh"
