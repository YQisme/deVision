<p align="center"><img src="https://raw.githubusercontent.com/byebyebruce/devision/master/assets/logo.png" alt="deVision" width="200"></p>

# deVision

**deVision = Decision + Vision**：看图做决策。输入一张图片和若干英文问题，输出 Jev 格式的答案（`noul` 是非题 / `choice` 选择题）和校准过的概率。SigLIP2 看图，Laya 的 ModernBERT 决策头打分，不生成文字；没有 GPU 也能跑。

模型在 Hugging Face：[`lukbit/devision`](https://huggingface.co/lukbit/devision)（当前模型 **v0.4**）；ModelScope：[`baibaibai000/devision`](https://modelscope.cn/models/baibaibai000/devision)。

## 安装

```bash
pip install devision            # 推理 + HTTP 服务
pip install "devision[train]"   # 再加训练
```

需要 **Python 3.11+** 和 **[uv](https://docs.astral.sh/uv/)**（本仓库开发 / 目标机 `deploy/setup` 都依赖它）。本仓库内用 `uv sync` 装依赖。

本地部署相关文件集中在 [`deploy/`](deploy/)（常驻 API、安装、打包）；根目录的 `start-api` / `start-web` 只是快捷入口。

| 脚本 | 系统 | 作用 |
|---|---|---|
| `start-api.bat` / `start-api.sh` | Win / Linux | 常驻 API（`deploy/server.py`，模型只加载一次） |
| `start-web.bat` / `start-web.sh` | Win / Linux | 官方 Web Demo |
| `deploy/setup.bat` / `deploy/setup.sh` | Win / Linux | 目标机安装依赖（**cpu 与 cuda 二选一**） |
| `deploy/pack.bat` / `deploy/pack.sh` | Win / Linux | 有网环境打包（不含 `.venv`） |
| `deploy/pack-offline.sh` | Linux | 离线包（源码 + 模型 + wheels） |

环境变量（启动脚本通用）：`DEVICE=cpu|cuda`（默认 `cpu`），`PORT=8000`；常驻 API 另支持 `HOST`（默认 `0.0.0.0`，局域网可访问；仅本机则设 `HOST=127.0.0.1`）。详见 [`deploy/README.md`](deploy/README.md)。

---

## 本仓库快速启动

```bash
uv sync
# 建议将模型放到 checkpoints/devision/（含 model.safetensors）
# 也可不放，启动时用 Hugging Face id lukbit/devision（需联网）
```

### 常驻 API（推荐 Postman / 业务调用）

模型进程内常驻，避免每次 `deploy/run_infer.py` 重新 load。

```bash
# Windows：双击 start-api.bat
# 或先选设备再启动：
set DEVICE=cuda
start-api.bat

# Linux / macOS：
chmod +x start-api.sh start-web.sh deploy/*.sh   # 首次
DEVICE=cuda ./start-api.sh          # GPU
DEVICE=cpu  ./start-api.sh          # CPU
PORT=9000 ./start-api.sh            # 改端口

# 等价命令：
uv run python deploy/server.py --device cuda --port 8000
```

| 接口 | 说明 |
|---|---|
| `GET /health` | 健康检查 |
| `POST /predict` | 推理（支持本机图片路径） |
| `POST /v1/systemone` | 同上，兼容官方路径 |

`image` 支持：本机路径（Linux `/data/a.jpg`；Windows `E:\a\b.jpg` 或 `E:/a/b.jpg`）、http(s) URL、Data URI、Base64。

```bash
curl -s http://127.0.0.1:8000/predict -H "Content-Type: application/json" -d '{
  "image": "examples/1-dog-skier.jpg",
  "state": "",
  "questions": {
    "has_dog": {"type": "noul", "instructions": "Is there a dog in the image?"}
  }
}'
```

响应里 `answers.*.noul` 是「陈述成立」的概率（0～1）；`latency_ms` 是本次推理耗时。

### Web Demo（带浏览器页面）

```bash
# Windows：双击 start-web.bat
set DEVICE=cuda
start-web.bat

# Linux：
DEVICE=cuda ./start-web.sh

# 等价：
uv run devision-serve --checkpoint checkpoints/devision --device cuda --port 8000
# 浏览器打开 http://127.0.0.1:8000
```

本地无 checkpoint 时，`start-web` 会回退到 `lukbit/devision`（需联网）。

### 单次脚本

每次都会重新 load 模型，适合试跑；日常请用常驻 API。

```bash
uv run python deploy/run_infer.py
uv run python deploy/run_infer.py path/to/image.jpg --device cpu
```

---

## 打包到另一台电脑

可以打包分发，但**不要直接拷贝 `.venv`**（换机器会坏；CPU / GPU 的 torch 也不同）。

### A. 目标机可以联网

**1. 本机打包**

```bash
./deploy/pack.sh          # Linux / macOS
deploy\pack.bat           # Windows
```

得到 `devision-portable-*.tar.gz` / `.zip`（尽量带上已有的 `checkpoints/devision`）。

**2. 目标机安装（cpu / cuda 只选一个）**

目标机需已装 **Python 3.11+** 和 **uv**（`setup` 会调用 `uv sync`）。若提示 `uv not found`，先安装：

```bash
# Linux / macOS
curl -LsSf https://astral.sh/uv/install.sh | sh
# 装完后重新打开终端，或: source $HOME/.local/bin/env
```

```powershell
# Windows（PowerShell）
powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
# 装完后重新打开终端，确认: uv --version
```

Linux：

```bash
tar -xzf devision-portable-*.tar.gz && cd devision-portable-*

# 仅 CPU：
./deploy/setup.sh cpu
DEVICE=cpu ./start-api.sh

# 或仅 GPU（需已装 NVIDIA 驱动；会装 cu121 版 torch）：
./deploy/setup.sh cuda
DEVICE=cuda ./start-api.sh
```

Windows（解压后进入目录；下面两组只跑一组，不要 cpu 和 cuda 都跑）：

```bat
REM --- 仅 CPU ---
deploy\setup.bat cpu
set DEVICE=cpu
start-api.bat

REM --- 或仅 GPU ---
deploy\setup.bat cuda
set DEVICE=cuda
start-api.bat
```

`setup` 结束后检查输出应类似 `torch 2.x.x+cu121` 且 `cuda_available True`。若变成 `+cpu` / `False`，多半是后来又跑了会同步 lockfile 的 `uv run`（会覆盖 CUDA 版 torch）；请用本仓库自带的 `start-*.bat` / `start-*.sh`（已加 `--no-sync`），或再执行一次 `deploy\setup.bat cuda`。`Failed to hardlink` 只是缓存盘与项目盘不同，可忽略。

### B. 目标机不能联网（离线）

无网机无法访问 PyPI / Hugging Face，须在有网机器打好「离线包」（源码 + **模型** + **wheels** + uv），用 U 盘拷贝。

**务必在与目标机相同的系统上打包**（Linux 无网机 → 在 Linux 或 WSL 执行 `deploy/pack-offline.sh`；不要用 Windows 给 Linux 下 wheel）。

```bash
# 有网机器（与目标同系统）：
# 必须先有 checkpoints/devision/model.safetensors
./deploy/pack-offline.sh cuda          # 或: ./deploy/pack-offline.sh cpu
# 得到 devision-offline-cuda-YYYYMMDD.tar.gz（通常数 GB）

# 无网机器：
tar -xzf devision-offline-cuda-*.tar.gz && cd devision-offline-cuda-*
# 需已有 Python 3.11+，例如：
#   conda create -n devision python=3.11 -y && conda activate devision
./deploy/setup.sh cuda --offline
DEVICE=cuda ./start-api.sh
```

离线包内已含模型，正常启动**不会**再访问外网。

---

## Python API

```python
import devision

decider = devision.load("lukbit/devision")   # 或本地 checkpoint 目录，如 "checkpoints/devision"
# 设备默认 auto（CUDA > MPS > CPU），可指定 device="cpu" / device="cuda"

result = decider.predict(            # 与 decider.decide(...) 相同，predict 是 Laya 的叫法
    image="kitchen.jpg",
    state="",                        # 文字背景；没有就传 ""
    questions={
        "has_fork": {"type": "noul", "instructions": "Is there a fork in the image?"},
        "room": {"type": "choice", "instructions": "Which room is this?",
                 "criteria": {"kitchen": None, "bathroom": "has a sink and a toilet", "bedroom": None}},
    },
)
print(result["answers"]["has_fork"]["noul"])        # 陈述成立的概率
print(result["answers"]["room"]["choice"])          # 概率最高的选项
print(result["answers"]["room"]["probabilities"])   # 每个选项的概率，和为 1
```

- `image`：本地路径、http(s) URL、Data URI、Base64、`bytes` 或 PIL 图片。
- `state`：文字背景，字符串、对象或数组，和 Jev 一样。
- 请求不合法时抛出 `devision.InvalidRequest`。
- 输入图像会 letterbox 到 **256×256** 再推理；同一请求里多道题共用一次图片编码（题越多通常越慢）。

## HTTP 服务（pip 安装后的官方入口）

```bash
devision-serve   # 浏览器打开 http://127.0.0.1:8000 是 web demo
```

仓库内运行 `uv run devision-serve`。默认加载 `lukbit/devision`，也可用 `--checkpoint` 指定其他模型仓库或本地 checkpoint 目录。

常用参数：`--device cpu|cuda|mps`（默认自动），`--no-demo` 只开接口。

```bash
curl -s http://127.0.0.1:8000/v1/systemone -H 'Content-Type: application/json' -d '{
  "image": "https://example.com/kitchen.jpg",
  "state": "customer says the order arrived damaged",
  "questions": {
    "has_fork": {"type": "noul", "instructions": "Is there a fork in the image?"},
    "room": {"type": "choice", "instructions": "Which room is this?",
             "criteria": {"kitchen": null, "bathroom": "has a sink and a toilet", "bedroom": null}}
  }
}'
```

```json
{
  "model": "devision-v0.4",
  "answers": {
    "has_fork": {"type": "noul", "noul": 0.03},
    "room": {"type": "choice", "choice": "kitchen",
             "probabilities": {"kitchen": 0.81, "bathroom": 0.07, "bedroom": 0.12}, "confidence": 0.72}
  },
  "usage": {"input_tokens": 180, "output_tokens": 0}
}
```

- 官方 `devision-serve` 的请求：`image` 是 http(s) URL、Data URI 或 Base64（**不读服务器本地文件**）。本仓库的 `deploy/server.py` / `POST /predict` 额外允许本机路径。
- `choice` 有 2–255 个选项，`criteria` 的值可以加一句说明帮模型区分；不支持 `score`。
- 响应与 Jev 相同：`noul` 是陈述成立的概率；`confidence = (n·p_max − 1)/(n − 1)`。请求不合法返回 422。
- 速度：Mac CPU 上单题 P50 约 0.175 秒、P95 约 0.190 秒（4 线程、FP32、200 道单题请求，排除预热）。

## 适合做什么

用概率做阈值，没把握的转给人或更强的模型；阈值请在自己的数据上验证。

- **适合**：有没有某物、有几个（用选择题问）、是什么类别、颜色材质、室内室外、照片里的上下左右（用选择题问）。
- **不适合**：示意图、图表、地图上比较两处；相对位置的是非题；图中小字（输入 256×256）；非英文、多张图。

## 效果

v0.4 与 laya-vision 201M 在同一批题上逐题比较（差值 95% 区间按图片重采样；POPE 仅比较公开汇总分，没有配对区间）：

| 评测集 | 题数 | laya-vision | deVision v0.4 | 差值 |
|---|---|---|---|---|
| POPE random / popular / adversarial | 3 × 3,000 | 0.836 / 0.819 / 0.777 | **0.899 / 0.873 / 0.824** | +6.3 / +5.4 / +4.7 |
| VQAv2 是非题 | 4,887 | 0.717 | **0.756** | +3.9 [+2.4, +5.3] |
| A-OKVQA | 1,138 | 0.598 | **0.634** | +3.5 [+0.3, +6.6] |
| ScienceQA（带图题） | 2,097 | **0.824** | 0.821 | −0.3 [−2.2, +1.7] |

相对 v0.3（同一批题配对），23 个判定集合里 22 个提升、没有显著退步：镜像关系 +21.2、What'sUp +18.0、CountBench +14.5、Visual7W +7.2、VSR +7.0、GQA +6.1、CLEVR-CoGenT B +4.0、ScienceQA +3.1、MMBench +2.3、POPE +1.7。v0.4 是负责人接受取舍后的采用：事先写下的校准规则未通过（大小、存在题的概率偏保守，MME 略偏自信）。这些集合已多轮用于实验决策，不是新的独立测试；详见 [采用说明](release/v0.4/adoption.md)。

完整结果和每一轮的训练记录见 [`docs/training-log.md`](https://github.com/byebyebruce/devision/blob/master/docs/training-log.md)，模型结构和设计见 [`docs/spec/vision-decision-mvp.md`](https://github.com/byebyebruce/devision/blob/master/docs/spec/vision-decision-mvp.md)。

## 训练

```bash
uv run devision-pipeline configs/example.yaml    # 用示例数据跑通一遍，CPU 上一两分钟
bash scripts/data/build_all.sh data              # 从公开数据集生成训练数据（几十 GB、几个小时）
uv run devision-pipeline configs/scratch.yaml    # 从头训练
```

每一轮训练是 `configs/` 里的一个 YAML，再跑同一个 YAML 是续跑。数据格式见 [`examples/train/`](https://github.com/byebyebruce/devision/tree/master/examples/train)，发布模型 v0.3 的配置是 [`configs/r15-vision.yaml`](https://github.com/byebyebruce/devision/blob/master/configs/r15-vision.yaml)（从 v0.2 继续训练，不是从零训练）。

## 许可

代码和权重为 [Apache-2.0](https://github.com/byebyebruce/devision/blob/master/LICENSE)。训练数据各有条款，部分非商用（如 ScienceQA），请按用途自行核对。
