import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/editor_layout_state.model.dart';
import '../models/project_tree_state.model.dart';

class ProjectTreeController extends Notifier<ProjectTreeState> {
  @override
  ProjectTreeState build() => const ProjectTreeState();

  void toggle() => state = state.copyWith(isOpen: !state.isOpen);
  void open() => state = state.copyWith(isOpen: true);
  void close() => state = state.copyWith(isOpen: false);
  void setWidth(double w) => state = state.copyWith(
    width: w
        .clamp(EditorLayoutLimits.treeMin, EditorLayoutLimits.treeMax)
        .toDouble(),
  );
  /// Grows the tree by [dx] pixels relative to the CURRENT stored width (several drag events
  /// per frame never drop deltas). [maxAllowed] is the dynamic cap that keeps the ladder at its
  /// minimum; the clamped result is stored so dragging back has no dead zone.
  void resizeBy(double dx, double maxAllowed) {
    var max = EditorLayoutLimits.treeMax < maxAllowed
        ? EditorLayoutLimits.treeMax
        : maxAllowed;
    if (max < EditorLayoutLimits.treeMin) max = EditorLayoutLimits.treeMin;
    final base = state.width.clamp(EditorLayoutLimits.treeMin, max).toDouble();
    setWidth(base + dx > max ? max : base + dx);
  }

  void resetWidth() => setWidth(EditorLayoutLimits.treeDefault);
}

final projectTreeProvider =
    NotifierProvider<ProjectTreeController, ProjectTreeState>(
      ProjectTreeController.new,
    );
