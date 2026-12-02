import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/editor_layout_state.model.dart';

/// Holds the size and collapsed flag of the I/O pane. Kept in memory only.
class EditorLayoutController extends Notifier<EditorLayoutState> {
  @override
  EditorLayoutState build() => const EditorLayoutState();

  void setIoWidth(double w) => state = state.copyWith(
    ioWidth: w
        .clamp(EditorLayoutLimits.ioMin, EditorLayoutLimits.ioMax)
        .toDouble(),
  );
  void setIoHeight(double h) => state = state.copyWith(
    ioHeight: h < EditorLayoutLimits.ioHeightMin
        ? EditorLayoutLimits.ioHeightMin
        : h,
  );
  /// Grows the I/O pane width by [dx] pixels relative to the CURRENT stored width, capped by
  /// [maxAllowed] (keeps the ladder at its minimum). The clamped value is stored.
  void resizeIoWidthBy(double dx, double maxAllowed) {
    var max = EditorLayoutLimits.ioMax < maxAllowed
        ? EditorLayoutLimits.ioMax
        : maxAllowed;
    if (max < EditorLayoutLimits.ioMin) max = EditorLayoutLimits.ioMin;
    final base = state.ioWidth.clamp(EditorLayoutLimits.ioMin, max).toDouble();
    setIoWidth(base + dx > max ? max : base + dx);
  }

  /// Grows the I/O pane height by [dh] pixels relative to the CURRENT stored height, capped
  /// by [maxAllowed]. The clamped value is stored.
  void resizeIoHeightBy(double dh, double maxAllowed) {
    final max = maxAllowed < EditorLayoutLimits.ioHeightMin
        ? EditorLayoutLimits.ioHeightMin
        : maxAllowed;
    final base = state.ioHeight.clamp(EditorLayoutLimits.ioHeightMin, max).toDouble();
    setIoHeight(base + dh > max ? max : base + dh);
  }

  void resetIoWidth() => setIoWidth(EditorLayoutLimits.ioDefault);
  void resetIoHeight() => setIoHeight(EditorLayoutLimits.ioHeightDefault);
  void toggleIo() => state = state.copyWith(ioOpen: !state.ioOpen);
}

final editorLayoutProvider =
    NotifierProvider<EditorLayoutController, EditorLayoutState>(
      EditorLayoutController.new,
    );
