import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../src/format.dart';

/// Width one line of [text] takes in the style it will be drawn in, at
/// the reader's text scale.
double textWidth(String text, TextStyle style, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Height one line takes in [style], at the reader's text scale.
double lineHeight(TextStyle style, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: '0', style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// Whether the reader asked for a text so large that what stands side by
/// side has to go one under the other: beside each other, both would
/// break or shrink back to the size they were told to leave.
bool largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.3;

/// Whether one line of [text] fits [room], a pixel to spare: a
/// measurement that lands a hair under the paint costs the last glyph,
/// and half a character of an address is worse than one fewer.
bool fitsLine(String text, double room, TextStyle style, TextScaler scaler) =>
    textWidth(text, style, scaler) <= room - 1;

/// Two facts a dot joins. On one line the dot parts them; where the
/// second starts a line of its own, the break does, and the dot would hang
/// at the end of the first: it goes out of sight and keeps its room, so the
/// words stay the same for whoever hears them.
class JoinedText extends StatelessWidget {
  const JoinedText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;

  static const String _dot = ' · ';

  @override
  Widget build(BuildContext context) {
    final at = text.indexOf(_dot);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, room) {
        final broken = at >= 0 && _breaksAt(at, room.maxWidth, scaler);
        return Text.rich(
          broken
              ? TextSpan(
                  children: [
                    TextSpan(text: text.substring(0, at)),
                    const TextSpan(
                      text: _dot,
                      style: TextStyle(color: Colors.transparent),
                    ),
                    TextSpan(text: text.substring(at + _dot.length)),
                  ],
                )
              : TextSpan(text: text),
          style: style,
          maxLines: maxLines,
          overflow: overflow,
        );
      },
    );
  }

  /// Whether what follows the dot starts a new line in [room].
  bool _breaksAt(int at, double room, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: room);
    double lineOf(int offset) =>
        painter.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
    final broken = lineOf(at + _dot.length) > lineOf(at + 1);
    painter.dispose();
    return broken;
  }
}

/// An address set in groups of four, to be compared with a signing
/// device a group at a time: every line breaks between two groups, and
/// the lines come out as even as they can. The gaps are spacing, not
/// characters, so what is selected, copied or read aloud is the address
/// as it is.
class GroupedAddress extends StatelessWidget {
  const GroupedAddress(
    this.address, {
    super.key,
    required this.style,
    this.selectable = true,
    this.centered = false,
  });

  final String address;

  /// A monospaced one.
  final TextStyle style;
  final bool selectable;

  /// In the middle of its room, rather than at its start.
  final bool centered;

  static const int _group = 4;

  @override
  Widget build(BuildContext context) {
    final glyph =
        textWidth('0' * _group, style, MediaQuery.textScalerOf(context)) /
        _group;
    final gap = glyph * 0.7;
    final spaced = TextStyle(letterSpacing: gap);
    final text = TextSpan(
      children: [
        for (var i = 0; i < address.length; i += _group) ...[
          TextSpan(
            text: address.substring(i, min(i + _group - 1, address.length)),
          ),
          if (i + _group <= address.length)
            TextSpan(text: address[i + _group - 1], style: spaced),
        ],
      ],
    );
    return _GroupLines(
      groups: (address.length / _group).ceil(),
      group: _group * glyph + gap,
      gap: gap,
      // Half a glyph past the last one of a line: wide enough for the few
      // pixels a selectable text keeps for its caret, too narrow for one
      // more character, whichever way the measure rounds.
      margin: glyph / 2,
      centered: centered,
      child: selectable
          ? SelectableText.rich(text, style: style)
          : Text.rich(text, style: style),
    );
  }
}

/// Lays its child, a text of [groups] equal groups, as wide as a whole
/// number of them, the same number on every line but the last. A render
/// box rather than a `LayoutBuilder`, which has no height to give a
/// parent that asks for it before the layout.
class _GroupLines extends SingleChildRenderObjectWidget {
  const _GroupLines({
    required this.groups,
    required this.group,
    required this.gap,
    required this.margin,
    required this.centered,
    required super.child,
  });

  final int groups;

  /// Four characters and the gap after them.
  final double group;
  final double gap;
  final double margin;
  final bool centered;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGroupLines(groups, group, gap, margin, centered);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGroupLines renderObject,
  ) {
    renderObject.update(groups, group, gap, margin, centered);
  }
}

class _RenderGroupLines extends RenderShiftedBox {
  _RenderGroupLines(
    this._groups,
    this._group,
    this._gap,
    this._margin,
    this._centered,
  ) : super(null);

  int _groups;
  double _group;
  double _gap;
  double _margin;
  bool _centered;

  void update(
    int groups,
    double group,
    double gap,
    double margin,
    bool centered,
  ) {
    if (groups == _groups &&
        group == _group &&
        gap == _gap &&
        margin == _margin &&
        centered == _centered) {
      return;
    }
    _groups = groups;
    _group = group;
    _gap = gap;
    _margin = margin;
    _centered = centered;
    markNeedsLayout();
  }

  double _widthIn(double room) {
    // Not even one group: it breaks where it must.
    if (_groups == 0 || room < _group + _margin) return room;
    if (!room.isFinite) return _groups * _group + _margin;
    // The gap that ends a line shows nothing: it may go past the room.
    final perLine = ((room - _margin + _gap) / _group).floor();
    final lines = (_groups / perLine).ceil();
    return (_groups / lines).ceil() * _group + _margin;
  }

  @override
  double computeMinIntrinsicWidth(double height) => _group + _margin;

  @override
  double computeMaxIntrinsicWidth(double height) => _groups * _group + _margin;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(_widthIn(width)) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(_widthIn(width)) ?? 0;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = _widthIn(constraints.maxWidth);
    final inner = child?.getDryLayout(BoxConstraints(maxWidth: width));
    return constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : width,
        inner?.height ?? 0,
      ),
    );
  }

  @override
  void performLayout() {
    final width = _widthIn(constraints.maxWidth);
    final child = this.child;
    child?.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : width,
        child?.size.height ?? 0,
      ),
    );
    if (child != null) {
      (child.parentData! as BoxParentData).offset = Offset(
        _centered ? (size.width - child.size.width) / 2 : 0,
        0,
      );
    }
  }
}

/// The longest middle truncation of [value] that fits [room], both ends
/// kept: it drops a whole character from the longer end until it does.
/// Under an unbounded width the asked-for truncation stands. It stops
/// at [floor] characters kept in all: below that there is nothing left
/// worth comparing.
String fitMiddle(
  String value,
  double room,
  TextStyle style,
  TextScaler scaler, {
  required int head,
  required int tail,
  int floor = 8,
}) {
  var shown = truncateMiddle(value, head: head, tail: tail);
  if (!room.isFinite) return shown;
  while (!fitsLine(shown, room, style, scaler) && head + tail > floor) {
    if (head > tail) {
      head--;
    } else {
      tail--;
    }
    shown = truncateMiddle(value, head: head, tail: tail);
  }
  return shown;
}
