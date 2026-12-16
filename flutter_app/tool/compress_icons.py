"""把 build/icons_src/*.png 压缩为 assets/icons/3d/<iconKey>.webp（160x160）。

用法（在 flutter_app 目录下）：
    dart run tool/fetch_3d_icons.dart
    python tool/compress_icons.py

依赖：Pillow（仅工具链依赖，不进入 pubspec.yaml）。
总产物体积上限 2MB，超出直接失败。
"""

from __future__ import annotations

import sys
from io import BytesIO
from pathlib import Path

from PIL import Image

SOURCE = Path("build/icons_src")
TARGET = Path("assets/icons/3d")
SIZE = 160
QUALITY = 90
LIMIT_BYTES = 2_000_000


def main() -> int:
    if not SOURCE.exists():
        print(f"缺少源目录 {SOURCE}，请先运行 dart run tool/fetch_3d_icons.dart")
        return 1
    sources = sorted(SOURCE.glob("*.png"))
    if not sources:
        print("没有可压缩的源文件")
        return 1
    missing = {icon.stem for icon in TARGET.glob("*.webp")} - {
        source.stem for source in sources
    }
    if missing:
        print(f"源文件不完整：{', '.join(sorted(missing))}")
        return 1

    rendered = {}
    for source in sources:
        with Image.open(source) as image:
            canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
            original = image.convert("RGBA")
            bounds = original.getchannel("A").getbbox()
            if bounds is None:
                print(f"源图像完全透明：{source}")
                return 1
            fitted = original.crop(bounds)
            fitted.thumbnail((SIZE - 16, SIZE - 16), Image.Resampling.LANCZOS)
            offset = (
                (SIZE - fitted.width) // 2,
                (SIZE - fitted.height) // 2,
            )
            canvas.alpha_composite(fitted, offset)
            with BytesIO() as output:
                canvas.save(output, "WEBP", quality=QUALITY, method=6)
                rendered[source.stem] = output.getvalue()

    total = sum(map(len, rendered.values()))
    if total > LIMIT_BYTES:
        print("超出体积上限，请降低 QUALITY 或减少图标数量")
        return 1
    TARGET.mkdir(parents=True, exist_ok=True)
    for key, content in rendered.items():
        (TARGET / f"{key}.webp").write_bytes(content)
    print(f"已生成 {len(rendered)} 个 WebP，总体积 {total} 字节（上限 {LIMIT_BYTES}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
