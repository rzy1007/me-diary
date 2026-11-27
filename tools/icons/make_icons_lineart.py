"""用线稿生成图标：白底 → 暖纸底，深色线条按亮度转成透明度。

源图是 JPEG 白底线稿（没有 alpha），所以不能直接贴；这里用「alpha = 255 - 亮度」
把纸白抠成透明，线条保留，再放到 App 主题的暖纸色上，视觉上就是"画在纸上"。
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SRC = r"E:\dsh-productwork\assets-src\icon-lineart.jpg"
RES = r"E:\dsh-productwork\diary-app\android\app\src\main\res"
PAPER = (247, 243, 234)
INK = (43, 42, 38)          # 跟主题正文色一致，不用纯黑，柔和一点
DPI = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
FG_RATIO = 0.68             # 自适应图标安全区（108dp 里的 66~72dp）


def ink_layer(src: Image.Image) -> Image.Image:
    """白底 → 透明底墨线（RGBA），线条颜色统一为 INK，浓淡靠 alpha。

    源图线条本身很淡（浅灰），直接按亮度转 alpha 会在图标尺寸下消失，
    所以做一次色阶拉伸 + gamma 提亮，再把线条加粗 1px。
    """
    rgb = np.array(src.convert("RGB")).astype(np.float32)
    lum = rgb.mean(axis=2)
    lo, hi = 255.0, 150.0            # 255 → 全透明，150 及更暗 → 不透明
    alpha = np.clip((lo - lum) / (lo - hi), 0.0, 1.0) ** 0.72
    alpha[lum > 248] = 0.0           # 纸白直接清零，去掉 JPEG 噪点
    h, w = alpha.shape
    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[:, :, 0] = INK[0]
    out[:, :, 1] = INK[1]
    out[:, :, 2] = INK[2]
    out[:, :, 3] = (alpha * 255).astype(np.uint8)
    img = Image.fromarray(out, mode="RGBA")
    # 加粗 1px：小尺寸下细线会被降采样吃掉
    a = img.split()[3].filter(ImageFilter.MaxFilter(3))
    img.putalpha(a)
    return img


def fit(img: Image.Image, canvas: int, ratio: float) -> Image.Image:
    target = canvas * ratio
    w, h = img.size
    scale = min(target / w, target / h)
    nw, nh = max(1, round(w * scale)), max(1, round(h * scale))
    small = img.resize((nw, nh), Image.LANCZOS)
    layer = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    layer.paste(small, ((canvas - nw) // 2, (canvas - nh) // 2), small)
    return layer


def square_icon(art: Image.Image, size: int) -> Image.Image:
    base = Image.new("RGBA", (size, size), PAPER + (255,))
    base.alpha_composite(fit(art, size, 0.94))
    return base


def round_icon(art: Image.Image, size: int) -> Image.Image:
    base = square_icon(art, size)
    mask = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size * 4 - 1, size * 4 - 1), fill=255)
    mask = mask.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(base, (0, 0), mask)
    return out


def main() -> None:
    art = ink_layer(Image.open(SRC))
    art.save(r"E:\dsh-productwork\assets-src\icon-lineart-ink.png")

    for name, scale in DPI.items():
        d = os.path.join(RES, f"mipmap-{name}")
        os.makedirs(d, exist_ok=True)
        legacy = round(48 * scale)
        square_icon(art, legacy).save(os.path.join(d, "ic_launcher.png"))
        round_icon(art, legacy).save(os.path.join(d, "ic_launcher_round.png"))
        fg = round(108 * scale)
        fit(art, fg, FG_RATIO).save(os.path.join(d, "ic_launcher_foreground.png"))
        print(f"{name}: legacy {legacy}px, foreground {fg}px")

    # 预览：模拟桌面圆形遮罩
    size = 324
    base = Image.new("RGBA", (size, size), PAPER + (255,))
    base.alpha_composite(Image.open(os.path.join(RES, "mipmap-xxhdpi", "ic_launcher_foreground.png")))
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size - 1, size - 1), fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(base, (0, 0), mask)
    out.save(r"E:\dsh-productwork\assets-src\preview-lineart.png")
    print("preview written")


if __name__ == "__main__":
    main()
