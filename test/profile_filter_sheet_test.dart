import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wing/core/screens/connection_setup_screen.dart';

void main() {
  testWidgets(
    'Profiles shown sheet keeps Save reachable with many profiles',
    (tester) async {
      // 1080x2520 physical px at density 420 (scale 2.625) -> 411 x 960 logical.
      tester.view.devicePixelRatio = 420 / 160;
      tester.view.physicalSize = const Size(1080, 2520);
      addTearDown(tester.view.reset);

      final profiles = [for (var i = 0; i < 30; i++) 'profile-$i'];
      Set<String>? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const Key('open'),
                onPressed: () async {
                  result = await showModalBottomSheet<Set<String>>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => ProfileFilterSheet(
                      profiles: profiles,
                      selected: const {},
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();

      // Switch "All profiles" off so the 30 checkboxes are listed.
      await tester.tap(find.byKey(const Key('profiles-shown-all')));
      await tester.pumpAndSettle();

      // The first profile is visible and selectable; the list is scrollable.
      await tester.tap(find.byKey(const Key('profiles-shown-profile-0')));
      await tester.pumpAndSettle();

      // Save is on screen and hit-testable without scrolling the sheet.
      final save = find.byKey(const Key('profiles-shown-save'));
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(screen.height));

      // The last profile starts below the fold: it must not be hit-testable
      // until the list is scrolled, so a non-scrolling list cannot pass.
      final last = find.byKey(const Key('profiles-shown-profile-29'));
      expect(last.hitTestable(), findsNothing);
      await tester.scrollUntilVisible(
        last,
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('profiles-shown-list')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(last.hitTestable(), findsOneWidget);
      await tester.tap(last);
      await tester.pumpAndSettle();

      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(result, {'profile-0', 'profile-29'});
    },
  );
}
