import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:plc_core/plc_core.dart';

import '../models/data_table_state.model.dart';
import '../models/radix.model.dart';

class DataTableController extends Notifier<DataTableState> {
  @override
  DataTableState build() => const DataTableState();

  void show() => state = state.copyWith(open: true);
  void hide() => state = state.copyWith(open: false);
  void selectFile(BitFile file) => state = state.copyWith(file: file);
  void setRadix(Radix radix) => state = state.copyWith(radix: radix);
  /// Moves the pane by [dy] pixels (negative = up, grows the pane) relative to the CURRENT
  /// state, so several drag events per frame never drop deltas. [available] is the pixel
  /// height the pane fraction applies to.
  void resizeByPixels(double dy, double available) {
    if (available <= 0) return;
    setHeightFraction(state.heightFraction - dy / available);
  }

  void resetHeight() => setHeightFraction(const DataTableState().heightFraction);
  void setHeightFraction(double f) => state = state.copyWith(heightFraction: f.clamp(0.15, 0.85));
}

final dataTableProvider =
    NotifierProvider<DataTableController, DataTableState>(DataTableController.new);
