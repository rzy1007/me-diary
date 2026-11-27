"""生成 Android 图标：从带假透明棋盘的源图里抠出角色，输出自适应图标前景 + 传统图标。

棋盘格是「烘焙进像素」的（RGBA 但 alpha 全 255），所以不能靠 alpha 判断，
只能从四边泛洪：只删除与边缘连通的浅色中性像素，角色内部的白色（脸、袖子）会保留。
"""
import os
from collections import deque

import numpy as np
from PIL import Image, ImageDraw

SRC = r"E:\dsh-productwork\assets-src\icon-source.png"
RES = r"E:\dsh-productwork\diary-app\android\app\src\main\res"
PAPER = (247, 243, 234, 255)   # 暖纸底，跟 App 主题一致
DPI = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}


def strip_checker(img: Image.Image) -> Image.Image:
    a = np.array(img.convert("RGBA")).astype(np.int16)
    rgb = a[:, :, :3]
    mx = rgb.max(axis=2)
    mn = rgb.min(axis=2)
    # 棋盘格两种灰：238 与 255，都很浅且接近中性
    bg_like = (mn >= 225) & ((mx - mn) <= 14)

    h, w = bg_like.shape
    visited = np.zeros((h, w), dtype=bool)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if bg_like[y, x]:
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if bg_like[y, x]:
                q.append((y, x))

    while q:
        y, x = q.popleft()
        if visited[y, x] or not bg_like[y, x]:
            continue
        visited[y, x] = True
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and bg_like[ny, nx]:
                q.append((ny, nx))

    a[:, :, 3] = np.where(visited, 0, 255)
    out = Image.fromarray(a.astype(np.uint8), mode="RGBA")
    return out


def trim(img: Image.Image) -> Image.Image:
    bbox = img.split()[3].getbbox()
    return img.crop(bbox) if bbox else img


def fit(img: Image.Image, canvas: int, ratio: float) -> Image.Image:
    """等比缩放到 canvas*ratio 以内，居中放上透明画布"""
    target = canvas * ratio
    w, h = img.size
    scale = min(target / w, target / h)
    nw, nh = max(1, round(w * scale)), max(1, round(h * scale))
    small = img.resize((nw, nh), Image.LANCZOS)
    layer = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    layer.paste(small, ((canvas - nw) // 2, (canvas - nh) // 2), small)
    return layer


def square_icon(char: Image.Image, size: int) -> Image.Image:
    base = Image.new("RGBA", (size, size), PAPER)
    base.alpha_composite(fit(char, size, 0.92))
    return base


def round_icon(char: Image.Image, size: int) -> Image.Image:
    base = square_icon(char, size)
    mask = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size * 4 - 1, size * 4 - 1), fill=255)
    mask = mask.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(base, (0, 0), mask)
    return out


def main() -> None:
    char_path = os.path.join(os.path.dirname(SRC), "icon-character.png")
    char = Image.open(char_path).convert("RGBA")
    print("character:", char.size)

    # 落一份透明角色图，方便以后复用
    os.makedirs(r"E:\dsh-productwork\assets-src", exist_ok=True)
    char.save(r"E:\dsh-productwork\assets-src\icon-character.png")

    for name, scale in DPI.items():
        d = os.path.join(RES, f"mipmap-{name}")
        os.makedirs(d, exist_ok=True)
        legacy = round(48 * scale)
        square_icon(char, legacy).save(os.path.join(d, "ic_launcher.png"))
        round_icon(char, legacy).save(os.path.join(d, "ic_launcher_round.png"))
        # 自适应图标前景：108dp 画布，内容压到 66% 安全区内
        fg = round(108 * scale)
        fit(char, fg, 0.66).save(os.path.join(d, "ic_launcher_foreground.png"))
        print(f"{name}: legacy {legacy}px, foreground {fg}px")

    anydpi = os.path.join(RES, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    for fname, extra in (("ic_launcher.xml", ""), ("ic_launcher_round.xml", "")):
        with open(os.path.join(anydpi, fname), "w", encoding="utf-8") as f:
            f.write(
                '<?xml version="1.0" encoding="utf-8"?>\n'
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@color/ic_launcher_background"/>\n'
                '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
                '</adaptive-icon>\n'
            )

    values = os.path.join(RES, "values")
    os.makedirs(values, exist_ok=True)
    with open(os.path.join(values, "colors.xml"), "w", encoding="utf-8") as f:
        f.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<resources>\n'
            '    <color name="ic_launcher_background">#F7F3EA</color>\n'
            '</resources>\n'
        )
    print("adaptive icon xml + colors.xml written")


if __name__ == "__main__":
    main()
