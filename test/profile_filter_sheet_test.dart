import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wing/core/screens/connection_setup_screen.dart';

void main() {
  testWidgets(
    'Profiles shown sheet keeps Save reachable with many profiles',
    (tester) async {
      // 1080x2520 at density 420 -> roughly 1.0 x 2.4 logical scale of 2.625.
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
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(result, {'profile-0'});
    },
  );
}
