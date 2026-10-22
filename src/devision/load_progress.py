"""Show a waiting progress bar while a blocking load runs (e.g. model weights)."""
from __future__ import annotations

import threading
from typing import Callable, TypeVar

T = TypeVar("T")


def run_with_load_bar(fn: Callable[[], T], desc: str = "Loading model") -> T:
    """Run `fn` in a background thread; show a tqdm bar that creeps until it finishes."""
    from tqdm import tqdm

    done = threading.Event()
    box: list = []
    err: list = []

    def worker() -> None:
        try:
            box.append(fn())
        except BaseException as e:  # noqa: BLE001 — re-raise after bar closes
            err.append(e)
        finally:
            done.set()

    threading.Thread(target=worker, daemon=True).start()
    with tqdm(
        total=100,
        desc=desc,
        bar_format="{desc}: {percentage:3.0f}%|{bar}| {elapsed}",
        ncols=78,
        mininterval=0.1,
    ) as bar:
        n = 0
        while not done.wait(0.12):
            if n < 92:
                n += 1
                bar.n = n
                bar.refresh()
        if err:
            raise err[0]
        bar.n = 100
        bar.refresh()
    return box[0]
