/// Size limits and defaults of the resizable side panes of the editor.
class EditorLayoutLimits {
  const EditorLayoutLimits._();

  static const double treeMin = 160;
  static const double treeMax = 480;
  static const double treeDefault = 220;
  static const double ioMin = 260;
  static const double ioMax = 640;
  static const double ioDefault = 340;
  static const double ioHeightMin = 120;
  static const double ioHeightDefault = 300;

  /// The ladder never gets narrower than this.
  static const double ladderMin = 400;

  /// Thickness of a splitter hit area and width of a collapsed strip.
  static const double splitter = 6;
  static const double strip = 22;

  /// Resolves the widths actually used for the tree and the I/O pane inside [total] pixels.
  /// A closed pane contributes only its strip; its returned width is 0.
  static ({double left, double right}) resolveWidths({
    required double total,
    required double left,
    required double right,
    required bool leftOpen,
    required bool rightOpen,
    bool rightBeside = true,
  }) {
    double fixedFor(bool open) => open ? splitter : strip;
    final leftFixed = fixedFor(leftOpen);
    final rightFixed = rightBeside ? fixedFor(rightOpen) : 0.0;
    double clampTo(double v, double min, double max) =>
        v.clamp(min, max < min ? min : max).toDouble();
    final leftC = leftOpen ? clampTo(left, treeMin, treeMax) : 0.0;
    final rightEff = rightOpen && rightBeside
        ? clampTo(
            right,
            ioMin,
            _min(ioMax, total - leftC - leftFixed - rightFixed - ladderMin),
          )
        : 0.0;
    final leftEff = leftOpen
        ? clampTo(
            left,
            treeMin,
            _min(
              treeMax,
              total - rightEff - leftFixed - rightFixed - ladderMin,
            ),
          )
        : 0.0;
    return (left: leftEff, right: rightEff);
  }

  static double _min(double a, double b) => a < b ? a : b;
}

/// Layout state of the I/O pane (right side, or bottom in the narrow layout).
class EditorLayoutState {
  const EditorLayoutState({
    this.ioOpen = true,
    this.ioWidth = EditorLayoutLimits.ioDefault,
    this.ioHeight = EditorLayoutLimits.ioHeightDefault,
  });

  final bool ioOpen;
  final double ioWidth;
  final double ioHeight;

  EditorLayoutState copyWith({
    bool? ioOpen,
    double? ioWidth,
    double? ioHeight,
  }) => EditorLayoutState(
    ioOpen: ioOpen ?? this.ioOpen,
    ioWidth: ioWidth ?? this.ioWidth,
    ioHeight: ioHeight ?? this.ioHeight,
  );
}
