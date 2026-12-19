# Third-party notices

## FluidGlass 0.5.7

- Copyright 2026 Tianli
- Licensed under the Apache License, Version 2.0
- Source: https://pub.dev/packages/fluid_glass

FluidGlass includes work derived from:

- AndroidLiquidGlass — Copyright 2025 Kyant, Apache-2.0
  https://github.com/Kyant0/AndroidLiquidGlass
- Shapes — Copyright 2025 Kyant, Apache-2.0
  https://github.com/Kyant0/Shapes
- coui17 — Copyright 2025-2026 compose-coui-ui contributors, Apache-2.0
  (fork of COUI, itself a fork of Miuix)

The full Apache-2.0 license and upstream file-level mapping are distributed
with the FluidGlass package in its `LICENSE`, `NOTICE` and
`THIRD_PARTY_NOTICES.md` files.

## prism_ui 0.1.3（GitHub main，commit 56c7cde，2026-12-17）

- Licensed under GNU General Public License v3.0（GPL-3.0）
- Source: https://github.com/chen08209/prism_ui
- Bundled at `third_party/prism_ui/`（含上游 `LICENSE` 与 `NOTICE`）
- 本地兼容补丁：`lib/prism_list.dart` 与 `lib/route_motion_hold.dart` 增加
  `package:flutter/rendering.dart show ScrollCacheExtent` import，以便在 Flutter 3.47 上编译。

prism_ui 的 NOTICE 列出其内嵌的第三方来源（material_color_utilities、shapes、
super_sliver_list、navigator_resizable、Flutter ink_sparkle），详见
`third_party/prism_ui/NOTICE`。

## Outfit Font

- Copyright 2021 The Outfit Project Authors (https://github.com/Outfitio/Outfit-Fonts)
- Licensed under the SIL Open Font License, Version 1.1
- Bundled as Latin/numeral static weights (`assets/fonts/Outfit-*.ttf`); CJK glyphs continue to use platform system fonts.
