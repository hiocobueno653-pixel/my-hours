import 'package:prism_ui/icons/glyph.dart' as pg;

/// 底栏四个入口在 prism_ui 里的 24pt 线描字形；与 `Glyphs` 同一笔画系统。
abstract final class PrismGlyphs {
  static const work = pg.Glyph([
    pg.GlyphCircle(12, 12, 8.4, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 7.2),
      pg.GlyphVertex(12, 12),
      pg.GlyphVertex(15.6, 14.2),
    ], role: pg.GlyphRole.line),
  ]);

  static const ledger = pg.Glyph([
    pg.GlyphBox(3.6, 6.4, 20.4, 19.2, 4, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(3.8, 10),
      pg.GlyphVertex(20.2, 10),
    ], role: pg.GlyphRole.line),
    pg.GlyphCircle(16.4, 14.7, 1.5, role: pg.GlyphRole.line),
  ]);

  static const stats = pg.Glyph([
    pg.GlyphBox(4.5, 13.5, 8.2, 19.5, 1.3, role: pg.GlyphRole.line),
    pg.GlyphBox(9.5, 9.5, 14.5, 19.5, 1.3, role: pg.GlyphRole.line),
    pg.GlyphBox(15.8, 4.5, 19.5, 19.5, 1.3, role: pg.GlyphRole.line),
  ]);

  static const mine = pg.Glyph([
    pg.GlyphCircle(12, 8.4, 3.4),
    pg.GlyphArc(12, 20.2, 6.2, 3.55, 2.35),
  ]);

  static const plus = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 5),
      pg.GlyphVertex(12, 19),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(5, 12),
      pg.GlyphVertex(19, 12),
    ], role: pg.GlyphRole.line),
  ]);
}
