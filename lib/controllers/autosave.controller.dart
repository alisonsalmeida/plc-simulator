import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:plc_core/plc_core.dart';

import '../interfaces/autosave.interface.dart';
import '../services/autosave_file.service.dart';
import 'program.controller.dart';

final autosaveServiceProvider = Provider<IAutosaveService>((ref) => AutosaveFileService());

/// The program restored at startup (read before `runApp`, see `main`); null opens a blank
/// project.
final restoredProgramProvider = Provider<Program?>((ref) => null);

/// Quiet time after the last edit before the autosave is written.
final autosaveDebounceProvider = Provider<Duration>((ref) => const Duration(seconds: 1));

/// The stored project as a program, or null when there is none or it is invalid.
Future<Program?> readAutosave(IAutosaveService service) async {
  final text = await service.read();
  if (text == null) return null;
  try {
    final json = jsonDecode(text);
    if (json is! Map<String, Object?>) return null;
    return programFromJson(json);
  } on FormatException {
    return null;
  }
}

/// Writes the program to the autosave, debounced, whenever it changes. Watch it once from
/// the app root to keep it alive. Failures are logged and ignored.
class AutosaveController extends Notifier<void> {
  Timer? _timer;

  @override
  void build() {
    final service = ref.watch(autosaveServiceProvider);
    final delay = ref.watch(autosaveDebounceProvider);
    ref.listen(programProvider.select((s) => s.program), (_, program) {
      _timer?.cancel();
      _timer = Timer(delay, () => _write(service, program));
    });
    ref.onDispose(() => _timer?.cancel());
  }

  Future<void> _write(IAutosaveService service, Program program) async {
    try {
      await service.write(jsonEncode(programToJson(program)));
    } catch (e) {
      debugPrint('Autosave failed: $e');
    }
  }
}

final autosaveProvider = NotifierProvider<AutosaveController, void>(AutosaveController.new);
