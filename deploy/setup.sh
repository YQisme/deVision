#!/usr/bin/env bash
# 目标机安装。用法:
#   ./deploy/setup.sh cpu|cuda
#   ./deploy/setup.sh cpu|cuda --offline    # 无网，使用 offline/wheels
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-}"
OFFLINE=0
if [[ "${2:-}" == "--offline" ]] || [[ "${1:-}" == "--offline" ]]; then
  OFFLINE=1
fi
if [[ "${1:-}" == "--offline" ]]; then
  MODE="${2:-}"
fi

if [[ "${MODE}" != "cpu" && "${MODE}" != "cuda" ]]; then
  echo "Usage: ./deploy/setup.sh cpu|cuda [--offline]"
  exit 1
fi

export PATH="$(pwd)/offline/bin:${HOME}/.local/bin:${PATH}"
# tarball 解压后 uv 可能在子目录
if [[ -x offline/bin/uv ]]; then
  UV=(offline/bin/uv)
elif [[ -n "$(find offline/bin -type f -name uv 2>/dev/null | head -1)" ]]; then
  UV=("$(find offline/bin -type f -name uv | head -1)")
elif command -v uv >/dev/null 2>&1; then
  UV=(uv)
else
  echo "ERROR: 找不到 uv。离线包应自带 offline/bin/uv；或在有网时安装 uv。"
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: 需要系统/conda 的 Python 3.11+（离线包不包含 Python 解释器）。"
  echo "例如: conda create -n devision python=3.11 -y && conda activate devision"
  exit 1
fi

PY_OK="$(python3 - <<'PY'
import sys
print("1" if sys.version_info >= (3, 11) else "0")
PY
)"
if [[ "${PY_OK}" != "1" ]]; then
  echo "ERROR: Python 需要 >= 3.11，当前: $(python3 -V)"
  exit 1
fi

if [[ "${OFFLINE}" -eq 1 ]]; then
  WHEELS="offline/wheels"
  if [[ ! -d "${WHEELS}" ]] || [[ -z "$(ls -A "${WHEELS}" 2>/dev/null || true)" ]]; then
    echo "ERROR: 离线模式需要目录 ${WHEELS}/（请用 deploy/pack-offline.sh 打包）。"
    exit 1
  fi
  if [[ ! -f checkpoints/devision/model.safetensors ]]; then
    echo "ERROR: 离线模式需要 checkpoints/devision/model.safetensors"
    exit 1
  fi
  if [[ -f offline/MODE.txt ]]; then
    PACK_MODE="$(cut -d= -f2 offline/MODE.txt | tr -d '[:space:]')"
    if [[ -n "${PACK_MODE}" && "${PACK_MODE}" != "${MODE}" ]]; then
      echo "WARN: 离线包是 ${PACK_MODE}，你选择的是 ${MODE}。建议用 ./deploy/setup.sh ${PACK_MODE} --offline"
    fi
  fi

  echo "[offline] create venv + install from ${WHEELS} ..."
  "${UV[@]}" venv --python python3 .venv
  # shellcheck disable=SC1091
  source .venv/bin/activate
  "${UV[@]}" pip install --no-index --find-links "${WHEELS}" -e .
  # torch 若未被 -e . 拉到正确变体，再强制装一遍本地 wheel
  "${UV[@]}" pip install --no-index --find-links "${WHEELS}" torch torchvision torchaudio || true
else
  if ! command -v uv >/dev/null 2>&1 && [[ ! -x offline/bin/uv ]]; then
    echo "Installing uv (needs network) ..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="${HOME}/.local/bin:${PATH}"
    UV=(uv)
  fi
  # Avoid hardlink warning when cache and .venv are on different filesystems
  export UV_LINK_MODE="${UV_LINK_MODE:-copy}"
  echo "[online] uv sync ..."
  "${UV[@]}" sync
  if [[ "${MODE}" == "cuda" ]]; then
    echo "[online] CUDA torch cu121 ..."
    "${UV[@]}" pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu121
  else
    echo "[online] CPU torch ..."
    "${UV[@]}" pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cpu
  fi
fi

echo "[check] ..."
# --no-sync: do not let uv run reinstall lockfile torch and undo the CUDA/CPU pin above
CHECK_PY=(uv run --no-sync python)
if [[ -x .venv/bin/python ]]; then
  CHECK_PY=(.venv/bin/python)
fi
"${CHECK_PY[@]}" - <<'PY'
import torch
print("torch", torch.__version__)
print("cuda_available", torch.cuda.is_available())
if torch.cuda.is_available():
    print("gpu", torch.cuda.get_device_name(0))
PY

if [[ "${MODE}" == "cuda" ]]; then
  if ! "${CHECK_PY[@]}" -c "import torch,sys; sys.exit(0 if torch.cuda.is_available() else 1)"; then
    echo
    echo "WARN: DEVICE=cuda but torch.cuda.is_available()=False."
    echo "Check NVIDIA driver, then re-run: ./deploy/setup.sh cuda"
    echo "Start scripts use uv run --no-sync so they do not overwrite CUDA torch."
  fi
fi

if [[ ! -f checkpoints/devision/model.safetensors ]]; then
  echo "WARN: 无本地模型；有网时首次启动会尝试下载。"
fi

echo
echo "OK. Start:  DEVICE=${MODE} ./start-api.sh"
echo "     Web:  DEVICE=${MODE} ./start-web.sh"
