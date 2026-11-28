#!/usr/bin/env python3
"""生成 CloudPiano（云弹琴）App 图标：极光墨青毛玻璃 + 云朵 + 钢琴键。

设计取自 CloudPiano/Theme/GlassTheme.swift 主题 0「极光墨青」：
  bgTop #14212A / bgBottom #0A1116 / accent #5CEAD0
输出 1024x1024 不透明 PNG（iOS App 图标不允许 alpha 通道）。
"""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = "CloudPiano/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
S = 2048  # 2x 超采样后缩小，获得平滑边缘

BG_TOP = (0x14, 0x21, 0x2A)
BG_BOTTOM = (0x0A, 0x11, 0x16)
ACCENT = (0x5C, 0xEA, 0xD0)
ACCENT_DEEP = (0x1F, 0x9E, 0x8C)
GLASS = (255, 255, 255)


def smoothstep(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def base_background():
    # 垂直渐变
    y = np.linspace(0.0, 1.0, S, dtype=np.float64)[:, None]
    for c in range(3):
        col = BG_TOP[c] + (BG_BOTTOM[c] - BG_TOP[c]) * smoothstep(y * 1.15)
        if c == 0:
            arr = np.zeros((S, S, 3), dtype=np.float64)
        arr[:, :, c] = col
    # 极光光晕：主光晕偏左上，副光晕右下
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float64)
    for (cx, cy, rad, color, power) in (
        (0.34, 0.26, 0.72, ACCENT, 0.42),
        (0.86, 0.88, 0.55, ACCENT_DEEP, 0.30),
    ):
        d = np.sqrt(((xx / S - cx) ** 2) + ((yy / S - cy) ** 2)) / rad
        mask = (1.0 - smoothstep(d)) ** 2 * power
        for c in range(3):
            arr[:, :, c] += (color[c] - arr[:, :, c]) * mask
    return arr


def gradient_fill(size, top, bottom, span=None):
    """竖直渐变 RGBA 图层；span 限定渐变发生的 y 区间。"""
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    px = np.zeros((size[1], size[0], 4), dtype=np.uint8)
    if span is None:
        y = np.linspace(0.0, 1.0, size[1])[:, None]
    else:
        ys = np.arange(size[1], dtype=np.float64)
        y = smoothstep((ys - span[0]) / max(1.0, span[1] - span[0]))[:, None]
    for c in range(3):
        px[:, :, c] = (top[c] + (bottom[c] - top[c]) * y).astype(np.uint8)
    px[:, :, 3] = 255
    return Image.fromarray(px, "RGBA")


def main():
    arr = base_background()

    card = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(card)
    m, r = 214, 372
    d.rounded_rectangle([m, m, S - m, S - m], radius=r,
                        fill=(255, 255, 255, 13), outline=(255, 255, 255, 44), width=4)
    # 顶部内侧柔光，模拟毛玻璃边缘反光
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.rounded_rectangle([m + 6, m + 6, S - m - 6, S - m - 6], radius=r,
                         outline=(255, 255, 255, 90), width=10)
    glow = glow.filter(ImageFilter.GaussianBlur(18))
    top_only = Image.new("L", (S, S), 0)
    ImageDraw.Draw(top_only).rectangle([0, 0, S, int(S * 0.42)], fill=255)
    glow.putalpha(Image.composite(glow.split()[3], Image.new("L", (S, S), 0), top_only))
    card = Image.alpha_composite(card.filter(ImageFilter.GaussianBlur(1.2)), glow)

    # ---- 云朵 ----
    cloud_mask = Image.new("L", (S, S), 0)
    cd = ImageDraw.Draw(cloud_mask)
    puffs = [(742, 1006, 196), (1000, 902, 268), (1268, 996, 198)]
    for (cx, cy, rad) in puffs:
        cd.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=255)
    cd.rounded_rectangle([676, 980, 1352, 1206], radius=110, fill=255)
    cloud_grad = gradient_fill((S, S), (0xB8, 0xFA, 0xEE), (0x1C, 0xA0, 0x91), span=(862, 1218))
    cloud = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cloud.paste(cloud_grad, (0, 0), cloud_mask)

    # 云朵上缘高光：取 mask 与向下位移 mask 的差集，只在上缘留下一条柔光带
    from PIL import ImageChops
    shifted = ImageChops.offset(cloud_mask, 0, 26)
    edge = ImageChops.subtract(cloud_mask, shifted).filter(ImageFilter.GaussianBlur(9))
    rim = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    rim.putalpha(ImageChops.multiply(edge, cloud_mask).point(lambda v: int(v * 0.85)))

    # ---- 钢琴键 ----
    keys = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    kd = ImageDraw.Draw(keys)
    left, right = 420, 1628
    top, bottom = 1150, 1704
    n = 8
    step = (right - left) / n
    gap = 9
    key_r = 26
    for i in range(n):
        x0 = left + i * step + gap / 2
        x1 = left + (i + 1) * step - gap / 2
        kd.rounded_rectangle([x0, top, x1, bottom], radius=key_r,
                             fill=(246, 251, 250, 246))
        kd.rounded_rectangle([x0 + 8, top + 8, x1 - 8, top + 74], radius=key_r // 2,
                             fill=(255, 255, 255, 255))
    # 黑键（C# D# F# G# A#）
    black_w, black_h = 62, 322
    for i in (0, 1, 3, 4, 5):
        cx = left + (i + 1) * step
        x0 = cx - black_w / 2
        kd.rounded_rectangle([x0, top - 26, x0 + black_w, top + black_h], radius=22,
                             fill=(0x0B, 0x14, 0x18, 255))
        kd.rounded_rectangle([x0 + 9, top - 6, x0 + black_w - 9, top + 96], radius=16,
                             fill=(0x2A, 0x3B, 0x42, 255))
    # 键面阴影，增加层次
    shadow = keys.filter(ImageFilter.GaussianBlur(16))
    keys_shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    keys_shadow.paste((0, 0, 0, 150), (0, 18), shadow.split()[3])

    # 云朵外发光，让主体从深色背景里浮起来
    halo = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    halo.paste((0x5C, 0xEA, 0xD0, 90), (0, 0), cloud_mask.filter(ImageFilter.GaussianBlur(46)))

    layers = [card, halo, keys_shadow, cloud, rim, keys]
    for layer in layers:
        arr = np.dstack([arr, np.full((S, S), 255.0)])
        la = np.asarray(layer).astype(np.float64)
        a = la[:, :, 3:4] / 255.0
        arr[:, :, :3] = arr[:, :, :3] * (1 - a) + la[:, :, :3] * a

    img = Image.fromarray(np.clip(arr[:, :, :3], 0, 255).astype(np.uint8), "RGB")
    # 轻微暗角，聚焦中心
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float64)
    vig = 1.0 - 0.16 * smoothstep((np.sqrt((xx / S - 0.5) ** 2 + (yy / S - 0.5) ** 2) / 0.72) ** 2)
    img = Image.fromarray(
        np.clip(np.asarray(img).astype(np.float64) * vig[:, :, None], 0, 255).astype(np.uint8), "RGB")

    img = img.resize((1024, 1024), Image.LANCZOS).convert("RGB")
    img.save(OUT, optimize=True)
    img.resize((256, 256), Image.LANCZOS).save("/root/cloudpianoios/tools/icon-preview.png")
    print("saved", OUT, img.size, img.mode)


if __name__ == "__main__":
    main()
