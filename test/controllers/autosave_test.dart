import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plc_core/plc_core.dart';
import 'package:plc_simulator/controllers/autosave.controller.dart';
import 'package:plc_simulator/controllers/program.controller.dart';
import 'package:plc_simulator/core/examples.dart';
import 'package:plc_simulator/services/autosave_memory.service.dart';

/// Opens the app the way `main` does: reads the autosave first, then builds the providers.
Future<ProviderContainer> startup(AutosaveMemoryService service) async {
  final restored = await readAutosave(service);
  final container = ProviderContainer(
    overrides: [
      autosaveServiceProvider.overrideWithValue(service),
      restoredProgramProvider.overrideWithValue(restored),
      autosaveDebounceProvider.overrideWithValue(const Duration(milliseconds: 20)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void expectBlank(Program p) {
  expect(p.rungs, isEmpty);
  expect(p.chassis.slots.first, ModuleCatalog.emu1400);
  expect(p.chassis.slots.skip(1), everyElement(ModuleCatalog.empty));
}

void main() {
  test('startup without autosave opens a blank, CPU-only project', () async {
    final c = await startup(AutosaveMemoryService());
    expectBlank(c.read(programProvider).program);
    expect(c.read(programProvider).restored, isFalse);
  });

  test('startup with a valid autosave restores that program', () async {
    final saved = ladderExamples[0].program.copyWith(chassis: ChassisConfig.standard);
    final c = await startup(AutosaveMemoryService(jsonEncode(programToJson(saved))));
    final state = c.read(programProvider);
    expect(state.restored, isTrue);
    expect(programToJson(state.program), programToJson(saved));
  });

  test('invalid autosave opens a blank project', () async {
    for (final text in ['not json', '[]', '{"format":"x"}']) {
      final c = await startup(AutosaveMemoryService(text));
      expectBlank(c.read(programProvider).program);
    }
  });

  test('several quick edits write once, after the debounce', () async {
    final service = AutosaveMemoryService();
    final c = await startup(service);
    c.listen(autosaveProvider, (_, _) {});
    final notifier = c.read(programProvider.notifier);
    for (var i = 0; i < 4; i++) {
      notifier.replaceProgram(c.read(programProvider).program.copyWith(symbols: {'I:0/0': 'S$i'}));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(service.writeCount, 0);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(service.writeCount, 1);
    final back = programFromJson(jsonDecode(service.contents!) as Map<String, Object?>);
    expect(back.symbols['I:0/0'], 'S3');
  });

  test('newProgram goes back to blank and the next autosave overwrites the file', () async {
    final service = AutosaveMemoryService();
    final c = await startup(service);
    c.listen(autosaveProvider, (_, _) {});
    c.read(programProvider.notifier).select(0);
    c.read(programProvider.notifier).newProgram();
    expectBlank(c.read(programProvider).program);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expectBlank(programFromJson(jsonDecode(service.contents!) as Map<String, Object?>));
  });

  test('a failing write is ignored', () async {
    final service = _Failing();
    final c = await startup(service);
    c.listen(autosaveProvider, (_, _) {});
    c.read(programProvider.notifier).select(0);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(service.attempts, 1);
  });
}

class _Failing extends AutosaveMemoryService {
  int attempts = 0;

  @override
  Future<void> write(String contents) async {
    attempts++;
    throw const FormatException('disk full');
  }
}
