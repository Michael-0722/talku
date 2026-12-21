import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talku/app.dart';

void main() {
  testWidgets('Talku full flow: Auth -> Messages Home -> Chat -> Call', (
    WidgetTester tester,
  ) async {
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

    // 4. Send a message
    await tester.enterText(find.byType(TextField), 'Hello Talku!');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Hello Talku!'), findsOneWidget);

    // 5. Open Audio Call -> End Call
    await tester.tap(find.byTooltip('Audio Call'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Connected · HD Audio'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.call_end_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Active now'), findsOneWidget);
  });
}
