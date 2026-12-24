// Display formatting. Mirrors gerfaut-core's rules: 8 decimals in BTC,
// never silently rounded; identifiers truncated in the middle only.

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:intl/intl.dart';

import 'models.dart';

const int satsPerBtc = 100000000;

/// No-break space for digit grouping: in the UI face the narrow
/// no-break space collapses and "1 000 000" reads as one blob.
const String groupSeparator = '\u00A0';

/// Masked replacement for any amount.
const String maskedValue = '•••••';

/// What stands where a figure goes while nobody has it yet: during the
/// first sync of a wallet, its balance.
const String unknownValue = '—';

/// The words that say a sync runs: on a freshness line, and for a
/// screen reader in place of [unknownValue] where nothing beside the
/// dash says why it is there.
const String syncingWords = 'Syncing…';

/// A txid as a screen reader says it: its first eight characters, which
/// tell one transaction from another by ear. All sixty-four, read one
/// by one, tell nothing.
String spokenTxid(String txid) =>
    'starting ${txid.length > 8 ? txid.substring(0, 8) : txid}';

/// What a screen reader says in place of [maskedValue]: left to itself
/// it reads the dots one by one, "bullet, bullet, bullet".
const String maskedSpoken = 'Hidden amount';

/// [shown] as a screen reader should hear it, the mask said in words;
/// null when there is no mask in it and the text reads as it is.
String? spokenIfMasked(String shown) => shown.contains(maskedValue)
    ? shown.replaceAll(maskedValue, maskedSpoken)
    : null;

final RegExp _figure = RegExp(
  r'(\bwithin \d+ s(?:econds)?\b|\bHTTP \d{3}\b|\bos error \d+\b)'
  r'|(^|[^\w.:-])\d+(?:\.\d+)?(?!\w|[.:-]\w)',
  multiLine: true,
);

/// What a node answers a transaction with, its figures hidden: a refusal
/// quotes the fee it was offered and the one it wants. The reason stays,
/// and so do the names that hold a digit, and the figures of a server
/// that never answered: a delay, an HTTP status, an error code. What
/// comes before the node's words is ours, and names the server.
String maskFigures(String refusal) {
  const said = 'refused the transaction: ';
  final found = refusal.indexOf(said);
  final at = found < 0 ? 0 : found + said.length;
  return refusal.substring(0, at) +
      refusal
          .substring(at)
          .replaceAllMapped(_figure, (m) => m[1] ?? '${m[2]}$maskedValue');
}

/// `123456` -> `"0.00123456"` — always 8 decimals.
String formatBtc(int sats) {
  final negative = sats < 0;
  final abs = sats.abs();
  final whole = abs ~/ satsPerBtc;
  final frac = (abs % satsPerBtc).toString().padLeft(8, '0');
  return '${negative ? '-' : ''}${groupThousands('$whole')}.$frac';
}

/// Signed variant with an explicit `+` for incoming amounts.
String formatBtcSigned(int sats) =>
    sats < 0 ? formatBtc(sats) : '+${formatBtc(sats)}';

/// `"1234567"` -> `"1 234 567"` (no-break spaces).
String groupThousands(String digits) {
  return digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => groupSeparator,
  );
}

String formatSats(int sats) {
  final sign = sats < 0 ? '-' : '';
  return '$sign${groupThousands('${sats.abs()}')} sats';
}

/// Middle truncation, ends preserved: `bc1qxy…k9fz`, cut by one
/// character, U+2026, the one `TextOverflow.ellipsis` draws. Counted in
/// characters as a reader sees them, not in UTF-16 units: a decoded
/// OP_RETURN text may hold an emoji, and a cut through the middle of one
/// would draw a replacement glyph.
String truncateMiddle(String value, {int head = 6, int tail = 4}) {
  final characters = value.characters;
  if (characters.length <= head + tail + 1) return value;
  return '${characters.take(head)}…${characters.takeLast(tail)}';
}

/// An index at the end of a label, after the last colon.
final RegExp _outpointIndex = RegExp(r'^\d+$');

/// The `:12` an outpoint ends with, empty for anything else — an
/// address carries no colon, and neither does `OP_RETURN`.
///
/// It is never cut, so whoever budgets room for a label sets it aside
/// before counting the characters it may drop.
String outpointSuffix(String value) {
  final colon = value.lastIndexOf(':');
  if (colon > 0 && _outpointIndex.hasMatch(value.substring(colon + 1))) {
    return value.substring(colon);
  }
  return '';
}

/// A branch label cut to size, with an outpoint's index kept whole:
/// `a1b2c3…8f90:12`.
///
/// Two inputs can carry the same address, never the same outpoint, so
/// the index is the half that names one. A fixed tail count keeps `:0`
/// by luck and loses the index the moment the vout runs to two digits:
/// it is swallowed into the txid's tail and the reader can no longer
/// tell where it starts. Split on the last colon, cut the txid, put the
/// whole index back. Anything without one is cut in the middle as usual.
String shortenBranchLabel(String value, {int head = 6, int tail = 4}) {
  final suffix = outpointSuffix(value);
  if (suffix.isEmpty) return truncateMiddle(value, head: head, tail: tail);
  final txid = value.substring(0, value.length - suffix.length);
  return '${truncateMiddle(txid, head: head, tail: tail)}$suffix';
}

/// Block heights and unix times share the locktime field: below this
/// value it names a block, at or above it a moment (BIP-65).
const int locktimeThreshold = 500000000;

/// True when a locktime names a moment rather than a block.
bool locktimeIsTime(int locktime) => locktime >= locktimeThreshold;

/// A locktime in the terms it was written in. Printed raw, a
/// time-based one reads as an absurd block height — the two surfaces
/// that show it must not each decode it their own way, or one of them
/// will not decode it at all.
String formatLocktime(int locktime) {
  if (locktime <= 0) return 'none';
  if (locktimeIsTime(locktime)) return formatTimestamp(locktime);
  return 'block ${groupThousands('$locktime')}';
}

/// What a locktime promises, which is not the same thing on either
/// side of the threshold: a block below it, a clock above it.
String locktimeHint(int locktime) => locktimeIsTime(locktime)
    ? 'Earliest time this transaction could be mined'
    : 'Earliest block this transaction could be mined in';

/// A certificate fingerprint in rows two eyes can compare: eight byte
/// pairs a line, the colons the core stores kept, so what is on screen
/// is what `openssl x509 -noout -fingerprint -sha256` prints.
String groupFingerprint(String fingerprint) {
  final pairs = fingerprint.split(':');
  final lines = <String>[];
  for (var i = 0; i < pairs.length; i += 8) {
    final end = i + 8 < pairs.length ? i + 8 : pairs.length;
    lines.add(pairs.sublist(i, end).join(':'));
  }
  return lines.join('\n');
}

/// Relative freshness for sync stamps: "just now", "2 min ago", ...
String relativeTime(int unixSeconds, {DateTime? now}) {
  final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
  var seconds = nowMs ~/ 1000 - unixSeconds;
  if (seconds < 0) seconds = 0;
  if (seconds < 45) return 'just now';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '${minutes < 1 ? 1 : minutes} min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return '$hours h ago';
  final days = hours ~/ 24;
  return '$days d ago';
}

/// The short names of the months, January first.
const List<String> months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Block timestamp -> local date/time, unambiguous and compact.
String formatTimestamp(int unixSeconds) {
  final local = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000)
      .toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${months[local.month - 1]} $day, ${local.year}, $hour:$minute';
}

const List<String> _fullMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The calendar month a moment falls in, local time: an ordinal that
/// compares, the words a list is parted by, `March 2030`, the day of the
/// moment in it and how many days it has.
({int ordinal, String label, int day, int days}) monthOf(int unixSeconds) {
  final local = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000)
      .toLocal();
  return (
    ordinal: local.year * 12 + local.month - 1,
    label: '${_fullMonths[local.month - 1]} ${local.year}',
    day: local.day,
    // The day before the first of the next month.
    days: DateTime(local.year, local.month + 1, 0).day,
  );
}

/// A day alone, in the language and order of [formatTimestamp]:
/// `Mar 17, 2030`. For a deadline the hour would only pretend to a
/// precision an estimate does not have.
String formatDate(int unixSeconds) {
  final local = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000)
      .toLocal();
  final day = local.day.toString().padLeft(2, '0');
  return '${months[local.month - 1]} $day, ${local.year}';
}

/// [formatDate], the day it was in UTC: for a date read beside those of
/// an exported file.
String formatUtcDate(int unixSeconds) {
  final utc = DateTime.fromMillisecondsSinceEpoch(
    unixSeconds * 1000,
    isUtc: true,
  );
  final day = utc.day.toString().padLeft(2, '0');
  return '${months[utc.month - 1]} $day, ${utc.year}';
}

/// A day without its year, in the order of [formatDate]: `Oct 03`. For
/// a day close enough to the reader's that the year goes without
/// saying.
String formatDayMonth(int unixSeconds) {
  final local = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000)
      .toLocal();
  final day = local.day.toString().padLeft(2, '0');
  return '${months[local.month - 1]} $day';
}

/// A clock time in the reader's zone, 24-hour, no date: `12:40`. For a
/// figure whose freshness matters more than its day.
String formatClock(int unixSeconds) {
  final local = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000)
      .toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// A byte count the way a file manager states it: whole bytes under a
/// kilobyte, then one decimal in binary units. `1229` -> `"1.2 KB"`.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  return '${(kb / 1024).toStringAsFixed(1)} MB';
}

/// A block count with its unit: `1 432 blocks`, `1 block`.
String formatBlocks(int blocks) =>
    '${groupThousands('$blocks')} ${blocks == 1 ? 'block' : 'blocks'}';

const int _minute = 60;
const int _hour = 60 * _minute;
const int _day = 24 * _hour;
const int _month = 30 * _day;
const int _year = 365 * _day;

/// A duration as an estimate, said as one: `about 10 days`, `about 3
/// hours`, `about 1 year 2 months`. With [hedge] off the figure comes
/// bare — `10 days` — for a line that already carries a "≈": hedged
/// twice, an estimate reads as a doubt.
///
/// Two units while the leading count is one or two — "about 1 day 12
/// hours" is where rounding to a day would be a third off — and one
/// rounded unit from three on, where the smaller unit is noise. Years
/// carry months, days carry hours, hours carry minutes; the minute is
/// the floor, and under it there is nothing worth a figure.
///
/// A 365-day year leaves room for a twelfth 30-day month, which is
/// carried rather than said: "1 year 12 months" is two years.
String formatDuration(int seconds, {bool hedge = true}) {
  if (seconds < _minute) return 'under a minute';
  final about = hedge ? 'about ' : '';
  String unit(int count, String name) => '$count $name${count == 1 ? '' : 's'}';
  String twoOrOne(int big, String bigName, int small, String smallName) {
    var lead = seconds ~/ big;
    var rest = (seconds - lead * big) ~/ small;
    if (rest >= big ~/ small) {
      lead += 1;
      rest = 0;
    }
    if (lead >= 3) return '$about${unit((seconds / big).round(), bigName)}';
    final head = unit(lead, bigName);
    return rest == 0 ? '$about$head' : '$about$head ${unit(rest, smallName)}';
  }

  if (seconds >= _year) return twoOrOne(_year, 'year', _month, 'month');
  if (seconds >= _day) return twoOrOne(_day, 'day', _hour, 'hour');
  if (seconds >= _hour) return twoOrOne(_hour, 'hour', _minute, 'minute');
  return '$about${unit(seconds ~/ _minute, 'minute')}';
}

/// A wait in the words of the core's notifications, days and hours
/// rounded: `about 12 days`, `about 5 hours`, `under a minute`. For the
/// timelock alerts alone, which say on screen the number their
/// notification says.
String roundedWait(int seconds) {
  String about(int count, String name) =>
      'about $count $name${count == 1 ? '' : 's'}';
  int rounded(int unit) => (seconds + unit ~/ 2) ~/ unit;
  if (seconds < _minute) return 'under a minute';
  if (seconds < _hour) return about(seconds ~/ _minute, 'minute');
  if (seconds < _day && rounded(_hour) < 24) {
    return about(rounded(_hour), 'hour');
  }
  final days = rounded(_day);
  return about(days < 1 ? 1 : days, 'day');
}

/// File-name slug of a wallet name: lowercase, runs of anything but
/// letters and digits collapsed to one dash. `"Cold storage"` ->
/// `"cold-storage"`; an empty result falls back to `"wallet"`.
String slugify(String name) {
  final slug = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isEmpty ? 'wallet' : slug;
}

/// Display unit for amounts.
enum AmountUnit {
  btc('btc', 'BTC'),
  sats('sats', 'sats');

  const AmountUnit(this.id, this.label);

  final String id;
  final String label;

  static AmountUnit? fromId(String? id) {
    for (final unit in AmountUnit.values) {
      if (unit.id == id) return unit;
    }
    return null;
  }
}

/// Primary amount in the chosen display unit.
String formatAmount(int sats, AmountUnit unit) {
  return unit == AmountUnit.btc ? '${formatBtc(sats)} BTC' : formatSats(sats);
}

/// Signed primary amount in the chosen display unit.
String formatAmountSigned(int sats, AmountUnit unit) {
  if (unit == AmountUnit.btc) return '${formatBtcSigned(sats)} BTC';
  return sats < 0 ? formatSats(sats) : '+${formatSats(sats)}';
}

/// One formatter pair per currency: building a [NumberFormat] parses a
/// pattern, and every amount on screen asks for one.
final Map<FiatCurrency, ({NumberFormat natural, NumberFormat precise})>
_fiatFormatters = {};

/// Formatter for a currency, in its own convention or in the finer one
/// small values need.
NumberFormat _fiatFormatter(FiatCurrency currency, {required bool precise}) {
  final pair = _fiatFormatters.putIfAbsent(currency, () {
    // No decimalDigits: the currency's own convention applies, two for
    // the euro, none for the yen.
    final natural = NumberFormat.simpleCurrency(name: currency.code);
    return (
      natural: natural,
      precise: (natural.decimalDigits ?? 2) >= 4
          ? natural
          : NumberFormat.simpleCurrency(name: currency.code, decimalDigits: 4),
    );
  });
  return precise ? pair.precise : pair.natural;
}

/// [value] in [formatter], its thousands grouped like every other
/// number on screen: the formatter's commas would put "€74,074.07"
/// beside "1 297 812 sats".
String _grouped(NumberFormat formatter, double value) => formatter
    .format(value)
    .replaceAll(formatter.symbols.GROUP_SEP, groupSeparator);

/// Fiat value of an amount at a given BTC rate, with the currency's
/// symbol and its own number of decimals — never two forced on a
/// currency that has none. Small values keep four decimals so they
/// never round to zero; zero itself has nothing to keep, and takes the
/// currency's own decimals: `€0.00`, `¥0`.
String formatFiat(int sats, double rate, FiatCurrency currency) {
  final value = sats / satsPerBtc * rate;
  final small = value != 0 && value.abs() < 1;
  return _grouped(_fiatFormatter(currency, precise: small), value);
}

final Map<FiatCurrency, NumberFormat> _wholeFiatFormatters = {};

/// The price of one bitcoin in a currency: whole units from a hundred
/// up — the cents of a five-figure price are noise, and every surface
/// that quotes the price drops them the same way — and the currency's
/// own decimals under that, so a currency priced in fractions still
/// reads. `66741.37` -> `"€66 741"`, `42.5` -> `"€42.50"`.
String formatFiatPrice(double rate, FiatCurrency currency) {
  if (rate.abs() < 100) return formatFiat(satsPerBtc, rate, currency);
  final formatter = _wholeFiatFormatters.putIfAbsent(
    currency,
    () => NumberFormat.simpleCurrency(name: currency.code, decimalDigits: 0),
  );
  return _grouped(formatter, rate);
}

/// What a wallet's Live badge leaves out: how many of its addresses
/// wait for the next sync.
String waitingWords(WalletCoverage coverage) {
  final left = coverage.leftOutScripts;
  if (left == 0) return 'Every address is followed live.';
  final count = groupThousands('$left');
  return left == 1
      ? '1 address waits for the next sync.'
      : '$count addresses wait for the next sync.';
}
