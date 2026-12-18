"""常驻加载模型的本地推理 API。启动一次后反复调用，不必每次重新 load。

用法:
  uv run python deploy/server.py
  uv run python deploy/server.py --device cpu --port 8000
  uv run python deploy/server.py --default-state "indoor corridor CCTV frame"

接口:
  GET  /health
  POST /predict
  POST /v1/systemone   同上（与官方兼容）

请求 JSON 示例:
  {
    "image": "E:/path/to.jpg",
    "state": "person walking in hallway, security camera view",
    "questions": {
      "using_phone": {
        "type": "noul",
        "instructions": "Is this person using a mobile phone?"
      }
    }
  }

字段说明:
  - image: 本机路径 / URL / Data URI / Base64（Windows 单反斜杠路径也可）
  - state: 文字背景（可选）。也可用别名 background / context。
           字符串、对象或数组均可（与 Jev 一致）。无则用启动参数 --default-state。
  - questions: 必填。英文问题；noul=是非题，choice=选择题。
"""
from __future__ import annotations

import argparse
import json
import os
import re
import time
from pathlib import Path
from typing import Any, Optional

import devision
import uvicorn
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CHECKPOINT = REPO_ROOT / "checkpoints" / "devision"

# "image": "E:\Desktop\..." 这类非法 JSON：把盘符路径里的 \ 先换成 /
_IMAGE_WINPATH_RE = re.compile(
    r'("image"\s*:\s*")([A-Za-z]:\\[^"]*)(")',
    re.IGNORECASE,
)

decider: Any = None
default_state: Any = ""


def _looks_like_local_path(s: str) -> bool:
    """粗判是否像本机路径（相对/绝对/盘符），以便给出比 base64 失败更清楚的报错。"""
    if not s or s.startswith(("http://", "https://", "data:")):
        return False
    if "/" in s or "\\" in s:
        return True
    if len(s) >= 2 and s[1] == ":":
        return True
    # 短相对名，如 examples/a.jpg 已由上面命中；纯文件名也当路径试
    return len(s) < 512 and not s.startswith(("iVBOR", "/9j/", "R0lG"))


def _normalize_local_image(image: Any) -> Any:
    """把 Windows/本地路径规范成存在的绝对路径；URL/Base64 原样返回。

    注意：路径在 **API 所在机器** 上解析，不是 Postman/客户端那台电脑。
    """
    if not isinstance(image, str):
        return image
    s = image.strip().strip('"').strip("'")
    if not s or s.startswith(("http://", "https://", "data:")):
        return s

    candidates = [
        s,
        s.replace("/", "\\"),
        s.replace("\\", "/"),
        os.path.expanduser(s),
    ]
    # 相对路径相对仓库根（启动脚本会 cd 到根），也相对当前工作目录
    for base in (REPO_ROOT, Path.cwd()):
        candidates.append(str(base / s))
        candidates.append(str(base / s.replace("\\", "/")))

    seen: set[str] = set()
    for c in candidates:
        if c in seen:
            continue
        seen.add(c)
        try:
            p = Path(c)
            if p.is_file():
                return str(p.resolve())
        except (OSError, ValueError):
            continue

    if _looks_like_local_path(s):
        raise FileNotFoundError(
            "local image not found on API host: "
            f"{s!r}. Path must exist on the server machine (not the client). "
            "Prefer forward slashes in JSON, e.g. \"E:/pics/a.jpg\", "
            "or send http(s) / data URI / base64."
        )

    try:
        return str(Path(os.path.normpath(s)))
    except (OSError, ValueError):
        return s


def _resolve_state(body: dict) -> Any:
    """请求里的 state / background / context；都没有则用启动时的 --default-state。"""
    for key in ("state", "background", "context"):
        if key not in body:
            continue
        value = body[key]
        # 显式传 null 视为清空背景
        if value is None:
            return ""
        # 空字符串：若配置了默认背景则用默认，否则就是 ""
        if value == "" and default_state not in ("", None):
            return default_state
        return value
    return default_state if default_state is not None else ""


def _parse_body(raw: bytes) -> Any:
    """解析 JSON；兼容 Postman 直接粘贴 E:\\...\\file.jpg（单反斜杠）。"""
    if not raw:
        return None
    text = raw.decode("utf-8-sig")

    try:
        return json.loads(text)
    except json.JSONDecodeError:
        pass

    fixed = _IMAGE_WINPATH_RE.sub(
        lambda m: m.group(1) + m.group(2).replace("\\", "/") + m.group(3),
        text,
    )
    try:
        return json.loads(fixed)
    except json.JSONDecodeError as e:
        raise ValueError(f"invalid JSON: {e}") from e


def create_app() -> FastAPI:
    app = FastAPI(
        title="devision-local",
        version="1.0",
        description="Local deVision API. Optional text background via `state` / `background` / `context`.",
    )

    @app.get("/health")
    def health() -> Any:
        if decider is None:
            return JSONResponse({"status": "starting"}, status_code=503)
        return {
            "status": "ok",
            "model": getattr(getattr(decider, "cfg", None), "model_name", None),
            "checkpoint": app.state.checkpoint,
            "device": app.state.device,
            "default_state": app.state.default_state,
        }

    async def _predict(request: Request) -> Any:
        if decider is None:
            return JSONResponse({"error": "model not loaded"}, status_code=503)
        try:
            body = _parse_body(await request.body())
        except ValueError as e:
            return JSONResponse({"error": str(e)}, status_code=422)
        if not isinstance(body, dict):
            return JSONResponse({"error": "body must be a JSON object"}, status_code=422)

        try:
            image = _normalize_local_image(body.get("image"))
        except FileNotFoundError as e:
            return JSONResponse({"error": str(e)}, status_code=422)
        state = _resolve_state(body)
        questions = body.get("questions")
        if not questions:
            return JSONResponse({"error": "questions is required"}, status_code=422)
        if image is None:
            return JSONResponse({"error": "image is required"}, status_code=422)

        t0 = time.perf_counter()
        try:
            result = decider.predict(image=image, state=state, questions=questions)
        except devision.InvalidRequest as e:
            return JSONResponse({"error": str(e)}, status_code=422)
        except Exception as e:
            return JSONResponse({"error": str(e)}, status_code=500)
        ms = (time.perf_counter() - t0) * 1000
        out = dict(result)
        out["latency_ms"] = round(ms, 1)
        out["image_resolved"] = image if isinstance(image, str) and len(image) < 512 else None
        out["state_used"] = state
        return out

    @app.post("/predict")
    async def predict(request: Request) -> Any:
        return await _predict(request)

    @app.post("/v1/systemone")
    async def systemone(request: Request) -> Any:
        return await _predict(request)

    return app


app = create_app()


def main(argv: Optional[list[str]] = None) -> None:
    global decider, default_state

    p = argparse.ArgumentParser(description="deVision local API server (model loaded once)")
    p.add_argument(
        "--checkpoint",
        default=str(DEFAULT_CHECKPOINT if DEFAULT_CHECKPOINT.is_dir() else "lukbit/devision"),
    )
    p.add_argument("--device", default="cpu", help="cpu / cuda / auto")
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=8000)
    p.add_argument(
        "--default-state",
        default="",
        help="默认文字背景；请求未传 state/background/context 时使用（英文更有效）",
    )
    args = p.parse_args(argv)

    default_state = args.default_state

    from devision.load_progress import run_with_load_bar

    print(f"Loading model ({args.checkpoint}) on {args.device}, please wait ...", flush=True)
    t0 = time.perf_counter()
    decider = run_with_load_bar(
        lambda: devision.load(args.checkpoint, device=args.device),
        desc="Loading model",
    )
    print(f"Model ready in {(time.perf_counter() - t0) * 1000:.0f} ms.", flush=True)

    app.state.checkpoint = args.checkpoint
    app.state.device = args.device
    app.state.default_state = default_state

    print(f"ready: http://{args.host}:{args.port}/predict", flush=True)
    if default_state:
        print(f"default_state: {default_state!r}", flush=True)
    uvicorn.run(app, host=args.host, port=args.port, log_level="info")


if __name__ == "__main__":
    main()
