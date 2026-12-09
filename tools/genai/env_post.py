"""Turn raw A4 generations into shipped PNGs (cut-out, fit, quantize < 1 MiB).

usage: python env_post.py props|rooms|stages
Props land in assets/environments/house/<id>.png at 2x the old SVG size (the loader treats
environment PNGs as 2x), with the old 10 px ground-shadow margin kept under the object.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).parent))
import cutout  # noqa: E402
import env_jobs as J  # noqa: E402

RAW = Path(r"D:\hll-genai\a4\raw")
ROOT = Path(__file__).resolve().parents[2]
ENV = ROOT / "assets" / "environments"
LIMIT = 1024 * 1024 - 4096


def kill_interior_key(img: Image.Image, tol: float = 75.0) -> Image.Image:
    a = np.asarray(img.convert("RGBA")).astype(np.float32)
    d = np.sqrt(((a[..., :3] - np.array([0, 255, 0], np.float32)) ** 2).sum(axis=2))
    a[..., 3] = np.where(d < tol, 0, a[..., 3])
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA")


def save_small(img: Image.Image, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    img.save(dst, optimize=True)
    if dst.stat().st_size <= LIMIT:
        return
    for colors in (256, 192, 128, 96, 64):
        q = img.quantize(colors=colors, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
        q.save(dst, optimize=True)
        if dst.stat().st_size <= LIMIT:
            return
    # last resort: shrink
    w, h = img.size
    while dst.stat().st_size > LIMIT:
        w, h = int(w * 0.9), int(h * 0.9)
        img = img.resize((w, h), Image.LANCZOS)
        img.quantize(colors=128, method=Image.Quantize.FASTOCTREE).save(dst, optimize=True)


def cut_to(src: Path, tmp: Path) -> Image.Image:
    cutout.cut(src, tmp, tol=100.0, pad=2)
    return kill_interior_key(Image.open(tmp))


def post_props() -> None:
    tmp = Path(r"D:\hll-genai\a4\tmp.png")
    for pid, (w, h, _d, wall) in J.PROPS.items():
        src = RAW / "prop" / f"{pid}.png"
        if not src.exists():
            continue
        img = cut_to(src, tmp)
        box = (w * 2, h * 2 - (0 if wall else 2 * 10))
        k = min(box[0] / img.width, box[1] / img.height)
        img = img.resize((max(1, round(img.width * k)), max(1, round(img.height * k))), Image.LANCZOS)
        if not wall:
            canvas = Image.new("RGBA", (img.width, img.height + 20), (0, 0, 0, 0))
            canvas.paste(img, (0, 0))
            img = canvas
        save_small(img, ENV / "house" / f"{pid}.png")
        print("prop", pid, img.size)


def post_rooms() -> None:
    for room in J.ROOMS:
        for tag in ("day", "night"):
            src = RAW / "room" / f"{room}_{tag}_back.png"
            if src.exists():
                img = Image.open(src).convert("RGBA")
                if room == "hallway":
                    # the hallway strip is 960 x 274 in the world: keep the top band
                    img = img.crop((0, 0, img.width, round(img.width / (960 / 274))))
                save_small(img, ENV / f"room_{room}_{tag}.png")
                print("room", room, tag, img.size)
            for layer in ("mid", "fore"):
                src = RAW / "room" / f"{room}_{tag}_{layer}.png"
                if src.exists():
                    img = full_cut(src)
                    if room == "hallway":
                        img = img.crop((0, 0, img.width, round(img.width / (960 / 274))))
                    save_small(img, ENV / "rooms" / room / f"{tag}_{layer}.png")
                    print("room", room, tag, layer)

def full_cut(src: Path) -> Image.Image:
    """Chroma-key a full frame without trimming, so it registers with the back plate."""
    img = Image.open(src).convert("RGB")
    rgb = np.asarray(img).astype(np.float32)
    border = np.concatenate([rgb[:2].reshape(-1, 3), rgb[-2:].reshape(-1, 3), rgb[:, :2].reshape(-1, 3), rgb[:, -2:].reshape(-1, 3)])
    k = np.median(border, axis=0)
    dist = np.sqrt(((rgb - k) ** 2).sum(axis=2))
    bg = cutout._border_fill(dist, 100.0)
    alpha = np.where(bg | (dist < 60), 0, 255).astype(np.uint8)
    a = Image.fromarray(alpha).filter(__import__("PIL.ImageFilter", fromlist=["x"]).GaussianBlur(0.8))
    out = np.dstack([rgb, np.asarray(a)]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


PLACES = [(120, 200), (480, 20), (840, 250)]  # pivot of piece 0, 1, 2 in the 960 x 540 picture
WIDTHS = [230, 260, 230]


def place(i: int, anim: str) -> list[int]:
    x = [130, 480, 840][i]
    if anim == "sway":
        return [x, 0]  # hangs from the top edge
    if anim in ("wobble", "rock"):
        return [x, 370]  # stands on the back edge of the floor
    return [x, 190]


def post_stages() -> None:
    import json

    tmp = Path(r"D:\hll-genai\a4\tmp.png")
    for sid, d in J.STAGES.items():
        base = ENV / "night" / sid
        back = RAW / "stage" / f"{sid}_back.png"
        floor = RAW / "stage" / f"{sid}_floor.png"
        if not back.exists():
            continue
        bimg = Image.open(back).convert("RGBA")
        save_small(bimg, base / "back.png")
        save_small(bimg, ENV / "night" / f"{sid}.png")  # same id as the old SVG
        data = {"back": "back", "floor": "floor", "pieces": []}
        if floor.exists():
            save_small(full_cut(floor), base / "floor.png")
        else:
            continue
        for i, (pid, _desc, anim) in enumerate(d["pieces"]):
            src = RAW / "stage" / f"{sid}_{pid}.png"
            if not src.exists():
                continue
            img = cut_to(src, tmp)
            if max(img.size) > 900:
                k = 900 / max(img.size)
                img = img.resize((round(img.width * k), round(img.height * k)), Image.LANCZOS)
            save_small(img, base / f"{pid}.png")
            data["pieces"].append({"id": pid, "anim": anim, "pos": place(i, anim), "width": WIDTHS[i]})
        if len(data["pieces"]) >= 2:
            (base / "stage.json").write_text(json.dumps(data, indent=2), encoding="utf-8")
        print("stage", sid, len(data["pieces"]))

if __name__ == "__main__":
    {"props": post_props, "rooms": post_rooms, "stages": post_stages}[sys.argv[1]]()


