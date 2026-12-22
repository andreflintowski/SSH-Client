import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_client/data/host_repository.dart';
import 'package:ssh_client/models/host.dart';
import 'package:ssh_client/screens/hosts_screen.dart';
import 'package:ssh_client/widgets/finish.dart';
import 'package:ssh_client/widgets/host_action.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('Search and actions on a narrow $platform screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final repo = HostRepository();
      await repo.load();
      await repo.save(
        const Host(
          id: 'a',
          label: 'Mac mini',
          hostname: 'mini.local',
          username: '',
        ),
      );
      await repo.save(
        const Host(
          id: 'b',
          label: 'MacBook Air',
          hostname: 'air.local',
          username: '',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: finish(Brightness.dark).copyWith(platform: platform),
          home: HostsScreen(repo: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Terminal'), findsNWidgets(2));
      expect(
        find.text('Screen'),
        platform == TargetPlatform.iOS ? findsNWidgets(2) : findsNothing,
      );
      final terminal = tester.getRect(
        find.widgetWithText(TextButton, 'Terminal').first,
      );
      expect(terminal.height, greaterThanOrEqualTo(58));
      if (platform == TargetPlatform.iOS) {
        final screen = tester.getRect(
          find.widgetWithText(TextButton, 'Screen').first,
        );
        expect(screen.top, terminal.top);
        expect(screen.width, terminal.width);
        expect(screen.left - terminal.right, 1);
      } else {
        expect(terminal.width, greaterThan(250));
      }
      await tester.enterText(find.byType(TextField), 'AIR');
      await tester.pumpAndSettle();
      expect(find.text('Mac mini'), findsNothing);
      expect(find.text('MacBook Air'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Mac mini'), findsOneWidget);
    });
  }
  testWidgets('Reduced motion keeps the button still and actionable', (
    tester,
  ) async {
    int presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: HostAction(
              label: 'Connect',
              icon: Icons.terminal,
              onPressed: () => presses++,
            ),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(tester.getCenter(find.text('Connect')));
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    await g.up();
    await tester.pumpAndSettle();
    expect(presses, 1);
  });
}
