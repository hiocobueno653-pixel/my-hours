"""把 build/icons_src/*.png 压缩为 assets/icons/3d/<iconKey>.webp（128x128）。

用法（在 flutter_app 目录下）：
    dart run tool/fetch_3d_icons.dart
    python tool/compress_icons.py

依赖：Pillow（仅工具链依赖，不进入 pubspec.yaml）。
总产物体积上限 1.5MB，超出直接失败。
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

SOURCE = Path("build/icons_src")
TARGET = Path("assets/icons/3d")
SIZE = 128
QUALITY = 82
LIMIT_BYTES = 1_500_000


def main() -> int:
    if not SOURCE.exists():
        print(f"缺少源目录 {SOURCE}，请先运行 dart run tool/fetch_3d_icons.dart")
        return 1
    TARGET.mkdir(parents=True, exist_ok=True)
    for stale in TARGET.glob("*.webp"):
        stale.unlink()

    total = 0
    count = 0
    for source in sorted(SOURCE.glob("*.png")):
        with Image.open(source) as image:
            canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
            fitted = image.convert("RGBA")
            fitted.thumbnail((SIZE, SIZE), Image.LANCZOS)
            offset = (
                (SIZE - fitted.width) // 2,
                (SIZE - fitted.height) // 2,
            )
            canvas.paste(fitted, offset, fitted)
            target = TARGET / f"{source.stem}.webp"
            canvas.save(target, "WEBP", quality=QUALITY, method=6)
        total += target.stat().st_size
        count += 1

    print(f"已生成 {count} 个 WebP，总体积 {total} 字节（上限 {LIMIT_BYTES}）")
    if count == 0:
        print("没有可压缩的源文件")
        return 1
    if total > LIMIT_BYTES:
        print("超出体积上限，请降低 QUALITY 或减少图标数量")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
