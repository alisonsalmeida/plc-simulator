import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plc_core/plc_core.dart';
import 'package:plc_simulator/controllers/io_panel.controller.dart';
import 'package:plc_simulator/controllers/main_view.controller.dart';
import 'package:plc_simulator/controllers/program.controller.dart';
import 'package:plc_simulator/controllers/remote_io.controller.dart';
import 'package:plc_simulator/services/remote_io_mock.service.dart';
import 'package:plc_simulator/controllers/runtime.controller.dart';
import 'package:plc_simulator/models/hmi_state.model.dart';
import 'package:plc_simulator/models/io_panel_state.model.dart';
import 'package:plc_simulator/pages/editor/components/instruction_dialog.dart';
import 'package:plc_simulator/pages/editor/components/io_panel.dart';
import 'package:plc_simulator/pages/editor/editor.page.dart';

void bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'chassis view shows the rack, selects a slot and installs a module',
    (tester) async {
      bigScreen(tester);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: EditorPage()),
        ),
      );
      c.read(mainViewProvider.notifier).select(MainView.chassis);
      await tester.pump();
      expect(find.text('Visão de Montagem do CLP'), findsOneWidget);
      expect(find.byKey(const ValueKey('chassis-rack')), findsOneWidget);
      for (var s = 0; s < 10; s++) {
        expect(find.byKey(ValueKey('chassis-slot-$s')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('chassis-slot-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('chassis-module-1746-OB16')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Instalar no Slot [1]'));
      await tester.pump();
      expect(
        c.read(programProvider).program.chassis.moduleAt(1),
        ModuleCatalog.ob16,
      );
      await tester.tap(find.text('Remover do Slot [1]'));
      await tester.pump();
      expect(
        c.read(programProvider).program.chassis.moduleAt(1),
        ModuleCatalog.empty,
      );
    },
  );

  testWidgets(
    'instruction dialog rejects an address the chassis does not have',
    (tester) async {
      final chassis = ChassisConfig.defaultConfig().setSlot(
        1,
        ModuleCatalog.ob16,
      );
      InstructionInput? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showInstructionDialog(
                context,
                mnemonic: 'XIC',
                chassis: chassis,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'I:1/0');
      await tester.pump();
      expect(find.textContaining('1746-OB16'), findsOneWidget);
      final ok = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'OK'),
      );
      expect(ok.onPressed, isNull);
      await tester.enterText(find.byType(TextField).first, 'O:1/0');
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result?.address, 'O:1/0');
    },
  );

  testWidgets('io panel follows the configured slots', (tester) async {
    tester.view.physicalSize = const Size(600, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(runtimeProvider);
    c.read(ioPanelTabProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: IoPanel())),
      ),
    );
    expect(find.text('Entradas (I:0)'), findsOneWidget);
    expect(find.text('Saídas Slot 1 (O:1)'), findsNothing);
    c.read(programProvider.notifier).setChassisSlot(1, ModuleCatalog.ob16);
    await tester.pump();
    expect(find.text('Saídas Slot 1 (O:1)'), findsOneWidget);
    expect(find.text('Entradas Slot 1 (I:1)'), findsNothing);
    c.read(programProvider.notifier).setChassisSlot(1, ModuleCatalog.ib16);
    await tester.pump();
    expect(find.text('Entradas Slot 1 (I:1)'), findsOneWidget);
  });

  testWidgets('remote adapter row appears with a remote module and follows the connection', (tester) async {
    bigScreen(tester);
    final c = ProviderContainer(
      overrides: [
        remoteIoServiceProvider.overrideWith((ref) {
          final s = RemoteIoMockService(image: ref.watch(remoteIoImageProvider));
          ref.onDispose(s.dispose);
          return s;
        }),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const MaterialApp(home: EditorPage())),
    );
    c.read(mainViewProvider.notifier).select(MainView.chassis);
    await tester.pump();
    expect(find.byKey(const ValueKey('remote-adapter-row')), findsNothing);

    c.read(programProvider.notifier).setChassisSlot(1, ModuleCatalog.remIb8);
    await tester.pump();
    await tester.pump();
    expect(find.text('Adaptador remoto ESP32'), findsOneWidget);
    expect(find.byKey(const ValueKey('chassis-remote-badge-1')), findsOneWidget);
    expect(find.text('Desconectado'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('remote-connect')));
    await tester.pump();
    expect(find.textContaining('Conectado · '), findsOneWidget);
    expect(find.text('Erros CRC: 0'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('remote-disconnect')));
    await tester.pump();
    expect(find.text('Desconectado'), findsOneWidget);
  });

  testWidgets('a second remote module of the same type is refused with a visible reason', (tester) async {
    bigScreen(tester);
    tester.view.physicalSize = const Size(1600, 2400);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const MaterialApp(home: EditorPage())),
    );
    c.read(programProvider.notifier).setChassisSlot(1, ModuleCatalog.remOb8);
    c.read(mainViewProvider.notifier).select(MainView.chassis);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chassis-slot-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chassis-module-REM-OB8')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('chassis-remote-duplicate')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('chassis-install'))).onPressed, isNull);
    expect(c.read(programProvider).program.chassis.moduleAt(2), isNot(ModuleCatalog.remOb8));
  });

  testWidgets('io panel marks remote points', (tester) async {
    tester.view.physicalSize = const Size(600, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(runtimeProvider);
    c.read(ioPanelTabProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: IoPanel())),
      ),
    );
    final p = c.read(programProvider.notifier);
    p.setChassisSlot(1, ModuleCatalog.remIb8);
    p.setChassisSlot(2, ModuleCatalog.remNi2);
    await tester.pump();
    expect(find.text('Entradas Slot 1 (I:1) · REMOTO'), findsOneWidget);
    c.read(ioPanelTabProvider.notifier).select(IoPanelTab.analog);
    await tester.pump();
    expect(find.byKey(const ValueKey('remote-analog-I:2.0')), findsOneWidget);
    expect(find.byKey(const ValueKey('remote-analog-I:2.1')), findsOneWidget);
  });
}
