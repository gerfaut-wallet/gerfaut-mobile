import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/src/format.dart';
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

  group('the local day of a transaction', () {
    TxSummary at(DateTime moment) => _tx(1000, moment);
    Map<int, LedgerMonth> read(
      List<TxSummary> sorted,
      int Function(int unixSeconds) offsetAt,
    ) => monthsOf(sorted, offsetAt: offsetAt);
    List<int> days(LedgerMonth month) => [
      for (final mark in month.marks) mark.day,
    ];
    const hour = 3600;

    test('is the one of the reader, on both sides of a month', () {
      final history = [
        at(DateTime.utc(2030, 4, 1, 3, 30)),
        at(DateTime.utc(2030, 3, 31, 23, 30)),
        at(DateTime.utc(2030, 3, 31, 12)),
        at(DateTime.utc(2030, 3, 1, 3, 30)),
      ];
      // Two hours ahead, the evening of the 31st is already April.
      final ahead = read(history, (_) => 2 * hour);
      expect(ahead.keys, [0, 2]);
      expect(ahead[0]!.label, 'April 2030');
      expect(days(ahead[0]!), [1]);
      expect(days(ahead[2]!), [1, 31]);
      // Four hours behind, the first night of a month is still the last.
      final behind = read(history, (_) => -4 * hour);
      expect(behind.keys, [0, 3]);
      expect(behind[0]!.label, 'March 2030');
      expect(days(behind[0]!), [31]);
      expect(behind[3]!.label, 'February 2030');
      expect(days(behind[3]!), [28]);
    });

    test('follows the clocks the day they change', () {
      // Summer time ends at 01:00 UTC on October 27, 2030: the offset goes
      // from two hours to one in the middle of a night.
      final change = DateTime.utc(2030, 10, 27, 1);
      int paris(int unixSeconds) =>
          unixSeconds < change.millisecondsSinceEpoch ~/ 1000 ? 2 * hour : hour;
      final months = read([
        at(DateTime.utc(2030, 11, 2)),
        // 23:30 on the 27th with the new offset, the 28th with the old one.
        at(DateTime.utc(2030, 10, 27, 22, 30)),
        // 00:30 on the 27th with the old offset, the 26th with the new one.
        at(DateTime.utc(2030, 10, 26, 22, 30)),
      ], paris);
      expect(days(months[1]!), [27]);
    });

    test('holds when the clocks change twice in one month', () {
      // As in the West Bank in August 2011, for Ramadan.
      int westBank(int unixSeconds) {
        final moment = DateTime.fromMillisecondsSinceEpoch(
          unixSeconds * 1000,
          isUtc: true,
        );
        final winter =
            moment.isAfter(DateTime.utc(2011, 7, 31, 21)) &&
            moment.isBefore(DateTime.utc(2011, 8, 29, 22));
        return winter ? 2 * hour : 3 * hour;
      }

      final months = read([
        at(DateTime.utc(2011, 8, 30, 21, 30)),
        at(DateTime.utc(2011, 8, 15, 21, 30)),
        at(DateTime.utc(2011, 7, 20, 21, 30)),
      ], westBank);
      expect(days(months[0]!), [15, 31]);
      expect(days(months[2]!), [21]);
    });

    test('is the one each row writes, in the zone of this machine', () {
      // Every seven hours for two years: each hour of each day, and every
      // change of the clocks.
      final history = [
        for (var i = 0; i < 2500; i++)
          at(DateTime.utc(2031).subtract(Duration(hours: 7 * i))),
      ];
      final months = monthsOf(history);
      final expected = <String, Set<int>>{};
      for (final tx in history) {
        final words = formatTimestamp(tx.status.timestamp!);
        final parts = RegExp(r'^(\w+) (\d+), (\d+)').firstMatch(words)!;
        (expected['${parts[1]} ${parts[3]}'] ??= {}).add(int.parse(parts[2]!));
      }
      expect({
        for (final month in months.values)
          month.label.replaceFirstMapped(
            RegExp(r'^(\w{3})\w*'),
            (name) => name[1]!,
          ): days(month)
              .toSet(),
      }, expected);
    });

    test('asks the zone by the week, not by the transaction', () {
      var asked = 0;
      final history = [
        for (var i = 0; i < 10000; i++)
          at(DateTime.utc(2030, 6, 20).subtract(Duration(minutes: 10 * i))),
      ];
      final months = read(history, (_) {
        asked++;
        return 2 * hour;
      });
      expect(months, hasLength(3));
      // 70 days.
      expect(asked, lessThan(15));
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
