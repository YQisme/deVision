#!/usr/bin/env bash
# 在「能联网」且与目标机同系统的机器上执行（Linux 目标机请在 Linux/WSL 上打包）。
# 用法: ./deploy/pack-offline.sh cpu|cuda [python版本，默认 3.11]
# 产物: devision-offline-<cpu|cuda>-*.tar.gz（含源码、模型、wheels、uv 二进制）
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-}"
PYVER="${2:-3.11}"
if [[ "${MODE}" != "cpu" && "${MODE}" != "cuda" ]]; then
  echo "Usage: ./deploy/pack-offline.sh cpu|cuda [python_version]"
  echo "Example: ./deploy/pack-offline.sh cuda 3.11"
  exit 1
fi

if [[ ! -f checkpoints/devision/model.safetensors ]]; then
  echo "ERROR: 离线包必须包含模型。请先准备 checkpoints/devision/model.safetensors"
  exit 1
fi

if ! command -v uv >/dev/null 2>&1; then
  echo "Installing uv ..."
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="${HOME}/.local/bin:${PATH}"
fi

STAMP="$(date +%Y%m%d)"
NAME="devision-offline-${MODE}-${STAMP}"
TMP="$(mktemp -d)"
DEST="${TMP}/${NAME}"
WHEELS="${DEST}/offline/wheels"
BIN="${DEST}/offline/bin"
mkdir -p "${WHEELS}" "${BIN}" "${DEST}"

echo "[1/5] copy project + checkpoint ..."
rsync -a \
  --exclude '.venv/' \
  --exclude '__pycache__/' \
  --exclude '.git/' \
  --exclude '*.pyc' \
  --exclude 'data/' \
  --exclude 'runs/' \
  --exclude 'examples/pic/' \
  --exclude 'offline/' \
  ./ "${DEST}/"
mkdir -p "${DEST}/checkpoints/devision"
rsync -a checkpoints/devision/ "${DEST}/checkpoints/devision/"

echo "[2/5] export requirements ..."
uv export --no-dev --no-emit-project -o "${TMP}/reqs.txt"

echo "[3/5] download wheels (${MODE}) ..."
# 项目依赖（不含 torch，后面按 cpu/cuda 单独下）
grep -viE '^(torch|torchvision|torchaudio)==' "${TMP}/reqs.txt" > "${TMP}/reqs-notorch.txt" || true
uv pip download -r "${TMP}/reqs-notorch.txt" -d "${WHEELS}" --python-version "${PYVER}"

if [[ "${MODE}" == "cuda" ]]; then
  uv pip download torch torchvision torchaudio \
    --index-url https://download.pytorch.org/whl/cu121 \
    -d "${WHEELS}" --python-version "${PYVER}"
else
  uv pip download torch torchvision torchaudio \
    --index-url https://download.pytorch.org/whl/cpu \
    -d "${WHEELS}" --python-version "${PYVER}"
fi

# 再下载本项目构建所需（editable 用源码；额外把 laya 等已在 reqs 里）
uv pip download hatchling editables pathspec trove-classifiers packaging \
  -d "${WHEELS}" --python-version "${PYVER}" || true

echo "[4/5] bundle uv binary for Linux x86_64 ..."
UV_VER="$(uv --version | awk '{print $2}')"
UV_URL="https://github.com/astral-sh/uv/releases/download/${UV_VER}/uv-x86_64-unknown-linux-gnu.tar.gz"
if curl -fsSL "${UV_URL}" -o "${TMP}/uv.tgz"; then
  tar -C "${BIN}" -xzf "${TMP}/uv.tgz"
  # tarball 可能带一层目录
  find "${BIN}" -type f -name uv -exec cp {} "${BIN}/uv" \; 2>/dev/null || true
  chmod +x "${BIN}/uv" 2>/dev/null || chmod +x "${BIN}"/*/uv
else
  echo "WARN: 未能下载 uv 二进制，目标机需自备 uv。"
fi

echo "mode=${MODE}" > "${DEST}/offline/MODE.txt"
echo "python=${PYVER}" > "${DEST}/offline/PYTHON.txt"

chmod +x \
  "${DEST}/start-api.sh" "${DEST}/start-web.sh" \
  "${DEST}/deploy/setup.sh" "${DEST}/deploy/start-api.sh" "${DEST}/deploy/start-web.sh" \
  "${DEST}/deploy/pack-offline.sh" 2>/dev/null || true

echo "[5/5] create archive ..."
tar -C "${TMP}" -czf "${PWD}/${NAME}.tar.gz" "${NAME}"
rm -rf "${TMP}"

echo
echo "Done: ${PWD}/${NAME}.tar.gz"
echo "Copy to offline machine, then:"
echo "  tar -xzf ${NAME}.tar.gz && cd ${NAME}"
echo "  ./deploy/setup.sh ${MODE} --offline"
echo "  DEVICE=${MODE} ./start-api.sh"
echo
echo "目标机需要: Python ${PYVER}+、同架构 Linux；GPU 包还需要 NVIDIA 驱动。"
