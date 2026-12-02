import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plc_core/plc_core.dart';
import 'package:plc_simulator/controllers/program.controller.dart';
import 'package:plc_simulator/controllers/project_tree.controller.dart';
import 'package:plc_simulator/controllers/rung_edit.controller.dart';
import 'package:plc_simulator/controllers/runtime.controller.dart';
import 'package:plc_simulator/core/examples.dart';
import 'package:plc_simulator/models/runtime_state.model.dart';
import 'package:plc_simulator/pages/editor/editor.page.dart';

const _marker = 'Instrução sem endereço';

/// Opens the editor on a blank program with one empty rung.
Future<ProviderContainer> _openBlank(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1800, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  container.read(projectTreeProvider.notifier).close();
  addTearDown(container.dispose);
  container.read(programProvider.notifier).select(ladderExamples.length - 1);
  container.read(rungEditProvider.notifier).addRung();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: EditorPage()),
    ),
  );
  await tester.pump();
  return container;
}

/// Drags the toolbar tool with [tooltip] (after opening [tab], if any) onto the wire of rung 0.
Future<void> _drop(WidgetTester tester, String tooltip, {String? tab}) async {
  if (tab != null) {
    await tester.tap(find.text(tab));
    await tester.pump();
  }
  final target = tester.getCenter(find.text('0000')) + const Offset(300, 0);
  final gesture = await tester.startGesture(tester.getCenter(find.byTooltip(tooltip)));
  await gesture.moveBy(const Offset(0, 30));
  await tester.pump();
  await gesture.moveTo(target);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

Instruction _first(ProviderContainer c) => c.read(programProvider).rungs.first.elements.first as Instruction;

void main() {
  testWidgets('cancelling the dialog of a dropped contact inserts it with ? and marks the rung', (tester) async {
    final container = await _openBlank(tester);
    await _drop(tester, 'XIC – Contato NA');
    expect(find.text('Instrução XIC'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(_first(container), isA<IncompleteInstruction>());
    expect(find.text('?'), findsOneWidget);
    expect(find.byTooltip(_marker), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Esc closes the dialog and still inserts the instruction', (tester) async {
    final container = await _openBlank(tester);
    await _drop(tester, 'OTE – Saída (energizar)');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_first(container), isA<IncompleteInstruction>());
    expect(find.byTooltip(_marker), findsOneWidget);
  });

  testWidgets('a box instruction shows ? in every field left empty and keeps the ones typed', (tester) async {
    final container = await _openBlank(tester);
    await _drop(tester, 'MOV – Mover', tab: 'Move/Logical');
    await tester.enterText(find.byType(TextField).first, '5'); // Source
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    final ins = _first(container) as IncompleteInstruction;
    expect(ins.operands, {OperandField.source: '5'});
    expect(find.text('Move'), findsOneWidget);
    expect(find.text('?'), findsOneWidget); // Dest
    expect(find.text('5'), findsOneWidget);
    expect(find.byTooltip(_marker), findsOneWidget);
  });

  testWidgets('RUN and STEP are refused with the rung list while a ? is left', (tester) async {
    final container = await _openBlank(tester);
    final sub = container.listen(runtimeProvider, (_, _) {});
    addTearDown(sub.close);
    await _drop(tester, 'XIC – Contato NA');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    const message = 'Não é possível entrar em RUN: 1 instrução sem endereço (?) — linha 0.';

    await tester.tap(find.byTooltip('RUN'));
    await tester.pump();
    expect(find.text(message), findsWidgets); // snack bar and status bar
    expect(container.read(runtimeProvider).mode, RuntimeMode.stop);

    await tester.tap(find.byTooltip('Uma varredura'));
    await tester.pump();
    expect(container.read(runtimeProvider).mode, RuntimeMode.stop);
    expect(container.read(runtimeProvider).scanCount, 0);
  });

  testWidgets('completing the instruction removes the ? and the marker and allows RUN', (tester) async {
    final container = await _openBlank(tester);
    final sub = container.listen(runtimeProvider, (_, _) {});
    addTearDown(sub.close);
    await _drop(tester, 'XIC – Contato NA');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('?'));
    await tester.pumpAndSettle();
    expect(find.text('Instrução XIC'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'I:0/0');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(_first(container), isA<Xic>());
    expect(find.text('?'), findsNothing);
    expect(find.byTooltip(_marker), findsNothing);

    await tester.tap(find.byTooltip('RUN'));
    await tester.pump();
    expect(container.read(runtimeProvider).mode, RuntimeMode.run);
    await tester.tap(find.byTooltip('STOP'));
    await tester.pump();
  });
}

