import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/theme/tokens.dart';
import 'package:gerfaut/widgets/fitted_text.dart';
import 'package:gerfaut/widgets/page_edges.dart';

Widget _framed(Widget child) => MaterialApp(
  theme: ThemeData(extensions: [GerfautTokens.light]),
  home: Scaffold(body: child),
);

void main() {
  group('an action held at the foot of a page', () {
    Color rule(WidgetTester tester) {
      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(of: find.text('Act'), matching: find.byType(DecoratedBox))
            .first,
      );
      return ((box.decoration as BoxDecoration).border! as Border).top.color;
    }

    Widget page(int rows) => _framed(
      PinnedFoot(
        page: ListView(
          children: [
            for (var i = 0; i < rows; i++)
              SizedBox(height: 100, child: Text('row $i')),
          ],
        ),
        foot: const SizedBox(height: 60, child: Text('Act')),
      ),
    );

    testWidgets('has a rule over it while the page goes on beneath', (
      tester,
    ) async {
      await tester.pumpWidget(page(20));
      await tester.pumpAndSettle();
      expect(rule(tester), GerfautTokens.light.border);

      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(rule(tester), GerfautTokens.light.background);
    });

    testWidgets('has none when the whole page shows', (tester) async {
      await tester.pumpWidget(page(2));
      await tester.pumpAndSettle();
      expect(rule(tester), GerfautTokens.light.background);
    });
  });

  testWidgets('a scrolling page keeps its last line clear of the system bar', (
    tester,
  ) async {
    late EdgeInsets insets;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(bottom: 24)),
        child: Builder(
          builder: (context) {
            insets = pageInsets(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(insets, const EdgeInsets.fromLTRB(16, 16, 16, 40));
  });

  group('two facts a dot joins', () {
    const style = TextStyle(fontSize: 10, color: Color(0xFF123456));

    /// Whether the dot shows, in a room that wide. The test font draws
    /// every character as wide as it is tall.
    Future<bool> dotShows(
      WidgetTester tester,
      String words,
      double room,
    ) async {
      await tester.pumpWidget(
        _framed(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: room,
              child: JoinedText(words, style: style),
            ),
          ),
        ),
      );
      // The words are whole either way.
      final text = tester.widget<Text>(find.text(words));
      var shows = true;
      text.textSpan!.visitChildren((span) {
        if (span is TextSpan && span.style?.color == Colors.transparent) {
          expect(span.text, ' · ');
          shows = false;
        }
        return true;
      });
      return shows;
    }

    testWidgets('keep it on one line', (tester) async {
      expect(await dotShows(tester, 'Synced now · server', 400), isTrue);
    });

    testWidgets('lose it where the line breaks between them', (tester) async {
      expect(await dotShows(tester, 'Synced now · server', 135), isFalse);
    });

    testWidgets('keep it where the line breaks elsewhere', (tester) async {
      // "Next unused", then "address · index 9" on a line of its own.
      expect(
        await dotShows(tester, 'Next unused address · index 9', 185),
        isTrue,
      );
    });
  });
}
