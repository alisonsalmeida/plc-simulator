import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plc_simulator/controllers/data_table.controller.dart';
import 'package:plc_simulator/controllers/editor_layout.controller.dart';
import 'package:plc_simulator/controllers/project_tree.controller.dart';
import 'package:plc_simulator/models/editor_layout_state.model.dart';
import 'package:plc_simulator/pages/editor/components/io_panel.dart';
import 'package:plc_simulator/pages/data_table/data_table_window.dart';
import 'package:plc_simulator/pages/editor/components/project_tree.dart';
import 'package:plc_simulator/pages/editor/editor.page.dart';

void main() {
  Future<ProviderContainer> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: EditorPage()),
      ),
    );
    await tester.pump();
    return container;
  }

  // tester.drag swallows the touch slop; prime the recognizer first so the delta is exact.
  Future<void> dragBy(WidgetTester t, Finder f, Offset d) async {
    final g = await t.startGesture(t.getCenter(f));
    final unit = Offset(d.dx.sign, d.dy.sign);
    await g.moveBy(unit * 30);
    await g.moveBy(d);
    await g.up();
    await t.pump(const Duration(milliseconds: 500));
  }

  double ioWidth(WidgetTester t) => t.getSize(find.byType(IoPanel)).width;
  double treeWidth(WidgetTester t) => t.getSize(find.byType(ProjectTree)).width;
  final ioSplitter = find.byKey(const ValueKey('io-splitter'));
  final treeSplitter = find.byKey(const ValueKey('tree-splitter'));

  testWidgets('dragging the right divider resizes the I/O panel and clamps', (
    tester,
  ) async {
    await pump(tester, const Size(1800, 1000));
    expect(ioWidth(tester), 340);
    await dragBy(tester, ioSplitter, const Offset(-100, 0));
    expect(ioWidth(tester), 440);
    await dragBy(tester, ioSplitter, const Offset(-900, 0));
    expect(ioWidth(tester), EditorLayoutLimits.ioMax);
    await dragBy(tester, ioSplitter, const Offset(900, 0));
    expect(ioWidth(tester), EditorLayoutLimits.ioMin);
  });

  testWidgets('dragging the left divider resizes the tree and clamps', (
    tester,
  ) async {
    await pump(tester, const Size(1800, 1000));
    expect(treeWidth(tester), 220);
    await dragBy(tester, treeSplitter, const Offset(100, 0));
    expect(treeWidth(tester), 320);
    await dragBy(tester, treeSplitter, const Offset(900, 0));
    expect(treeWidth(tester), EditorLayoutLimits.treeMax);
    await dragBy(tester, treeSplitter, const Offset(-900, 0));
    expect(treeWidth(tester), EditorLayoutLimits.treeMin);
  });

  testWidgets('the ladder keeps its minimum width when the window shrinks', (
    tester,
  ) async {
    final c = await pump(tester, const Size(1800, 1000));
    c.read(projectTreeProvider.notifier).setWidth(480);
    c.read(editorLayoutProvider.notifier).setIoWidth(640);
    tester.view.physicalSize = const Size(1000, 1000);
    await tester.pump();
    final ladder =
        1000 -
        treeWidth(tester) -
        ioWidth(tester) -
        2 * EditorLayoutLimits.splitter;
    expect(ladder, greaterThanOrEqualTo(EditorLayoutLimits.ladderMin));
    expect(tester.takeException(), isNull);
  });

  testWidgets('left panel collapses to a strip and expands again', (
    tester,
  ) async {
    final c = await pump(tester, const Size(1800, 1000));
    await tester.tap(find.byTooltip('Recolher árvore do projeto'));
    await tester.pump();
    expect(c.read(projectTreeProvider).isOpen, isFalse);
    expect(find.byType(ProjectTree), findsNothing);
    await tester.tap(find.byTooltip('Mostrar árvore do projeto'));
    await tester.pump();
    expect(c.read(projectTreeProvider).isOpen, isTrue);
    expect(find.byType(ProjectTree), findsOneWidget);
  });

  testWidgets('right panel collapses and expands', (tester) async {
    final c = await pump(tester, const Size(1800, 1000));
    await tester.tap(find.byTooltip('Recolher painel de E/S'));
    await tester.pump();
    expect(c.read(editorLayoutProvider).ioOpen, isFalse);
    expect(find.byType(IoPanel), findsNothing);
    await tester.tap(find.byTooltip('Mostrar painel de E/S'));
    await tester.pump();
    expect(find.byType(IoPanel), findsOneWidget);
  });

  testWidgets('double-click resets the default widths', (tester) async {
    await pump(tester, const Size(1800, 1000));
    await tester.drag(ioSplitter, const Offset(-100, 0));
    await dragBy(tester, treeSplitter, const Offset(100, 0));
    await tester.tap(ioSplitter);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(ioSplitter);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(treeSplitter);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(treeSplitter);
    await tester.pump(const Duration(milliseconds: 500));
    expect(ioWidth(tester), EditorLayoutLimits.ioDefault);
    expect(treeWidth(tester), EditorLayoutLimits.treeDefault);
  });

  testWidgets('narrow layout: the I/O panel height is draggable', (
    tester,
  ) async {
    await pump(tester, const Size(800, 1000));
    expect(tester.getSize(find.byType(IoPanel)).height, 300);
    await dragBy(tester, ioSplitter, const Offset(0, -80));
    expect(tester.getSize(find.byType(IoPanel)).height, 380);
  });

  testWidgets('data table divider tracks the pointer 1:1 and clamps', (tester) async {
    final c = await pump(tester, const Size(1800, 1000));
    c.read(dataTableProvider.notifier).show();
    await tester.pump();
    final splitter = find.byKey(const ValueKey('data-splitter'));
    double h() => tester.getSize(find.byType(DataTableWindow)).height;
    final before = h();
    await dragBy(tester, splitter, const Offset(0, -120));
    expect(h(), closeTo(before + 120, 0.01));
    // Many events inside one frame must not drop deltas.
    final g = await tester.startGesture(tester.getCenter(splitter));
    await g.moveBy(const Offset(0, 30));
    for (var i = 0; i < 5; i++) {
      await g.moveBy(const Offset(0, 10));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(h(), closeTo(before + 120 - 50, 0.01));
    await dragBy(tester, splitter, const Offset(0, -2000));
    final max = h();
    await dragBy(tester, splitter, const Offset(0, 2000));
    expect(h(), lessThan(max));
    await tester.tap(splitter);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(splitter);
    await tester.pump(const Duration(milliseconds: 500));
    expect(h(), closeTo(before, 0.01));
  });

  // Several move events inside one frame (no pump between them).
  Future<void> burst(WidgetTester t, Finder f, Offset step, int n) async {
    final g = await t.startGesture(t.getCenter(f));
    await g.moveBy(Offset(step.dx.sign, step.dy.sign) * 30);
    for (var i = 0; i < n; i++) {
      await g.moveBy(step);
    }
    await g.up();
    await t.pump(const Duration(milliseconds: 500));
  }

  testWidgets('left divider keeps every delta of a burst of events', (tester) async {
    await pump(tester, const Size(1800, 1000));
    await burst(tester, treeSplitter, const Offset(10, 0), 5);
    expect(treeWidth(tester), 270);
  });

  testWidgets('right divider keeps every delta of a burst of events', (tester) async {
    await pump(tester, const Size(1800, 1000));
    await burst(tester, ioSplitter, const Offset(-10, 0), 5);
    expect(ioWidth(tester), 390);
  });

  testWidgets('narrow layout: height keeps every delta of a burst', (tester) async {
    await pump(tester, const Size(800, 1000));
    await burst(tester, ioSplitter, const Offset(0, -10), 5);
    expect(tester.getSize(find.byType(IoPanel)).height, 350);
  });

  testWidgets('no dead zone after hitting the dynamic max', (tester) async {
    await pump(tester, const Size(1000, 1000));
    // Max tree width here: 1000 - 340 - 6 - 6 - 400 = 248.
    await dragBy(tester, treeSplitter, const Offset(300, 0));
    expect(treeWidth(tester), 248);
    await dragBy(tester, treeSplitter, const Offset(-20, 0));
    expect(treeWidth(tester), 228);
    // Same for the I/O pane: max = 1000 - 228 - 6 - 6 - 400 = 360.
    await dragBy(tester, ioSplitter, const Offset(-300, 0));
    expect(ioWidth(tester), 360);
    await dragBy(tester, ioSplitter, const Offset(25, 0));
    expect(ioWidth(tester), 335);
  });
}
