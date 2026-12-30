import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talku/app.dart';

void main() {
  testWidgets('Talku mobile flow: Auth -> Inbox -> Chat -> Call -> Minimize', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(430, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: TalkuApp()));
    await tester.pumpAndSettle();

    // 1. Toggle Create Account and back to Sign In
    await tester.tap(find.text('Create Account').first);
    await tester.pumpAndSettle();
    expect(find.text('Display Name'), findsOneWidget);
    expect(find.text('Confirm Password'), findsOneWidget);

    await tester.tap(find.text('Sign In').first);
    await tester.pumpAndSettle();

    // 2. Sign in -> MessagesHomeScreen
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'you@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'secret123',
    );
    await tester.tap(find.text('Sign In').last);
    await tester.pumpAndSettle();

    expect(find.text('Talku'), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Unread'), findsOneWidget);

    // 3. Open first chat from threads list
    await tester.tap(find.text('Free for a quick call tonight?'));
    await tester.pumpAndSettle();
    expect(find.text('Active now'), findsOneWidget);

    // 4. Open inline Emoji Picker, insert emoji, and send message
    await tester.tap(find.byTooltip('Emoji'));
    await tester.pumpAndSettle();
    expect(find.text('Smileys'), findsOneWidget);
    await tester.tap(find.text('😀').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello Talku! 😀');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Hello Talku! 😀'), findsOneWidget);

    // 5. Open Audio Call -> Minimize to floating pill -> Maximize -> End Call
    await tester.tap(find.byTooltip('Audio Call'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Connected · HD Audio'), findsOneWidget);

    // Minimize via the new top-left minimize button and ensure it doesn't stick at (0,0)
    await tester.tap(find.byTooltip('Minimize call'));
    await tester.pumpAndSettle();
    final pillFinder = find.text('Tsunayoshi').last;
    expect(pillFinder, findsOneWidget);
    final pillTopLeft = tester.getTopLeft(pillFinder);
    expect(pillTopLeft.dx, greaterThan(100));

    // Tap floating pill to restore full call screen, then end call
    await tester.tap(pillFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.call_end_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Active now'), findsOneWidget);
  });

  testWidgets('Talku desktop flow: SeaTalk login -> 3-column shell -> Sign Out', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: TalkuApp()));
    await tester.pumpAndSettle();

    // SeaTalk-style desktop login showcase is visible
    expect(find.textContaining('Simple messaging'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'desktop@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'secret123',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pumpAndSettle();

    // Desktop 3-column shell: open a chat in the right pane
    await tester.tap(find.text('Free for a quick call tonight?'));
    await tester.pumpAndSettle();
    expect(find.text('Active now'), findsOneWidget);

    // Desktop Messenger-style Video Call: PiP -> Side-by-Side Split -> End
    await tester.tap(find.byTooltip('Video Call'));
    await tester.pumpAndSettle();
    expect(find.text('You'), findsOneWidget);
    expect(find.byTooltip('Switch to Side-by-Side view'), findsOneWidget);

    await tester.tap(find.byTooltip('Switch to Side-by-Side view'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Switch to Picture-in-Picture'), findsOneWidget);
    expect(find.text('Camera preview (Front)'), findsOneWidget);

    // Minimize into Messenger-style floating video window on desktop web
    await tester.tap(find.byTooltip('Minimize call'));
    await tester.pumpAndSettle();
    final expandFinder = find.bySemanticsLabel('Expand call');
    expect(expandFinder, findsOneWidget);
    final expandPos = tester.getTopLeft(expandFinder);
    // Floating video window sits in the bottom-right quadrant on desktop
    expect(expandPos.dx, greaterThan(900));
    expect(expandPos.dy, greaterThan(500));

    // Toggle mute right from the floating video window, then end call
    await tester.tap(find.bySemanticsLabel('Mute'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Unmute'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('End call'));
    await tester.pumpAndSettle();

    // Switch to Connect tab on left rail
    await tester.tap(find.byTooltip('Connect / Add friend'));
    await tester.pumpAndSettle();
    expect(find.text('New connection'), findsOneWidget);

    // Switch to Profile tab and Sign Out (must return to LoginScreen, not black screen)
    await tester.tap(find.byTooltip('Settings & Profile'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sign Out'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Simple messaging'), findsOneWidget);
  });
}
