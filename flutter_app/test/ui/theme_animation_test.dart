import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/main.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('应用根改用 prism_ui 的 PrismApp', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWithValue(settings)],
        child: MyHoursApp(settings: settings),
      ),
    );

    expect(find.byType(pu.PrismApp), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
