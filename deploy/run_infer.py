"""本地直接推理（不走 HTTP / 上传）。用法:
  uv run python deploy/run_infer.py
  uv run python deploy/run_infer.py path/to/image.jpg --device cpu
"""
from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

import devision

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_IMAGE = REPO_ROOT / "examples" / "1-dog-skier.jpg"
DEFAULT_CHECKPOINT = REPO_ROOT / "checkpoints" / "devision"


def main() -> None:
    p = argparse.ArgumentParser(description="deVision local inference")
    p.add_argument("image", nargs="?", default=str(DEFAULT_IMAGE), help="本地图片路径")
    p.add_argument("--device", default="cpu", help="cpu / cuda / auto")
    p.add_argument(
        "--checkpoint",
        default=str(DEFAULT_CHECKPOINT if DEFAULT_CHECKPOINT.is_dir() else "lukbit/devision"),
        help="本地 checkpoint 目录或 Hugging Face repo id",
    )
    p.add_argument("--state", default="", help="文字背景，没有就留空")
    args = p.parse_args()

    print(f"image: {args.image}")
    print(f"loading {args.checkpoint} on {args.device} ...")
    t0 = time.perf_counter()
    decider = devision.load(args.checkpoint, device=args.device)
    print(f"load: {(time.perf_counter() - t0) * 1000:.0f} ms")

    # 与 examples/1-dog-skier.jpg（雪坡上的狗 + 滑雪者）相关
    questions = {
        "has_dog": {"type": "noul", "instructions": "Is there a dog in the image?"},
        "has_skier": {"type": "noul", "instructions": "Is there a person skiing in the image?"},
        "on_snow": {"type": "noul", "instructions": "Is the scene set on snow?"},
        "setting": {
            "type": "choice",
            "instructions": "Where is this photo taken?",
            "criteria": {
                "snowy_slope": "outdoor snowy trail or ski slope with trees",
                "beach": "sand and ocean",
                "city_street": "buildings and cars",
                "indoor_room": "inside a building",
            },
        },
    }

    # 预热一次（首次常更慢）
    _ = decider.predict(image=args.image, state=args.state, questions=questions)

    t1 = time.perf_counter()
    result = decider.predict(image=args.image, state=args.state, questions=questions)
    ms = (time.perf_counter() - t1) * 1000
    print(f"predict ({len(questions)} questions): {ms:.0f} ms")
    print(json.dumps(result["answers"], indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
