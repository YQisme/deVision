<p align="center"><img src="./assets/logo.png" alt="deVision" width="200"></p>

# deVision

**deVision = Decision + Vision**，是一款面向视觉理解和结构化决策的模型。输入一张图片、可选的文字背景和若干英文问题，模型根据图像内容为候选答案打分，输出与 Jev 兼容的 JSON 结果及经过温度校准的概率。

当前本地部署使用 **deVision v0.4**，支持 CPU、NVIDIA CUDA GPU 和 Apple MPS，可通过 Python API、HTTP API 或 Web Demo 使用。模型权重见 Hugging Face [`lukbit/devision`](https://huggingface.co/lukbit/devision) 和 ModelScope [`baibaibai000/devision`](https://modelscope.cn/models/baibaibai000/devision)。

![deVision Web Demo](./image-20261103175251035.png)

## 模型原理

### 1. 任务定义

deVision 属于视觉语言模型中的判别式视觉问答模型。每次推理都围绕事先给定的问题和候选答案展开，支持两类决策任务。

| 题型 | 输入 | 输出 | 示例 |
|---|---|---|---|
| `noul`（是非题） | 一个英文问题 | 陈述成立的概率 `P(true)` | 图片中有狗吗？ |
| `choice`（选择题） | 一个英文问题及 2–255 个候选选项 | 每个选项的概率、最优选项及置信度 | 图片里的交通工具属于汽车、公交车还是自行车？ |

`state` 用于提供相关背景，例如 `indoor corridor CCTV frame`，帮助模型理解拍摄环境和问题语境。模型通过一次前向计算直接获得候选答案的分数，`usage.output_tokens` 为 0，因此适合将结果交给业务规则、统计程序或后续工作流处理。

### 2. 网络结构与推理流程

```mermaid
flowchart TD
    A[输入图片] --> B[RGB 转换与 256×256 等比例缩放填充]
    B --> C[SigLIP2 视觉编码器]
    C --> D[256 个图像 Patch 特征]
    D --> E[2×2 Patch 合并与 MLP 投影]
    E --> F[64 个视觉 Token]
    G[背景、英文问题及候选答案] --> H[Laya 文本编码与选项标记]
    F --> I[视觉与文本 Token 拼接]
    H --> I
    I --> J[ModernBERT 多模态编码]
    J --> K[决策头：候选选项 Logits]
    K --> L[温度校准与 Softmax]
    L --> M[结构化答案及概率 JSON]
```

上述流程对应本仓库当前 v0.4 checkpoint 的默认配置，核心实现位于 [`src/devision/model.py`](src/devision/model.py) 与 [`src/devision/infer.py`](src/devision/infer.py)。

#### 图像编码（SigLIP2）

原始图片转换为 RGB，保持宽高比缩放并填充到 256×256 像素。视觉编码器采用 16×16 像素的 Patch，将图片划分为 16×16 网格，共 256 个图像特征，每个特征为 768 维。

SigLIP2 的视觉 Transformer 通过注意力机制提取物体、颜色、场景及空间布局等语义信息。这里使用保留空间网格的 Patch 特征，供后续视觉问答使用。

#### 视觉与语言特征对齐（Projector）

投影层将相邻的 2×2 Patch 特征合并，经过 LayerNorm、线性变换、GELU 和第二次线性变换，将视觉序列压缩为 64 个 Token，同时映射到 ModernBERT 的文本特征维度。这使视觉与文本可以共享同一 Transformer 序列，并降低后续编码的计算开销。特征压缩和输入分辨率也会限制模型对微小目标的辨识能力。

#### 多模态融合（ModernBERT）

Laya 将问题、选项、选项说明和文字背景组织成文本 Token 序列，并为每个选项设置对应的标记位置。模型在 `[CLS]` 后面插入视觉 Token，再由 ModernBERT 对整段序列进行双向编码。

同一张图片可以关联多道题目。推理时视觉编码结果在这些题目之间共享，随后每道题根据自身文字和候选答案完成编码与打分。

#### 决策头与概率校准

Laya 决策头结合题型特征及编码后的选项标记，为每个候选答案生成一个实数分数（Logit）。模型按题型与选项数量选择 checkpoint 中的温度参数 `T`，计算：

```text
P(i) = exp(logit_i / T) / Σ exp(logit_j / T)
```

- `noul` 返回两个候选值 `false`、`true` 中 `true` 的概率。
- `choice` 返回全部候选值的概率分布（总和为 1），最大概率对应 `choice` 字段。
- `confidence = (n × Pmax - 1) / (n - 1)`，其中 `n` 为选项数。均匀分布对应 0，最大概率为 1 时对应 1。

温度校准用于改善输出概率与实际正确率之间的一致性。实际业务仍需通过标注数据验证概率可靠性，尤其是小物体、低清晰度图像和专业场景。

### 3. 模型训练

训练流程主要包括三个阶段。

1. **视觉语言对齐**。通过图像字幕及掩码词预测等任务训练投影层，建立视觉特征与 ModernBERT 语义空间的联系，部分训练配置还使用 LoRA 对文本模型进行适配。
2. **视觉决策训练**。将 VQAv2、GQA、计数、物体存在性及空间关系等数据整理成带有标准答案概率分布的问答样本，使模型学会依据图片和问题给候选选项打分。
3. **验证与温度拟合**。在开发集上评估准确率及负对数似然（NLL）等指标，拟合不同题型和选项规模的温度参数。后续可使用特定业务的错例继续训练，并通过保留验证集和通用样本回放评估能力变化。

代码还包含问题条件视觉注意力、局部图像视图、数字读取和专用读数组合等实验能力，需使用启用这些组件的相应 checkpoint。当前本地 v0.4 配置采用上述基础视觉决策路径。

## 应用场景

deVision 适合将大量图像转换为有明确含义、可按概率筛选的业务数据。以下示例中的问题使用英文，以符合模型的主要训练语料。

| 应用方向 | 可判断的内容 | 英文问题示例 | 题型 |
|---|---|---|---|
| 视频画面巡检 | 是否有人进入画面、是否存在可见物品 | `Is there a person in the corridor?` | `noul` |
| 工业视觉质检 | 配件是否可见、包装是否完整、明显外观异常 | `Is the box visibly damaged?` | `noul` |
| 仓储与货架管理 | 物品类别、货架占用、少量物品计数 | `How many boxes are on the shelf?` | `choice` |
| 门店与零售分析 | 货架状态、商品类型、陈列区域 | `Is the shelf empty?` | `noul` |
| 图片内容审核与归类 | 室内外、场景类别、图像主体 | `Which scene is shown in the image?` | `choice` |
| 交通画面分析 | 可见车辆的类别、明显场景变化 | `Which type of vehicle is shown?` | `choice` |
| 机器人环境感知 | 前方物品类别、可见障碍及相对方位 | `Where is the chair relative to the table?` | `choice` |
| 数据集自动标注 | 对图片进行存在性、属性及场景的初步标注 | `Is there a dog in the image?` | `noul` |

### 业务系统集成示例

以仓库画面巡检为例，业务系统可以定时从摄像头或图片目录获取画面，将图片与多道业务问题一起发送到 deVision HTTP API。

```json
{
  "image": "E:/warehouse/frame.jpg",
  "state": "warehouse entrance, fixed camera image",
  "questions": {
    "has_box": {"type": "noul", "instructions": "Is there a cardboard box in the image?"},
    "box_count": {"type": "choice", "instructions": "How many cardboard boxes are visible?",
                  "criteria": {"0": null, "1": null, "2": null, "3": null, "4": null, "5": null, "6": null}}
  }
}
```

针对 `has_box`，业务程序可以设置三段式处理规则。例如概率 ≥ 0.90 时记录为发现纸箱，概率 ≤ 0.10 时记录为未发现，中间区间进入人工复核。这些阈值仅用于说明集成方式，实际阈值应根据业务数据上的漏报率、误报率和人工复核成本确定。对于 `box_count`，可以同时记录最高概率选项及全部概率，低置信度样本进入复核。

### 能力边界

- 模型的主要输入是单张静态图片。视频应用需要外部程序抽帧，连续轨迹、跨帧跟踪及事件时序判断由业务系统完成。
- 当前默认图像分辨率为 256×256，密集计数、小字、远处物体、复杂图表及细微缺陷的识别能力有限。
- 输出面向预定义候选答案，支持通过程序进行条件判断、筛选和统计。物体坐标、实例分割掩码、自由文本解释和精确 OCR 需使用对应的专用模型。
- 英文题面应清楚、单一，合理设置候选选项和 `state`；接近均匀分布或无法辨识的结果适合转人工复核。
- 在涉及人员安全、设备控制或其他高影响决策的流程中，应结合专用检测系统、独立验证和人工确认。

## 安装

```bash
pip install devision            # 推理 + HTTP 服务
pip install "devision[train]"   # 再加训练
```

需要 **Python 3.11+** 和 **[uv](https://docs.astral.sh/uv/)**（本仓库开发 / 目标机 `deploy/setup` 都依赖它）。本仓库内用 `uv sync` 装依赖。

本地部署相关文件集中在 [`deploy/`](deploy/)（常驻 API、安装、打包）；根目录的 `start-api` / `start-web` 只是快捷入口。

| 脚本 | 系统 | 作用 |
|---|---|---|
| `run.bat` | Windows | 一键启动 Web Demo 并自动打开浏览器，支持 `run.bat api` |
| `start-api.bat` / `start-api.sh` | Win / Linux | 常驻 API（`deploy/server.py`，模型只加载一次） |
| `start-web.bat` / `start-web.sh` | Win / Linux | 官方 Web Demo |
| `deploy/setup.bat` / `deploy/setup.sh` | Win / Linux | 目标机安装依赖（**cpu 与 cuda 二选一**） |
| `deploy/pack.bat` / `deploy/pack.sh` | Win / Linux | 有网环境打包（不含 `.venv`） |
| `deploy/pack-offline.sh` | Linux | 离线包（源码 + 模型 + wheels） |

环境变量（启动脚本通用）：`DEVICE=cpu|cuda`（默认 `cpu`），`PORT=8000`；常驻 API 另支持 `HOST`（默认 `0.0.0.0`，局域网可访问；仅本机则设 `HOST=127.0.0.1`）。详见 [`deploy/README.md`](deploy/README.md)。

---

## 本仓库快速启动

Windows 下直接双击 `run.bat` 即可启动 Web Demo，模型及服务就绪后自动打开浏览器 http://127.0.0.1:8000/（首次使用会安装依赖，自动选择可用设备）。运行 `run.bat api` 可单独启动支持本机图片路径的常驻 API。已有虚拟环境会直接复用。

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

`image` 支持：本机路径、http(s) URL、Data URI、Base64。

**本机路径在 API 所在机器上读文件**（局域网从别的电脑调用时，不能写客户端自己的盘符路径）。Windows JSON 请用正斜杠或双反斜杠：`"E:/a/b.jpg"` 或 `"E:\\a\\b.jpg"`（不要写未转义的 `"E:\a\b.jpg"`）。相对路径相对仓库根，例如 `"examples/1-dog-skier.jpg"`。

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

常用参数：`--device cpu|cuda|mps`（默认自动），`--no-demo` 只开接口，仓库当前源码支持 `--open-browser` 在服务启动后自动打开 Web Demo。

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

## 业务问题设计与计数示例

用概率做阈值，没把握的转给人或更强的模型；阈值请在自己的数据上验证。

- **适合**：有没有某物、有几个（用选择题问）、是什么类别、颜色材质、室内室外、照片里的上下左右（用选择题问）。
- **不适合**：示意图、图表、地图上比较两处；相对位置的是非题；图中小字（输入 256×256）；非英文、多张图。
- **计数**：一律用 `choice`，选项用数字字符串（`"0"`…`"6"`），不要用是非题。带限定条件的计数（如「几个男人 / 几个女人」）比「一共几人」更难，建议拆成两道题，并可用一道总人数题做对照。人很小、遮挡多或概率接近均匀时转人工。

按性别数人数的请求示例：

```json
{
  "image": "examples/2-tennis-lying.jpg",
  "state": "outdoor photo of people",
  "questions": {
    "n_men": {
      "type": "choice",
      "instructions": "How many men are in the image?",
      "criteria": {"0": "no adult male person", "1": null, "2": null, "3": null, "4": null, "5": null}
    },
    "n_women": {
      "type": "choice",
      "instructions": "How many women are in the image?",
      "criteria": {"0": "no adult female person", "1": null, "2": null, "3": null, "4": null, "5": null}
    },
    "n_people": {
      "type": "choice",
      "instructions": "How many people are in the image?",
      "criteria": {"0": null, "1": null, "2": null, "3": null, "4": null, "5": null, "6": null}
    }
  }
}
```

## 纠正错判与续训

偶尔几条错：优先改题面 / `state` / 业务门槛（问题用英文；相近选项在 `criteria` 里加一句区分；相对位置用选择题）。同一类错反复出现再收集标注续训。

### 1. 把错例写成训练 JSONL

每条 = 图 + 题 + 正确的 `gold` 概率分布。格式与 [`examples/train/`](examples/train/) 相同：`noul` 的 gold 键固定为 `false` / `true`；`choice` 的 gold 键必须与 `criteria` 一致。可选 `state_text`（推理时相当于 `state`）。

按性别计数的纠错样本示例：

```json
{"id": "gender-count:001", "source": "my_cctv", "image_id": "cam:001",
 "image": "my_data/images/001.jpg",
 "state_text": "indoor corridor CCTV frame",
 "questions": {
   "n_men": {"type": "choice", "instructions": "How many men are in the image?",
             "criteria": {"0": null, "1": null, "2": null, "3": null, "4": null}},
   "n_women": {"type": "choice", "instructions": "How many women are in the image?",
               "criteria": {"0": null, "1": null, "2": null, "3": null, "4": null}}
 },
 "gold": {
   "n_men": {"probabilities": {"0": 0.0, "1": 0.0, "2": 1.0, "3": 0.0, "4": 0.0}},
   "n_women": {"probabilities": {"0": 0.0, "1": 1.0, "2": 0.0, "3": 0.0, "4": 0.0}}
 }}
```

标注注意：选项顺序打乱；正确答案附近要有干扰项；多收易混样本（背影、远景、半遮挡）；训练图与验证图用不同的 `image_id`；该场景建议至少几百条，男女人数分布尽量均衡。

### 2. 从现有 checkpoint 续训

不必从头训。用 YAML 的 `init` 指向本地 `checkpoints/devision` 或 `lukbit/devision`，只跑决策阶段（`kind: train`）。可参考 [`configs/pub-only-a100.yaml`](configs/pub-only-a100.yaml)、[`configs/example.yaml`](configs/example.yaml)。

```yaml
# configs/gender-count-fix.yaml（示例）
name: gender-count-fix
device: cuda   # 或 cpu / mps
stages:
  - name: stage2
    kind: train
    init: checkpoints/devision
    data: my_data/gender_count_train.jsonl
    val: my_data/gender_count_val.jsonl
    params:
      epochs: 1
      lr_new: 2.0e-5
      lr_head: 1.0e-5
      lr_lora: 5.0e-5
      warmup: 100
```

```bash
pip install "devision[train]"                 # 本仓库 uv sync 已含训练依赖
uv run devision-pipeline configs/example.yaml # 先用示例数据确认流程
uv run devision-pipeline configs/gender-count-fix.yaml
```

同一 YAML 再跑会从 `runs/<name>/.../resume.pt` 续跑。只有纠错集、没有通用题回放时容易忘掉旧能力：尽量混入一部分普通计数 / 存在题，或只训 1 epoch、保持较小学习率。

训完后用新权重起常驻 API：

```bash
uv run python deploy/server.py --checkpoint runs/gender-count-fix/stage2 --device cuda
```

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

每一轮训练是 `configs/` 里的一个 YAML，再跑同一个 YAML 是续跑。数据格式见 [`examples/train/`](examples/train/)，发布模型 v0.3 的配置是 [`configs/r15-vision.yaml`](configs/r15-vision.yaml)（从 v0.2 继续训练，不是从零训练）。

业务场景上的错判纠正、按性别计数续训等，见上文「纠正错判与续训」。从已有权重继续训时，把 YAML 的 `init` 设为 `checkpoints/devision` 或 `lukbit/devision` 即可（参考 [`configs/pub-only-a100.yaml`](configs/pub-only-a100.yaml)）。

## 许可

代码和权重为 [Apache-2.0](https://github.com/byebyebruce/devision/blob/master/LICENSE)。训练数据各有条款，部分非商用（如 ScienceQA），请按用途自行核对。

## 参考源项目

本仓库的视觉决策模型、训练流程与 Jev 兼容接口基于上游 deVision 开源项目。本地部署脚本和 Web Demo 启动方式在此基础上进行了适配。

- 原 GitHub 仓库：[byebyebruce/devision](https://github.com/byebyebruce/devision)