// The confirmation asked before a broadcast: what it says again of the
// cautions, and that it holds on a small screen at a large text size.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/theme/tokens.dart';

import 'broadcast_test.dart'
    show blockOf, broadcastApp, preview, useTallSurface;
import 'fakes.dart';

const _open = TxWarning(
  kind: TxWarningKind.uncommittedOutputs,
  message: 'Input 0 is signed with SIGHASH_NONE.',
  severity: TxSeverity.alert,
);
const _said =
    'A signature in this transaction leaves some or all of its outputs open: '
    'whoever relays it can change where the money goes.';
const _listed = 'The cautions listed on the preview still apply.';

/// Opens the confirmation over a transaction with [warnings].
Future<Finder> _confirm(WidgetTester tester, List<TxWarning> warnings) async {
  final bridge = FakeBridge()
    ..onPreview = (_, _) => makePreview(warnings: warnings);
  await tester.pumpWidget(broadcastApp(bridge));
  await tester.pumpAndSettle();
  await preview(tester);
  await tester.tap(find.widgetWithText(FilledButton, 'Broadcast'));
  await tester.pumpAndSettle();
  return find.byType(AlertDialog);
}

void main() {
  // The app's own fonts: the square letters of the test font are twice
  // as wide, and would overflow where no phone does.
  setUpAll(() async {
    for (final (family, asset) in const [
      (
        GerfautFonts.ui,
        'assets/fonts/instrument-sans/InstrumentSans-Variable.ttf',
      ),
      (
        GerfautFonts.display,
        'assets/fonts/bricolage-grotesque/BricolageGrotesque-Variable.ttf',
      ),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  testWidgets('says again, in red, that outputs are left open', (tester) async {
    useTallSurface(tester);
    final dialog = await _confirm(tester, const [_open]);
    expect(
      find.descendant(of: dialog, matching: find.text(_said)),
      findsOneWidget,
    );
    expect(blockOf(tester, _said).color, GerfautTokens.light.alertSurface);
    expect(
      find.descendant(of: dialog, matching: find.text(_listed)),
      findsOneWidget,
    );
  });

  testWidgets('sends back to the list for another red caution', (tester) async {
    useTallSurface(tester);
    await _confirm(tester, const [
      TxWarning(
        kind: TxWarningKind.highFeeRate,
        message: 'The fee rate is far above what the chain asks.',
        severity: TxSeverity.alert,
      ),
    ]);
    expect(find.text(_said), findsNothing);
    expect(find.text(_listed), findsOneWidget);
  });

  testWidgets('adds nothing when nothing is at stake', (tester) async {
    useTallSurface(tester);
    final dialog = await _confirm(tester, const []);
    expect(dialog, findsOneWidget);
    expect(find.text(_said), findsNothing);
    expect(find.text(_listed), findsNothing);
  });

  testWidgets('scrolls on a small screen at twice the text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final dialog = await _confirm(tester, const [_open]);
    expect(tester.takeException(), isNull);

    // The last line is a scroll away, the buttons stay in reach.
    final last = find.descendant(of: dialog, matching: find.text(_listed));
    expect(last.hitTestable(), findsNothing);
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    for (final label in const ['Cancel', 'Broadcast']) {
      expect(
        find.descendant(of: dialog, matching: find.text(label)).hitTestable(),
        findsOneWidget,
      );
    }
  });
}
