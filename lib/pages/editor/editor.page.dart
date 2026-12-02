import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/program.controller.dart';
import '../../controllers/data_table.controller.dart';
import '../../controllers/main_view.controller.dart';
import '../../models/hmi_state.model.dart';
import '../hmi/hmi_view.dart';
import '../../controllers/runtime.controller.dart';
import '../../models/runtime_state.model.dart';
import '../../controllers/rung_edit.controller.dart';
import '../data_table/data_table_window.dart';
import '../../controllers/find_replace.controller.dart';
import '../../controllers/editor_layout.controller.dart';
import '../../controllers/project_tree.controller.dart';
import '../../models/editor_layout_state.model.dart';
import 'components/app_menu_bar.dart';
import 'components/chassis_view.dart';
import 'components/find_replace_dialog.dart';
import 'components/io_panel.dart';
import 'components/project_tree.dart';
import 'components/status_bar.dart';
import 'components/instruction_toolbar.dart';
import 'components/ladder_view.dart';
import 'components/side_splitter.dart';
import 'components/run_toolbar.dart';

class EditorPage extends ConsumerWidget {
  const EditorPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dataOpen = ref.watch(dataTableProvider.select((s) => s.open));
    final toolbarAndLadder = Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        final stopped = ref.read(runtimeProvider).mode == RuntimeMode.stop;
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.delete &&
            stopped) {
          ref.read(rungEditProvider.notifier).deleteSelectedRung();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: const Column(
        children: [
          InstructionToolbar(),
          Expanded(child: LadderView()),
        ],
      ),
    );
    // The Data Files window sits outside the Focus so the Delete key never reaches it.
    final view = ref.watch(mainViewProvider);
    final content = view == MainView.chassis
        ? const ChassisConfigView()
        : view == MainView.hmi
        ? const HmiView()
        : LayoutBuilder(
            builder: (_, c) {
              if (!dataOpen) return toolbarAndLadder;
              final available = c.maxHeight - SideSplitter.thickness;
              final fraction = ref.watch(
                dataTableProvider.select((s) => s.heightFraction),
              );
              final paneHeight = available * fraction;
              return Column(
                children: [
                  Expanded(child: toolbarAndLadder),
                  SideSplitter(
                    key: const ValueKey('data-splitter'),
                    axis: Axis.horizontal,
                    onDrag: (dy) => ref
                        .read(dataTableProvider.notifier)
                        .resizeByPixels(dy, available),
                    onReset: ref.read(dataTableProvider.notifier).resetHeight,
                  ),
                  SizedBox(height: paneHeight, child: const DataTableWindow()),
                ],
              );
            },
          );
    final ladder = Column(
      children: [
        _ViewTabs(view: view),
        Expanded(child: content),
      ],
    );
    final treeOpen = ref.watch(projectTreeProvider.select((s) => s.isOpen));
    final treeWidth = ref.watch(projectTreeProvider.select((s) => s.width));
    final io = ref.watch(editorLayoutProvider);
    final findOpen = ref.watch(findReplaceProvider.select((s) => s.isOpen));
    final tree = ref.read(projectTreeProvider.notifier);
    final layout = ref.read(editorLayoutProvider.notifier);

    Widget mainRow(double leftWidth, double maxLeft) => Row(
      children: [
        if (treeOpen) ...[
          SizedBox(width: leftWidth, child: const ProjectTree()),
          SideSplitter(
            key: const ValueKey('tree-splitter'),
            axis: Axis.vertical,
            onDrag: (dx) => tree.resizeBy(dx, maxLeft),
            onReset: tree.resetWidth,
          ),
        ] else
          CollapsedPaneStrip(
            tooltip: 'Mostrar árvore do projeto',
            icon: Icons.chevron_right,
            keyName: 'tree-expand',
            onExpand: tree.open,
          ),
        Expanded(child: ladder),
      ],
    );
    return Scaffold(
      body: Stack(
        children: [
          const _RestoredNotice(),
          Column(
            children: [
              const AppMenuBar(),
              const RunToolbar(),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, c) {
                    if (c.maxWidth < 900) {
                      final w = EditorLayoutLimits.resolveWidths(
                        total: c.maxWidth,
                        left: treeWidth,
                        right: 0,
                        leftOpen: treeOpen,
                        rightOpen: false,
                        rightBeside: false,
                      );
                      final maxH = c.maxHeight - 150 - SideSplitter.thickness;
                      final h = io.ioHeight
                          .clamp(
                            EditorLayoutLimits.ioHeightMin,
                            maxH < EditorLayoutLimits.ioHeightMin
                                ? EditorLayoutLimits.ioHeightMin
                                : maxH,
                          )
                          .toDouble();
                      return Column(
                        children: [
                          Expanded(
                            child: mainRow(
                              w.left,
                              c.maxWidth -
                                  EditorLayoutLimits.splitter -
                                  EditorLayoutLimits.ladderMin,
                            ),
                          ),
                          SideSplitter(
                            key: const ValueKey('io-splitter'),
                            axis: Axis.horizontal,
                            onDrag: (dy) => layout.resizeIoHeightBy(-dy, maxH),
                            onReset: layout.resetIoHeight,
                          ),
                          SizedBox(height: h, child: const IoPanel()),
                        ],
                      );
                    }
                    final w = EditorLayoutLimits.resolveWidths(
                      total: c.maxWidth,
                      left: treeWidth,
                      right: io.ioWidth,
                      leftOpen: treeOpen,
                      rightOpen: io.ioOpen,
                    );
                    final rightFixed = io.ioOpen
                        ? EditorLayoutLimits.splitter
                        : EditorLayoutLimits.strip;
                    final maxLeft =
                        c.maxWidth -
                        w.right -
                        EditorLayoutLimits.splitter -
                        rightFixed -
                        EditorLayoutLimits.ladderMin;
                    final maxRight =
                        c.maxWidth -
                        w.left -
                        EditorLayoutLimits.splitter -
                        rightFixed -
                        EditorLayoutLimits.ladderMin;
                    return Row(
                      children: [
                        Expanded(child: mainRow(w.left, maxLeft)),
                        if (io.ioOpen) ...[
                          SideSplitter(
                            key: const ValueKey('io-splitter'),
                            axis: Axis.vertical,
                            onDrag: (dx) =>
                                layout.resizeIoWidthBy(-dx, maxRight),
                            onReset: layout.resetIoWidth,
                          ),
                          SizedBox(
                            width: w.right,
                            child: Column(
                              children: [
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: ChevronButton(
                                    keyName: 'io-collapse',
                                    tooltip: 'Recolher painel de E/S',
                                    icon: Icons.chevron_right,
                                    onPressed: layout.toggleIo,
                                  ),
                                ),
                                const Expanded(child: IoPanel()),
                              ],
                            ),
                          ),
                        ] else
                          CollapsedPaneStrip(
                            tooltip: 'Mostrar painel de E/S',
                            icon: Icons.chevron_left,
                            keyName: 'io-expand',
                            onExpand: layout.toggleIo,
                          ),
                      ],
                    );
                  },
                ),
              ),
              const StatusBar(),
            ],
          ),
          if (findOpen)
            const Positioned(top: 90, right: 360, child: FindReplaceDialog()),
        ],
      ),
    );
  }
}

/// Tab row above the main area: ladder, Supervisório and the chassis configuration.
class _ViewTabs extends ConsumerWidget {
  const _ViewTabs({required this.view});

  final MainView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget tab(MainView value, String label) => InkWell(
      key: ValueKey('view-tab-${value.name}'),
      onTap: () => ref.read(mainViewProvider.notifier).select(value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: view == value ? Colors.white : Colors.black12,
          border: Border(
            top: BorderSide(
              color: view == value ? Colors.blue : Colors.black26,
              width: 2,
            ),
            right: const BorderSide(color: Colors.black26),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: view == value ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          tab(MainView.ladder, 'LAD 2 - MAIN'),
          // tab(MainView.hmi, 'IHM - Supervisório'),
          tab(MainView.chassis, 'Chassi - Configuração de E/S'),
        ],
      ),
    );
  }
}

/// Tells once, at startup, that the last work was restored from the autosave.
class _RestoredNotice extends ConsumerStatefulWidget {
  const _RestoredNotice();

  @override
  ConsumerState<_RestoredNotice> createState() => _RestoredNoticeState();
}

class _RestoredNoticeState extends ConsumerState<_RestoredNotice> {
  @override
  void initState() {
    super.initState();
    if (!ref.read(programProvider).restored) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Último trabalho restaurado'), duration: Duration(seconds: 3)),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
