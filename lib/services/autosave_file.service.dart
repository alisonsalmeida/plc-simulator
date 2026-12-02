import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../interfaces/autosave.interface.dart';

/// Autosave in `<application support dir>/autosave.json`, written atomically (a `.tmp`
/// file renamed over the target). The directory is resolved lazily, on first use.
class AutosaveFileService implements IAutosaveService {
  AutosaveFileService({Future<Directory> Function()? directory})
      : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  @override
  Future<String?> read() async {
    try {
      final file = File('${(await _directory()).path}/autosave.json');
      return await file.exists() ? await file.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String contents) async {
    final dir = await _directory();
    await dir.create(recursive: true);
    final tmp = File('${dir.path}/autosave.json.tmp');
    await tmp.writeAsString(contents, flush: true);
    await tmp.rename('${dir.path}/autosave.json');
  }
}
