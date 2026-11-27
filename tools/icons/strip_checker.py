"""抠掉烘焙进像素的「假透明棋盘」背景。

棋盘特征：格边长 20px，两种颜色 238 / 255，起点 (0,0) 为 238。
判定顺序：
  1) 逐格看是否为「整格纯棋盘色」→ 得到纯背景格
  2) 从图像边缘的纯背景格出发，8 邻接生长（这样被头发包围的小格子也能吃掉）
  3) 只对生长到的格子里「确实是棋盘色」的像素置透明，避免啃到角色边缘
  4) 再补一次边缘泛洪，处理被角色切开的半格
角色内部的白色（袖口、高光）因为所在格被角色切开、且与边缘不连通，会被保留。
"""
from collections import deque

import numpy as np
from PIL import Image, ImageFilter

SRC = r"E:\dsh-productwork\assets-src\icon-source.png"
OUT = r"E:\dsh-productwork\assets-src\icon-character.png"
CELL = 20


def main() -> None:
    img = Image.open(SRC).convert("RGBA")
    a = np.array(img)
    rgb = a[:, :, :3].astype(np.int16)
    h, w, _ = rgb.shape

    mx = rgb.max(axis=2)
    mn = rgb.min(axis=2)
    neutral = (mx - mn) <= 8
    checker_px = neutral & ((mn >= 234) & (mx <= 242) | (mn >= 250))

    # 1) 纯背景格（该格 ≥96% 是棋盘色）
    cw = (w + CELL - 1) // CELL
    ch = (h + CELL - 1) // CELL
    pure = np.zeros((ch, cw), dtype=bool)
    for cy in range(ch):
        for cx in range(cw):
            block = checker_px[cy * CELL:(cy + 1) * CELL, cx * CELL:(cx + 1) * CELL]
            if block.size and block.mean() >= 0.55:
                pure[cy, cx] = True

    # 2) 从边缘纯格 8 邻接生长
    seen = np.zeros_like(pure)
    q = deque()
    for cy in range(ch):
        for cx in (0, cw - 1):
            if pure[cy, cx]:
                q.append((cy, cx))
    for cx in range(cw):
        for cy in (0, ch - 1):
            if pure[cy, cx]:
                q.append((cy, cx))
    while q:
        cy, cx = q.popleft()
        if seen[cy, cx]:
            continue
        seen[cy, cx] = True
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                ny, nx = cy + dy, cx + dx
                if 0 <= ny < ch and 0 <= nx < cw and not seen[ny, nx] and pure[ny, nx]:
                    q.append((ny, nx))

    bg = np.zeros((h, w), dtype=bool)
    for cy in range(ch):
        for cx in range(cw):
            if seen[cy, cx]:
                ys = slice(cy * CELL, min((cy + 1) * CELL, h))
                xs = slice(cx * CELL, min((cx + 1) * CELL, w))
                bg[ys, xs] = checker_px[ys, xs]

    # 4) 边缘泛洪补半格
    visited = np.zeros((h, w), dtype=bool)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if checker_px[y, x]:
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if checker_px[y, x]:
                q.append((y, x))
    while q:
        y, x = q.popleft()
        if visited[y, x] or not checker_px[y, x]:
            continue
        visited[y, x] = True
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and checker_px[ny, nx]:
                q.append((ny, nx))
    bg |= visited

    alpha = np.where(bg, 0, 255).astype(np.uint8)
    # 收一下边缘毛刺：把与透明相邻的一圈半透明化，减少白边
    am = Image.fromarray(alpha, mode="L").filter(ImageFilter.MinFilter(3))
    a[:, :, 3] = np.array(am)
    out = Image.fromarray(a, mode="RGBA")

    bbox = out.split()[3].getbbox()
    if bbox:
        out = out.crop(bbox)
    out.save(OUT)
    print("saved", out.size, "transparent ratio",
          round(float((np.array(out)[:, :, 3] == 0).mean()), 3))


if __name__ == "__main__":
    main()
