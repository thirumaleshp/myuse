import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/ui/sign_in_screen.dart';

Widget _app({Future<void> Function(String, String)? onSignIn}) => MaterialApp(
  home: SignInScreen(
    onSignIn: onSignIn ?? (_, _) async {},
    onSignUp: (_, _) async {},
  ),
);

FilledButton _signIn(WidgetTester t) =>
    t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'));

void main() {
  testWidgets('empty fields disable sign in', (t) async {
    await t.pumpWidget(_app());
    expect(_signIn(t).onPressed, isNull);

    await t.enterText(find.widgetWithText(TextField, 'Email'), 'a@b.c');
    await t.pump();
    expect(_signIn(t).onPressed, isNull);

    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.pump();
    expect(_signIn(t).onPressed, isNotNull);
  });

  testWidgets('shows error message in a SnackBar when sign in throws', (
    t,
  ) async {
    await t.pumpWidget(_app(onSignIn: (_, _) async => throw 'bad creds'));
    await t.enterText(find.widgetWithText(TextField, 'Email'), 'a@b.c');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.pump();
    await t.tap(find.text('Sign in'));
    await t.pump();
    expect(find.widgetWithText(SnackBar, 'bad creds'), findsOneWidget);
  });
}
