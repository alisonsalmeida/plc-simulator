import 'package:flutter/material.dart';

/// Draggable divider between two panes: a 6 px hit area with a 1 px line that highlights
/// on hover/drag. [axis] is the direction of the line: vertical for side-by-side panes
/// (drag moves horizontally), horizontal for stacked panes. [onDrag] receives the pixel delta
/// along the drag direction; a double-click calls [onReset].
class SideSplitter extends StatefulWidget {
  const SideSplitter({
    super.key,
    required this.axis,
    required this.onDrag,
    required this.onReset,
  });

  static const double thickness = 6;

  final Axis axis;
  final ValueChanged<double> onDrag;
  final VoidCallback onReset;

  @override
  State<SideSplitter> createState() => _SideSplitterState();
}

class _SideSplitterState extends State<SideSplitter> {
  bool _hover = false;
  bool _drag = false;

  @override
  Widget build(BuildContext context) {
    final vertical = widget.axis == Axis.vertical;
    final active = _hover || _drag;
    final line = Container(
      width: vertical ? (active ? 2 : 1) : null,
      height: vertical ? null : (active ? 2 : 1),
      color: active ? Colors.blue : Theme.of(context).dividerColor,
    );
    return MouseRegion(
      cursor: vertical
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: widget.onReset,
        onHorizontalDragStart: vertical
            ? (_) => setState(() => _drag = true)
            : null,
        onHorizontalDragUpdate: vertical
            ? (d) => widget.onDrag(d.delta.dx)
            : null,
        onHorizontalDragEnd: vertical
            ? (_) => setState(() => _drag = false)
            : null,
        onVerticalDragStart: vertical
            ? null
            : (_) => setState(() => _drag = true),
        onVerticalDragUpdate: vertical
            ? null
            : (d) => widget.onDrag(d.delta.dy),
        onVerticalDragEnd: vertical
            ? null
            : (_) => setState(() => _drag = false),
        child: SizedBox(
          width: vertical ? SideSplitter.thickness : null,
          height: vertical ? null : SideSplitter.thickness,
          child: Center(child: line),
        ),
      ),
    );
  }
}

/// Thin strip left in place of a collapsed pane, holding the expand button.
class CollapsedPaneStrip extends StatelessWidget {
  const CollapsedPaneStrip({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onExpand,
    required this.keyName,
    this.verticalDivider = true,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onExpand;
  final String keyName;
  final bool verticalDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      decoration: BoxDecoration(
        color: Colors.black12,
        border: Border(
          left: verticalDivider
              ? BorderSide(color: Theme.of(context).dividerColor)
              : BorderSide.none,
          right: verticalDivider
              ? BorderSide(color: Theme.of(context).dividerColor)
              : BorderSide.none,
        ),
      ),
      alignment: Alignment.topCenter,
      padding: const EdgeInsets.only(top: 4),
      child: ChevronButton(
        tooltip: tooltip,
        icon: icon,
        onPressed: onExpand,
        keyName: keyName,
      ),
    );
  }
}

/// Small chevron icon button used by collapsible panes.
class ChevronButton extends StatelessWidget {
  const ChevronButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    required this.keyName,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final String keyName;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: ValueKey(keyName),
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      iconSize: 14,
      constraints: const BoxConstraints.tightFor(width: 20, height: 20),
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }
}
