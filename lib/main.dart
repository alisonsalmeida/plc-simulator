import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'controllers/autosave.controller.dart';
import 'services/autosave_file.service.dart';
import 'pages/editor/editor.page.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final restored = await readAutosave(AutosaveFileService());
  runApp(ProviderScope(
    overrides: [restoredProgramProvider.overrideWithValue(restored)],
    child: const PlcSimulatorApp(),
  ));
}

class PlcSimulatorApp extends ConsumerWidget {
  const PlcSimulatorApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(autosaveProvider); // keeps the debounced autosave alive
    return MaterialApp(
      title: 'Simulador CLP',
      theme: buildAppTheme(),
      debugShowCheckedModeBanner: false,
      home: const EditorPage(),
    );
  }
}
