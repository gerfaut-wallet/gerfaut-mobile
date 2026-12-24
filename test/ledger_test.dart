import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/src/ledger.dart';
import 'package:gerfaut/src/models.dart';

TxSummary _tx(int netSats, DateTime? minedAt) => TxSummary(
  txid: '${netSats.abs()}'.padLeft(64, 'a'),
  netSats: netSats,
  feeSats: 141,
  status: minedAt == null
      ? TxStatus.pending()
      : TxStatus.confirmed(
          height: 100,
          timestamp: minedAt.millisecondsSinceEpoch ~/ 1000,
        ),
  confirmations: minedAt == null ? 0 : 10,
);

void main() {
  test('each month opens on its first row, with the days that moved', () {
    final months = monthsOf([
      _tx(5000, null),
      _tx(1000, DateTime(2030, 3, 17, 12)),
      _tx(-400, DateTime(2030, 3, 17, 9)),
      _tx(-300, DateTime(2030, 3, 2)),
      _tx(9000, DateTime(2030, 2, 28)),
    ]);

    // What waits has no month: it stands above the first.
    expect(months.keys, [1, 4]);
    expect(months[1]!.label, 'March 2030');
    expect(months[1]!.days, 31);
    expect(months[1]!.marks, const [
      DayMark(2, sent: true),
      DayMark(17, received: true, sent: true),
    ]);
    expect(months[4]!.label, 'February 2030');
    expect(months[4]!.days, 28);
    expect(months[4]!.marks, const [DayMark(28, received: true)]);
  });

  test('a history that holds in one month has no landmark', () {
    expect(
      monthsOf([
        _tx(1000, DateTime(2030, 3, 17)),
        _tx(2000, DateTime(2030, 3, 2)),
      ]),
      isEmpty,
    );
  });

  group('shares end to end', () {
    test('follow one another in their order, over the whole', () {
      expect(spansOf([10, 30, 60]), [
        (start: 0.0, end: 0.1),
        (start: 0.1, end: 0.4),
        (start: 0.4, end: 1.0),
      ]);
    });

    test('leave out a share of nothing', () {
      expect(spansOf([0, 25, 0, 75]), [
        (start: 0.0, end: 0.25),
        (start: 0.25, end: 1.0),
      ]);
    });

    test('are none when there is nothing to share', () {
      expect(spansOf([]), isEmpty);
      expect(spansOf([0, 0]), isEmpty);
    });
  });

  group('the calendar under a history', () {
    List<CalendarNotch> between(DateTime start, DateTime end) => calendarOf(
      start.millisecondsSinceEpoch ~/ 1000,
      end.millisecondsSinceEpoch ~/ 1000,
    );
    List<String> names(List<CalendarNotch> notches) => [
      for (final notch in notches) ?notch.name,
    ];

    test('counts a few weeks in days, and names the months that open', () {
      final notches = between(
        DateTime.utc(2030, 1, 30),
        DateTime.utc(2030, 3, 2),
      );
      expect(notches, hasLength(2 + 28 + 2));
      expect(names(notches), ['Feb', 'Mar']);
      expect(notches.first.at, 0);
      expect(notches.last.at, 1);
    });

    test('takes every fifth day over a few months', () {
      final notches = between(DateTime.utc(2030), DateTime.utc(2030, 7));
      expect(notches, hasLength(6 * 6 + 1));
      expect(names(notches), ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul']);
    });

    test('counts the years by the month, then by the quarter', () {
      final months = between(DateTime.utc(2029, 12), DateTime.utc(2032));
      expect(months, hasLength(26));
      expect(names(months), ['2030', '2031', '2032']);
      final quarters = between(DateTime.utc(2020), DateTime.utc(2032));
      expect(quarters, hasLength(12 * 4 + 1));
      expect(names(quarters).first, '2020');
    });
  });

  group('a history spread over its own length', () {
    final first = _tx(5000, DateTime(2030, 1, 1));
    final middle = _tx(-400, DateTime(2030, 1, 11));
    final last = _tx(1000, DateTime(2030, 1, 21));

    test('places each transaction on the way from the first to the last', () {
      final spread = spreadOf([
        last,
        middle,
        first,
        _tx(9, null),
      ], (tx) => tx != middle)!;
      expect(spread.start, first.status.timestamp);
      expect(spread.end, last.status.timestamp);
      expect(spread.marks, const [
        SpreadMark(0, received: true),
        SpreadMark(0.5, sent: false),
        SpreadMark(1, received: true),
      ]);
    });

    test('keeps a mark two transactions share as soon as one is kept', () {
      final twin = _tx(700, DateTime(2030, 1, 21));
      final spread = spreadOf([twin, last, first], (tx) => tx == last)!;
      expect(spread.marks.last, const SpreadMark(1, received: true));
    });

    test('is nothing without a length: no date, or a single moment', () {
      expect(spreadOf([_tx(9, null)], (_) => true), isNull);
      expect(spreadOf([first], (_) => true), isNull);
    });
  });
}
