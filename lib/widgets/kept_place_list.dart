import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A long list that is taken off the screen and put back, such as the
/// one of a tab: it comes back from the row it was left at.
///
/// The scroll view remembers its offset on its own, but a list of rows
/// with no fixed height finds the row under that offset by laying out
/// every row above it. This one remembers where its first row on screen
/// stood, and starts there. Nothing of the list is kept built meanwhile.
///
/// The place lives in the page's [PageStorage], beside the offset.
class KeptPlaceList extends StatefulWidget {
  const KeptPlaceList({super.key, required this.name, required this.list});

  /// Tells the lists of one page apart.
  final String name;
  final SliverList list;

  @override
  State<KeptPlaceList> createState() => _KeptPlaceListState();
}

/// A row and where it starts, from the top of the list.
typedef _Place = ({int index, double offset});

class _KeptPlaceListState extends State<KeptPlaceList> {
  PageStorageBucket? _bucket;

  (Type, String) get _slot => (KeptPlaceList, widget.name);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bucket = PageStorage.maybeOf(context);
  }

  @override
  void deactivate() {
    final list = context.findRenderObject();
    if (list is RenderSliverList) {
      final first = list.firstChild;
      final offset = first == null ? null : list.childScrollOffset(first);
      if (first != null && offset != null) {
        final _Place place = (index: list.indexOf(first), offset: offset);
        _bucket?.writeState(context, place, identifier: _slot);
      }
    }
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => _PlacedList(
    delegate: widget.list.delegate,
    from: _bucket?.readState(context, identifier: _slot) as _Place?,
  );
}

class _PlacedList extends SliverList {
  const _PlacedList({required super.delegate, this.from});

  /// Read once, when the list comes on screen.
  final _Place? from;

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderPlacedList(
        childManager: context as SliverMultiBoxAdaptorElement,
        from: from,
      );
}

class _RenderPlacedList extends RenderSliverList {
  _RenderPlacedList({required super.childManager, this._from});

  _Place? _from;

  /// The row the layout starts from, when it has none yet.
  @override
  bool addInitialChild({int index = 0, double layoutOffset = 0.0}) {
    final from = _from;
    _from = null;
    // The list can have shrunk meanwhile, or the page gone back up.
    if (from != null &&
        from.index < childManager.childCount &&
        from.offset <= constraints.scrollOffset) {
      return super.addInitialChild(
        index: from.index,
        layoutOffset: from.offset,
      );
    }
    return super.addInitialChild(index: index, layoutOffset: layoutOffset);
  }
}
