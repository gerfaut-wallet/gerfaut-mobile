import 'format.dart';
import 'models.dart';

/// What a day of the history did: received, spent, or both.
class DayMark {
  const DayMark(this.day, {this.received = false, this.sent = false});

  final int day;
  final bool received;
  final bool sent;

  @override
  bool operator ==(Object other) =>
      other is DayMark &&
      other.day == day &&
      other.received == received &&
      other.sent == sent;

  @override
  int get hashCode => Object.hash(day, received, sent);
}

/// A month of the history: its words, how many days it has, and the
/// days a transaction was mined, first to last.
class LedgerMonth {
  const LedgerMonth({
    required this.label,
    required this.days,
    required this.marks,
  });

  final String label;
  final int days;
  final List<DayMark> marks;
}

/// The months a history is parted by, each by the place of its first
/// row in [sorted]. Empty when it all falls in one month: a single band
/// would only repeat what its rows say on their own. What waits for a
/// block has no month and stands above the first.
///
/// The core orders by block, and a block's date can step back an hour
/// or two, so a month only ever gives way to an earlier one.
Map<int, LedgerMonth> monthsOf(List<TxSummary> sorted) {
  final labels = <int, ({String label, int days})>{};
  final marks = <int, Map<int, DayMark>>{};
  final starts = <int, int>{};
  int? current;
  for (final (index, tx) in sorted.indexed) {
    final timestamp = tx.status.confirmed ? tx.status.timestamp : null;
    if (timestamp == null) continue;
    final of = monthOf(timestamp);
    labels[of.ordinal] = (label: of.label, days: of.days);
    final days = marks.putIfAbsent(of.ordinal, () => {});
    final known = days[of.day];
    days[of.day] = DayMark(
      of.day,
      received: (known?.received ?? false) || tx.netSats >= 0,
      sent: (known?.sent ?? false) || tx.netSats < 0,
    );
    if (current != null && of.ordinal >= current) continue;
    current = of.ordinal;
    starts[index] = of.ordinal;
  }
  if (starts.length < 2) return const {};
  return {
    for (final MapEntry(key: index, value: ordinal) in starts.entries)
      index: LedgerMonth(
        label: labels[ordinal]!.label,
        days: labels[ordinal]!.days,
        marks: marks[ordinal]!.values.toList()
          ..sort((a, b) => a.day.compareTo(b.day)),
      ),
  };
}

/// What moved at one place of a [HistorySpread]: for each way, whether
/// it is kept by the choices of the moment, null when nothing went that
/// way.
class SpreadMark {
  const SpreadMark(this.at, {this.received, this.sent});

  /// Its share of the way from the first transaction to the last.
  final double at;
  final bool? received;
  final bool? sent;

  @override
  bool operator ==(Object other) =>
      other is SpreadMark &&
      other.at == at &&
      other.received == received &&
      other.sent == sent;

  @override
  int get hashCode => Object.hash(at, received, sent);
}

/// The dated part of a history on one line: where it starts, where it
/// ends, in seconds, and what moved in between.
class HistorySpread {
  const HistorySpread({
    required this.start,
    required this.end,
    required this.marks,
  });

  final int start;
  final int end;
  final List<SpreadMark> marks;

  /// Where a moment falls on the line, held to its ends.
  double shareOf(int seconds) =>
      ((seconds - start) / (end - start)).clamp(0.0, 1.0);
}

/// Where a share of a whole starts and ends, from 0 to 1.
typedef ShareSpan = ({double start, double end});

/// [shares] end to end, in their order. A share of nothing takes no room
/// and is left out; nothing at all when there is nothing to share.
List<ShareSpan> spansOf(List<int> shares) {
  final whole = shares.fold(0, (sum, share) => sum + share);
  if (whole <= 0) return const [];
  final spans = <ShareSpan>[];
  var before = 0;
  for (final share in shares) {
    if (share <= 0) continue;
    spans.add((start: before / whole, end: (before + share) / whole));
    before += share;
  }
  return spans;
}

/// A graduation of the calendar, at its share of the way: a day, a month,
/// a year begins there. The longer ones carry a name.
class CalendarNotch {
  const CalendarNotch(this.at, [this.name]);

  final double at;
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is CalendarNotch && other.at == at && other.name == name;

  @override
  int get hashCode => Object.hash(at, name);
}

/// The latest coin first, and those of one block by their outpoint: an
/// order that owes nothing to what they are worth.
int latestCoinFirst(UtxoInfo a, UtxoInfo b) {
  final age = a.confirmations.compareTo(b.confirmations);
  if (age != 0) return age;
  final tx = a.txid.compareTo(b.txid);
  return tx != 0 ? tx : a.vout.compareTo(b.vout);
}

/// The calendar from [start] to [end], in seconds: the days of a couple
/// of months, then a notch every fifth day, then the months, then the
/// quarters, so that no notch touches the next on a phone. The longer
/// ones open a month while it is read in days, a year past that. In UTC,
/// as the export counts its days.
List<CalendarNotch> calendarOf(int start, int end) {
  const day = 86400;
  final span = end - start;
  final inDays = span <= 400 * day;
  final step = span <= 70 * day ? 1 : 5;
  final everyMonths = span <= 2400 * day ? 1 : 3;
  final first = DateTime.fromMillisecondsSinceEpoch(start * 1000, isUtc: true);
  final notches = <CalendarNotch>[];
  void add(DateTime moment, String? name) {
    final at = moment.millisecondsSinceEpoch ~/ 1000;
    if (at >= start && at <= end) {
      notches.add(CalendarNotch((at - start) / span, name));
    }
  }

  for (var month = first.month; ; month++) {
    final opens = DateTime.utc(first.year, month);
    if (opens.millisecondsSinceEpoch ~/ 1000 > end) return notches;
    if (inDays) {
      final days = DateTime.utc(opens.year, opens.month + 1, 0).day;
      // The last notch of a month leaves the next one its own room.
      for (var of = 1; of <= (step == 1 ? days : 26); of += step) {
        add(
          DateTime.utc(opens.year, opens.month, of),
          of == 1 ? months[opens.month - 1] : null,
        );
      }
    } else if ((opens.month - 1) % everyMonths == 0) {
      add(opens, opens.month == 1 ? '${opens.year}' : null);
    }
  }
}

/// How finely the line is cut: two transactions closer than this share a
/// mark, which is kept as soon as one of them is.
const int _spreadSteps = 240;

/// The history spread over its own length, null when it has none: no
/// date yet, or a single moment.
HistorySpread? spreadOf(
  Iterable<TxSummary> txs,
  bool Function(TxSummary tx) isKept,
) {
  final dated = [
    for (final tx in txs)
      if (tx.status.confirmed && tx.status.timestamp != null)
        (tx: tx, at: tx.status.timestamp!),
  ];
  if (dated.isEmpty) return null;
  final start = dated.map((one) => one.at).reduce((a, b) => a < b ? a : b);
  final end = dated.map((one) => one.at).reduce((a, b) => a > b ? a : b);
  if (start == end) return null;
  final marks = <int, SpreadMark>{};
  for (final (:tx, :at) in dated) {
    final step = ((at - start) / (end - start) * _spreadSteps).round();
    final known = marks[step];
    final received = tx.netSats >= 0;
    final kept =
        isKept(tx) || ((received ? known?.received : known?.sent) ?? false);
    marks[step] = SpreadMark(
      step / _spreadSteps,
      received: received ? kept : known?.received,
      sent: received ? known?.sent : kept,
    );
  }
  return HistorySpread(
    start: start,
    end: end,
    marks: marks.values.toList()..sort((a, b) => a.at.compareTo(b.at)),
  );
}
