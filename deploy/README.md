# 本地部署（deploy）

本目录是相对上游训练仓库的**本地运维层**：常驻 API、单次推理、安装与打包。与 `src/`、`scripts/`、`configs/` 的训练/发布流程分离。

## 目录

| 文件 | 作用 |
|---|---|
| `server.py` | 常驻推理 API（模型只 load 一次；支持本机图片路径） |
| `run_infer.py` | 单次本地推理脚本 |
| `start-api.*` | 启动常驻 API |
| `start-web.*` | 启动官方 Web Demo |
| `setup.*` | 目标机安装依赖（cpu / cuda） |
| `pack.*` | 有网环境打包（不含 `.venv`） |
| `pack-offline.*` | 离线包（源码 + 模型 + wheels） |

仓库根目录的 `start-api.*` / `start-web.*` 只是转发到这里，方便双击。

## 前置条件

目标机执行 `setup` / `start-*` 前需已装 **Python 3.11+** 和 **[uv](https://docs.astral.sh/uv/)**。未安装时：

```bash
# Linux / macOS
curl -LsSf https://astral.sh/uv/install.sh | sh
```

```powershell
# Windows
powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
```

## 常用命令

在仓库根目录执行（脚本内部会 `cd` 到根目录）：

```bash
# Windows
set DEVICE=cuda
start-api.bat
start-web.bat
deploy\setup.bat cuda
deploy\pack.bat

# Linux / macOS
DEVICE=cuda ./start-api.sh
DEVICE=cuda ./start-web.sh
./deploy/setup.sh cuda
./deploy/pack.sh
./deploy/pack-offline.sh cuda   # 需已有 checkpoints/devision

# 等价 Python
uv run python deploy/server.py --device cuda --port 8000
uv run python deploy/run_infer.py path/to.jpg --device cpu
```

环境变量：`DEVICE=cpu|cuda`（默认 `cpu`），`PORT=8000`；`start-api` 另支持 `HOST`（默认 `0.0.0.0` 允许局域网；仅本机用 `127.0.0.1`）。

局域网访问示例（服务端）：

```bat
set DEVICE=cuda
set HOST=0.0.0.0
set PORT=8000
start-api.bat
```

客户端用 `http://<服务端局域网IP>:8000/predict`。若仍 `ECONNREFUSED`：确认服务已起来、IP/端口正确，并放行 Windows 防火墙入站（TCP 8000）。

`setup` 会在 `uv sync` 之后用 PyTorch 官方源覆盖安装 CPU 或 CUDA（cu121）版 torch。启动脚本一律 `uv run --no-sync`，避免再次同步 lockfile 把 CUDA torch 换回 CPU 版。

## 数据与模型约定

- 权重：`checkpoints/devision/`（含 `model.safetensors`）；缺失时回退 Hugging Face `lukbit/devision`
- 业务样例图：`examples/pic/<批次>/<摄像头>/`（本地私有，默认不进 Git、不进发布包）
- 官方演示图：`examples/*.jpg`
- `/predict` 的 `image` 若是本地路径：必须是 **API 主机上存在的文件**；跨机请用 URL / Base64 / Data URI

更完整的接口说明见仓库根目录 [README.md](../README.md)。
