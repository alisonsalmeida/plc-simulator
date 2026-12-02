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
  void resetWidth() => setWidth(EditorLayoutLimits.treeDefault);
}

final projectTreeProvider =
    NotifierProvider<ProjectTreeController, ProjectTreeState>(
      ProjectTreeController.new,
    );
