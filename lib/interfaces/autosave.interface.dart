/// Keeps a single working copy of the project (JSON text) between sessions.
abstract class IAutosaveService {
  /// The stored project text, or null when there is none or it cannot be read.
  Future<String?> read();

  /// Replaces the stored project text. May throw; callers log and ignore failures.
  Future<void> write(String contents);
}
