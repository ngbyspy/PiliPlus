import 'package:PiliPlus/common/widgets/ipad_glass_sidebar_layout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const headerKey = ValueKey('sidebar-header');
  const buttonsKey = ValueKey('sidebar-buttons');

  Widget sidebar({
    required bool drawer,
    bool hidden = false,
    double height = 500,
  }) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: height,
          child: IpadGlassSidebarLayout(
            drawer: drawer,
            hideLabels: hidden,
            viewPadding: const EdgeInsets.fromLTRB(20, 24, 0, 10),
            header: const SizedBox(key: headerKey, width: 80, height: 120),
            buttons: const SizedBox(
              key: buttonsKey,
              width: double.infinity,
              height: 176,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'drawer consumes the left safe inset once and keeps destinations below header',
    (tester) async {
      await tester.pumpWidget(sidebar(drawer: true));
      final layout = tester.getRect(find.byType(IpadGlassSidebarLayout));
      final buttons = tester.getRect(find.byKey(buttonsKey));
      expect(layout.width, 150);
      expect(buttons.left, 20);
      expect(buttons.width, 130);
      expect(buttons.top, closeTo(25 + 24 + (500 - 25 - 24) * 4 / 9, .001));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rail retains its width and group alignment without doubling safe inset',
    (tester) async {
      await tester.pumpWidget(sidebar(drawer: false));
      final layout = tester.getRect(find.byType(IpadGlassSidebarLayout));
      final header = tester.getRect(find.byKey(headerKey));
      final buttons = tester.getRect(find.byKey(buttonsKey));
      expect(layout.width, 100);
      expect(header.left, 20);
      expect(buttons.left, 20);
      expect(buttons.width, 80);
      const available = 500 - 24 - 10 - 8 - 120 - 8;
      expect(
        buttons.top,
        closeTo(24 + 8 + 120 + 8 + (available - 176) * .75, .001),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('hidden drawer labels retain the original compact width', (
    tester,
  ) async {
    await tester.pumpWidget(sidebar(drawer: true, hidden: true));
    expect(tester.getSize(find.byType(IpadGlassSidebarLayout)).width, 100);
    expect(tester.getSize(find.byKey(buttonsKey)).width, 80);
    expect(tester.takeException(), isNull);
  });

  for (final drawer in [true, false]) {
    testWidgets(
      'short window constrains header and native group without overflow (drawer=$drawer)',
      (tester) async {
        await tester.pumpWidget(sidebar(drawer: drawer, height: 180));
        final buttons = tester.getRect(find.byKey(buttonsKey));
        expect(buttons.top, greaterThanOrEqualTo(24));
        expect(buttons.bottom, lessThanOrEqualTo(180));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
