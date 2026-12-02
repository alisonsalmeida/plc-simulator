import '../interfaces/autosave.interface.dart';

/// In-memory autosave for tests; counts the writes.
class AutosaveMemoryService implements IAutosaveService {
  AutosaveMemoryService([this.contents]);

  String? contents;
  int writeCount = 0;

  @override
  Future<String?> read() async => contents;

  @override
  Future<void> write(String contents) async {
    this.contents = contents;
    writeCount++;
  }
}
