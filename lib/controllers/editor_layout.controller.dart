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
  void resetIoWidth() => setIoWidth(EditorLayoutLimits.ioDefault);
  void resetIoHeight() => setIoHeight(EditorLayoutLimits.ioHeightDefault);
  void toggleIo() => state = state.copyWith(ioOpen: !state.ioOpen);
}

final editorLayoutProvider =
    NotifierProvider<EditorLayoutController, EditorLayoutState>(
      EditorLayoutController.new,
    );
