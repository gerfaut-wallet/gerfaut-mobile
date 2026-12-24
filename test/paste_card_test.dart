import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/app.dart';
import 'package:gerfaut/theme/tokens.dart';
import 'package:gerfaut/widgets/paste_card.dart';

void main() {
  testWidgets('one tap brings the keyboard, and the card keeps it', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: themeFrom(GerfautTokens.light, Brightness.light),
        home: Scaffold(
          body: PasteCard(
            label: 'Transaction',
            controller: controller,
            example: '0200…',
            onChanged: (_) {},
            filesHint: 'Opens a file.',
            onImport: () {},
            onScan: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    // The ring the focus draws must not put the field together again: a
    // new field is focused and deaf until it is tapped a second time.
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('0200');
    await tester.pump();
    expect(controller.text, '0200');

    // Leaving the field and coming back is the same story.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
  });
}
