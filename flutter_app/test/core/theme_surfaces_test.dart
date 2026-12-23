import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/ui/prism_scope.dart';
import 'package:prism_ui/hct/hct.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

void main() {
  double contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final light = la > lb ? la : lb;
    final dark = la > lb ? lb : la;
    return (light + 0.05) / (dark + 0.05);
  }

  test('四套配色都保持 page / card / block / inset 的层级差', () {
    for (final style in AppColorStyle.values) {
      final light = AppColors.light.withAccent(
        AppColors.light.primary,
        isDark: false,
        style: style,
      );
      final dark = AppColors.dark.withAccent(
        AppColors.dark.primary,
        isDark: true,
        style: style,
      );

      expect(
        {light.page, light.card, light.block, light.inset},
        hasLength(4),
        reason: '$style light surfaces collapsed',
      );
      expect(
        {dark.page, dark.card, dark.block, dark.inset},
        hasLength(4),
        reason: '$style dark surfaces collapsed',
      );

      expect(
        light.card.computeLuminance(),
        greaterThan(light.page.computeLuminance()),
        reason: '$style light card must lift above page',
      );
      expect(
        light.page.computeLuminance(),
        greaterThan(light.block.computeLuminance()),
        reason: '$style light page must stay above block',
      );
      expect(
        light.block.computeLuminance(),
        greaterThan(light.inset.computeLuminance()),
        reason: '$style light block must stay above inset',
      );

      expect(
        dark.inset.computeLuminance(),
        greaterThan(dark.block.computeLuminance()),
        reason: '$style dark inset must stay above block',
      );
      expect(
        dark.block.computeLuminance(),
        greaterThan(dark.card.computeLuminance()),
        reason: '$style dark block must stay above card',
      );
      expect(
        dark.card.computeLuminance(),
        greaterThan(dark.page.computeLuminance()),
        reason: '$style dark card must lift above page',
      );
      expect(
        contrastRatio(light.primary, light.onPrimary),
        greaterThan(4.0),
        reason: '$style light primary text contrast',
      );
      expect(
        contrastRatio(dark.primary, dark.onPrimary),
        greaterThan(4.0),
        reason: '$style dark primary text contrast',
      );
    }
  });

  test('Dock 选中底色跟随自定义主色，不再使用收入绿色', () {
    final accents = [AppColors.light.primary, const Color(0xFF8753D6)];
    for (final accent in accents) {
      for (final style in AppColorStyle.values) {
        final prismStyle = switch (style) {
          AppColorStyle.vivid => pu.ColorStyle.vivid,
          AppColorStyle.atmospheric => pu.ColorStyle.tinted,
          AppColorStyle.soft => pu.ColorStyle.soft,
          AppColorStyle.monochrome => pu.ColorStyle.monochrome,
        };
        for (final isDark in [false, true]) {
          final base = isDark ? AppColors.dark : AppColors.light;
          final colors = base.withAccent(accent, isDark: isDark, style: style);
          final scheme = prismSchemeFor(colors, style: style);
          final seeded = pu.seededColorScheme(
            seedColor: colors.primary,
            brightness: isDark ? Brightness.dark : Brightness.light,
            style: prismStyle,
          );

          expect(
            scheme.secondary,
            seeded.secondary,
            reason: '$accent / $style / $isDark',
          );
          expect(
            scheme.secondary,
            isNot(colors.income),
            reason: '$accent / $style / $isDark',
          );
          expect(scheme.secondaryContainer, isNot(colors.incomeSoft));
          final secondaryHct = Hct.fromInt(scheme.secondary.toARGB32());
          if (style == AppColorStyle.monochrome) {
            expect(secondaryHct.chroma, lessThan(3.0));
          } else {
            final primaryHct = Hct.fromInt(colors.primary.toARGB32());
            final rawDiff = (secondaryHct.hue - primaryHct.hue).abs();
            final hueDiff = rawDiff > 180 ? 360 - rawDiff : rawDiff;
            expect(
              hueDiff,
              lessThan(2.5),
              reason: '$accent / $style / $isDark',
            );
            final platter = Color(
              Hct.from(
                secondaryHct.hue,
                secondaryHct.chroma,
                isDark ? 4.0 : 90.0,
              ).toInt(),
            );
            if (!isDark && accent == AppColors.light.primary) {
              expect(platter.b, greaterThan(platter.g));
            }
          }
        }
      }
    }
  });
}
