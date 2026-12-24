import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../src/ledger.dart';
import '../theme/tokens.dart';
import 'fitted_text.dart';

/// The days of a month as the graduations of a ruler, a notch a day. A
/// day that received rises over the line, a day that spent drops under
/// it, a day that did both does both: where in the month to look, before
/// a single row is read. The rows under it say the same in words, so a
/// screen reader passes over it.
class DayScale extends StatelessWidget {
  const DayScale({super.key, required this.days, required this.marks});

  final int days;
  final List<DayMark> marks;

  /// From one day to the next.
  static const double _step = 5;

  /// Every month has the room of the longest one, so the same day falls
  /// at the same place from one month to the next.
  static const Size size = Size(30 * _step + 2, 16);

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return CustomPaint(
      size: size,
      painter: _DaysPainter(
        days: days,
        marks: marks,
        notch: tokens.textMuted,
        received: tokens.confirmed,
        sent: tokens.text,
      ),
    );
  }
}

class _DaysPainter extends CustomPainter {
  const _DaysPainter({
    required this.days,
    required this.marks,
    required this.notch,
    required this.received,
    required this.sent,
  });

  final int days;
  final List<DayMark> marks;
  final Color notch;
  final Color received;
  final Color sent;

  @override
  void paint(Canvas canvas, Size size) {
    final line = size.height / 2;
    final paint = Paint();
    for (var day = 1; day <= days; day++) {
      // The eye counts from a few longer notches.
      final landmark = day == 1 || day % 10 == 0;
      final reach = landmark ? 4.0 : 2.0;
      paint.color = notch.withValues(alpha: landmark ? 0.6 : 0.4);
      canvas.drawRect(
        Rect.fromLTWH(
          (day - 1) * DayScale._step + 0.5,
          line - reach,
          1,
          2 * reach,
        ),
        paint,
      );
    }
    for (final mark in marks) {
      final x = (mark.day - 1) * DayScale._step;
      if (mark.received) {
        paint.color = received;
        canvas.drawRect(Rect.fromLTWH(x, 0, 2, line), paint);
      }
      if (mark.sent) {
        paint.color = sent;
        canvas.drawRect(Rect.fromLTWH(x, line, 2, line), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DaysPainter old) =>
      old.days != days ||
      old.notch != notch ||
      old.received != received ||
      old.sent != sent ||
      !listEquals(old.marks, marks);
}

/// A wait on a graduated ruler: what is behind in ink, what is left in
/// grey, and a needle where it stands. Neutrals only; the colour of the
/// state is the pill's to give. The caller says the figure.
class WaitRuler extends StatelessWidget {
  const WaitRuler({super.key, required this.progress});

  /// 0 to 1.
  final double progress;

  static const double height = 14;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return CustomPaint(
      size: const Size(double.infinity, height),
      painter: _WaitPainter(
        progress: progress.clamp(0.0, 1.0),
        done: tokens.text.withValues(alpha: 0.8),
        left: tokens.textMuted.withValues(alpha: 0.5),
        needle: tokens.text,
      ),
    );
  }
}

class _WaitPainter extends CustomPainter {
  const _WaitPainter({
    required this.progress,
    required this.done,
    required this.left,
    required this.needle,
  });

  final double progress;
  final Color done;
  final Color left;
  final Color needle;

  static const int _notches = 60;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    // The last notch and the needle stay inside the width.
    final run = size.width - 1;
    for (var i = 0; i <= _notches; i++) {
      final at = i / _notches;
      final tall = i % 10 == 0 ? 8.0 : 5.0;
      paint.color = at <= progress ? done : left;
      canvas.drawRect(
        Rect.fromLTWH(at * run, size.height - tall, 1, tall),
        paint,
      );
    }
    paint.color = needle;
    canvas.drawRect(
      Rect.fromLTWH(progress * (size.width - 2), 0, 2, size.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_WaitPainter old) =>
      old.progress != progress ||
      old.done != done ||
      old.left != left ||
      old.needle != needle;
}

/// What each wallet holds of them all, end to end along the edge of a
/// ruler, in the order of the rows under it, each over its name. The
/// widest part is in ink, whatever its place. The rows give the figures,
/// so a screen reader passes over it. With nothing to share, or nothing
/// that may be shown, the ruler is blank and keeps its room.
class ShareRuler extends StatelessWidget {
  const ShareRuler({super.key, required this.shares});

  /// In satoshis, in the order of the rows; empty for a blank ruler.
  final List<WalletShare> shares;

  static const double _ruler = 9;

  /// Under a part narrower than this, at the default text size, a name
  /// would be cut to a few letters that name nothing: the part goes
  /// without, and the order of the rows says whose it is.
  static const double _name = 40;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final style = tokens.label.copyWith(
      letterSpacing: 0,
      color: tokens.textMuted,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final spans = spansOf([for (final share in shares) share.sats]);
    final held = [
      for (final share in shares)
        if (share.sats > 0) share.name,
    ];
    return ExcludeSemantics(
      child: Column(
        children: [
          CustomPaint(
            size: const Size(double.infinity, _ruler),
            painter: _SharePainter(
              spans: spans,
              ink: tokens.text.withValues(alpha: 0.8),
              notch: tokens.textMuted,
            ),
          ),
          const SizedBox(height: GerfautSpacing.xs),
          SizedBox(
            height: lineHeight(style, scaler),
            child: LayoutBuilder(
              builder: (context, box) => Stack(
                children: [
                  for (final (index, span) in spans.indexed)
                    if (_roomFor(span, box.maxWidth) case final room
                        when room >=
                            min(
                              scaler.scale(_name),
                              textWidth(held[index], style, scaler),
                            ))
                      Positioned(
                        left: span.start * box.maxWidth,
                        width: room,
                        child: Text(
                          held[index],
                          style: style,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// What a name may take under its part, clear of the next one's.
  double _roomFor(ShareSpan span, double width) =>
      (span.end - span.start) * width - (span.end < 1 ? GerfautSpacing.sm : 0);
}

/// What a wallet holds, under the name its row wears.
typedef WalletShare = ({int sats, String name});

class _SharePainter extends CustomPainter {
  const _SharePainter({
    required this.spans,
    required this.ink,
    required this.notch,
  });

  final List<ShareSpan> spans;
  final Color ink;
  final Color notch;

  static const int _notches = 50;

  /// How deep the edge is, and the cut between two wallets.
  static const double _edge = 3;
  static const double _cut = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final run = size.width - 1;
    for (var i = 0; i <= _notches; i++) {
      final landmark = i % 5 == 0;
      paint.color = notch.withValues(alpha: landmark ? 0.6 : 0.4);
      canvas.drawRect(
        Rect.fromLTWH(
          i / _notches * run,
          _edge,
          1,
          landmark ? size.height - _edge : 3,
        ),
        paint,
      );
    }
    if (spans.isEmpty) {
      paint.color = notch.withValues(alpha: 0.4);
      canvas.drawRect(Rect.fromLTWH(0, _edge - 1, size.width, 1), paint);
      return;
    }
    var widest = 0;
    for (final (index, span) in spans.indexed) {
      final (:start, :end) = spans[widest];
      if (span.end - span.start > end - start) widest = index;
    }
    for (final (index, span) in spans.indexed) {
      final cut = index == spans.length - 1 ? 0 : _cut;
      // A sliver still shows, at the far end too.
      final start = min(span.start * size.width, run);
      final end = max(span.end * size.width - cut, start + 1);
      // One wallet in ink, the next in grey, like the scale of a map: two
      // that touch are told apart even where the cut is all there is.
      // Counted from the widest: a wallet that holds nearly everything
      // is the ink, and not the ground the notches stand on.
      paint.color = (index - widest).isEven
          ? ink
          : notch.withValues(alpha: 0.6);
      canvas.drawRect(Rect.fromLTRB(start, 0, end, _edge), paint);
    }
  }

  @override
  bool shouldRepaint(_SharePainter old) =>
      old.ink != ink || old.notch != notch || !listEquals(old.spans, spans);
}

/// The history on a ruler, end to end, its notches the days, the months
/// or the years of the calendar: what is chosen in full colour, what is
/// left out faded, and a needle at each bound that is set. The count
/// beside it says the same, so a screen reader passes over it.
class RangeScale extends StatelessWidget {
  const RangeScale({super.key, required this.spread, this.from, this.to});

  final HistorySpread spread;

  /// The bounds, in seconds; null when the range is open on that side.
  final int? from;
  final int? to;

  /// The needles stand a little clear of the marks.
  static const double height = 22;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return CustomPaint(
      size: const Size(double.infinity, height),
      painter: _RangePainter(
        spread: spread,
        calendar: calendarOf(spread.start, spread.end),
        from: from == null ? null : spread.shareOf(from!),
        to: to == null ? null : spread.shareOf(to!),
        notch: tokens.textMuted,
        received: tokens.confirmed,
        sent: tokens.text,
        bound: tokens.primary,
      ),
    );
  }
}

class _RangePainter extends CustomPainter {
  const _RangePainter({
    required this.spread,
    required this.calendar,
    required this.from,
    required this.to,
    required this.notch,
    required this.received,
    required this.sent,
    required this.bound,
  });

  final HistorySpread spread;
  final List<CalendarNotch> calendar;

  /// The bounds as shares of the way; null when open.
  final double? from;
  final double? to;
  final Color notch;
  final Color received;
  final Color sent;
  final Color bound;

  static const double _left = 0.25;

  @override
  void paint(Canvas canvas, Size size) {
    final line = size.height / 2;
    final paint = Paint();
    for (final CalendarNotch(:at, :name) in calendar) {
      final reach = name != null ? 4.0 : 2.0;
      final inside = at >= (from ?? 0) && at <= (to ?? 1);
      paint.color = notch.withValues(alpha: inside ? 0.6 : _left);
      canvas.drawRect(
        Rect.fromLTWH(at * (size.width - 1), line - reach, 1, 2 * reach),
        paint,
      );
    }
    void mark(double at, bool? kept, Color color, double top) {
      if (kept == null) return;
      paint.color = kept ? color : color.withValues(alpha: _left);
      canvas.drawRect(Rect.fromLTWH(at * (size.width - 2), top, 2, 8), paint);
    }

    for (final moved in spread.marks) {
      mark(moved.at, moved.received, received, line - 8);
      mark(moved.at, moved.sent, sent, line);
    }
    paint.color = bound;
    for (final at in [?from, ?to]) {
      canvas.drawRect(
        Rect.fromLTWH(at * (size.width - 1), 0, 1, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.spread != spread ||
      old.from != from ||
      old.to != to ||
      old.notch != notch ||
      old.received != received ||
      old.sent != sent ||
      old.bound != bound;
}
